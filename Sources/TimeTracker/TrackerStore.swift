import AppKit
import ApplicationServices
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

@MainActor
final class TrackerStore: ObservableObject {
    @Published private(set) var data: TrackerData = .empty
    @Published var rangePreset: RangePreset = .today
    @Published var customRangeStart: Date
    @Published var customRangeEnd: Date
    @Published private(set) var isTracking = false
    @Published private(set) var accessibilityTrusted = AXIsProcessTrusted()
    @Published private(set) var lastError: String?
    @Published private(set) var launchAtLoginEnabled = false
    @Published var newManualTitle = "Away from Mac"

    private let sampleInterval: TimeInterval = 20
    private let timerTolerance: TimeInterval = 5
    private let idleThreshold: TimeInterval = 5 * 60
    private let retentionDays = 90
    private let snapshotsPerSave = 3

    private let storageURL: URL
    private let loginItemService = SMAppService.mainApp

    private var trackingTimer: Timer?
    private var pendingSaveTask: Task<Void, Never>?
    private var unsavedSnapshotCount = 0

    private var currentSessionStart: Date?
    private var currentSessionApp: AppIdentity?
    private var currentSessionWindowTitle: String?

    init() {
        storageURL = Self.makeStorageURL()
        customRangeStart = Calendar.current.startOfDay(for: Date())
        customRangeEnd = Date()
        load()
        refreshLaunchAtLoginStatus()
        startTracking()
    }

    var selectedInterval: DateInterval {
        let now = Date()
        let calendar = Calendar.current

        switch rangePreset {
        case .today:
            return DateInterval(start: calendar.startOfDay(for: now), end: now)
        case .last7Days:
            return DateInterval(start: now.addingTimeInterval(-7 * 24 * 60 * 60), end: now)
        case .last30Days:
            return DateInterval(start: now.addingTimeInterval(-30 * 24 * 60 * 60), end: now)
        case .custom:
            let end = customRangeEnd > customRangeStart ? customRangeEnd : customRangeStart.addingTimeInterval(60)
            return DateInterval(start: customRangeStart, end: end)
        }
    }

    var activeManualEntry: ManualEntry? {
        data.manualEntries.last(where: { $0.endedAt == nil })
    }

    var foregroundTotalSeconds: TimeInterval {
        appReportRows().reduce(0) { $0 + $1.foregroundSeconds }
    }

    var runningTotalSeconds: TimeInterval {
        appReportRows().reduce(0) { $0 + $1.runningSeconds }
    }

    var idleTotalSeconds: TimeInterval {
        aggregateSnapshotSeconds(in: selectedInterval).idle
    }

    var manualTotalSeconds: TimeInterval {
        manualDuration(in: selectedInterval)
    }

    var topAppName: String {
        appReportRows().first?.app.name ?? "None"
    }

    func startTracking() {
        guard !isTracking else {
            return
        }

        isTracking = true
        refreshAccessibilityState()
        captureSnapshot()

        trackingTimer = Timer.scheduledTimer(withTimeInterval: sampleInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.captureSnapshot()
            }
        }

        trackingTimer?.tolerance = timerTolerance

        if let trackingTimer {
            RunLoop.main.add(trackingTimer, forMode: .common)
        }
    }

    func stopTracking() {
        guard isTracking else {
            return
        }

        trackingTimer?.invalidate()
        trackingTimer = nil
        isTracking = false
        closeCurrentSession(at: Date())
        persist()
    }

    func toggleTracking() {
        if isTracking {
            stopTracking()
        } else {
            startTracking()
        }
    }

    func requestAccessibilityPermissions() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        accessibilityTrusted = AXIsProcessTrustedWithOptions(options)
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func clearError() {
        lastError = nil
    }

    func closeMainWindowKeepRunning() {
        for window in NSApp.windows where window.isVisible && window.level == .normal {
            window.close()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try loginItemService.register()
            } else {
                try loginItemService.unregister()
            }
        } catch {
            lastError = "Failed to update launch-at-login: \(error.localizedDescription)"
        }

        refreshLaunchAtLoginStatus()
    }

    func appReportRows() -> [AppReportRow] {
        let metrics = aggregateSnapshotSeconds(in: selectedInterval).appMetrics

        return metrics.map { app, values in
            AppReportRow(app: app, foregroundSeconds: values.foreground, runningSeconds: values.running)
        }
        .sorted {
            if $0.foregroundSeconds == $1.foregroundSeconds {
                return $0.runningSeconds > $1.runningSeconds
            }
            return $0.foregroundSeconds > $1.foregroundSeconds
        }
    }

    func timelineItems() -> [TimelineItem] {
        var rows: [TimelineItem] = []
        let interval = selectedInterval

        for session in data.sessions {
            let start = maxDate(session.startedAt, interval.start)
            let end = minDate(session.endedAt, interval.end)
            if end <= start {
                continue
            }

            rows.append(
                TimelineItem(
                    id: session.id,
                    title: session.app.name,
                    subtitle: session.windowTitle ?? session.app.bundleIdentifier ?? "Foreground usage",
                    startedAt: start,
                    endedAt: end,
                    isManual: false
                )
            )
        }

        for entry in manualEntriesInSelectedInterval() {
            let endDate = entry.endedAt ?? Date()
            let start = maxDate(entry.startedAt, interval.start)
            let end = minDate(endDate, interval.end)
            if end <= start {
                continue
            }

            rows.append(
                TimelineItem(
                    id: entry.id,
                    title: "Manual: \(entry.title)",
                    subtitle: entry.notes ?? "Manual timer",
                    startedAt: start,
                    endedAt: end,
                    isManual: true
                )
            )
        }

        return rows.sorted(by: { $0.startedAt > $1.startedAt })
    }

    func weeklyReportRows(weeks: Int = 8) -> [WeeklyReportRow] {
        let calendar = Calendar.current
        let now = Date()
        guard let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start else {
            return []
        }

        let safeWeeks = max(1, weeks)
        var rows: [WeeklyReportRow] = []

        for offset in stride(from: safeWeeks - 1, through: 0, by: -1) {
            guard let weekStart = calendar.date(byAdding: .weekOfYear, value: -offset, to: currentWeekStart),
                  let weekEndCandidate = calendar.date(byAdding: .day, value: 7, to: weekStart)
            else {
                continue
            }

            let weekEnd = minDate(weekEndCandidate, now)
            let interval = DateInterval(start: weekStart, end: weekEnd)
            let metrics = aggregateSnapshotSeconds(in: interval)
            let appRows = metrics.appMetrics.map { app, values in
                AppReportRow(app: app, foregroundSeconds: values.foreground, runningSeconds: values.running)
            }
            .sorted(by: { $0.foregroundSeconds > $1.foregroundSeconds })

            rows.append(
                WeeklyReportRow(
                    weekStart: weekStart,
                    weekEnd: weekEnd,
                    foregroundSeconds: appRows.reduce(0) { $0 + $1.foregroundSeconds },
                    runningSeconds: appRows.reduce(0) { $0 + $1.runningSeconds },
                    manualSeconds: manualDuration(in: interval),
                    idleSeconds: metrics.idle,
                    topAppName: appRows.first?.app.name ?? "None"
                )
            )
        }

        return rows
    }

    func startManualTimer() {
        guard activeManualEntry == nil else {
            return
        }

        let title = newManualTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = ManualEntry(
            title: title.isEmpty ? "Away from Mac" : title,
            startedAt: Date(),
            endedAt: nil
        )

        data.manualEntries.append(entry)
        scheduleSave()
    }

    func stopManualTimer() {
        guard let activeIndex = data.manualEntries.lastIndex(where: { $0.endedAt == nil }) else {
            return
        }

        data.manualEntries[activeIndex].endedAt = Date()
        scheduleSave()
    }

    func deleteManualEntry(_ entry: ManualEntry) {
        data.manualEntries.removeAll(where: { $0.id == entry.id })
        scheduleSave()
    }

    func manualEntriesInSelectedInterval() -> [ManualEntry] {
        let interval = selectedInterval
        return data.manualEntries
            .filter { entry in
                let endDate = entry.endedAt ?? Date()
                return overlapSeconds(start: entry.startedAt, end: endDate, interval: interval) > 0
            }
            .sorted(by: { $0.startedAt > $1.startedAt })
    }

    func exportReportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "time-tracker-\(Self.filenameDateFormatter.string(from: Date())).csv"

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        let csv = makeCSVReport()

        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            lastError = "Failed to write CSV: \(error.localizedDescription)"
        }
    }

    func resetAllData() {
        data = .empty
        currentSessionStart = nil
        currentSessionApp = nil
        currentSessionWindowTitle = nil
        unsavedSnapshotCount = 0
        persist()
    }

    func bringAppToFront() {
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = loginItemService.status == .enabled
    }

    private func captureSnapshot() {
        refreshAccessibilityState()

        let now = Date()
        let runningApps = runningRegularApps()
        let idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)
        let isIdle = idleSeconds >= idleThreshold

        let frontmost = NSWorkspace.shared.frontmostApplication
        var activeApp = frontmost.flatMap(appIdentity(from:))
        var activeWindowTitle: String?

        if isIdle {
            activeApp = nil
            activeWindowTitle = nil
        } else {
            activeWindowTitle = focusedWindowTitle(for: frontmost)
        }

        updateCurrentSession(activeApp: activeApp, windowTitle: activeWindowTitle, isIdle: isIdle, at: now)

        data.snapshots.append(
            UsageSnapshot(
                timestamp: now,
                runningApps: runningApps,
                activeApp: activeApp,
                activeWindowTitle: activeWindowTitle,
                isIdle: isIdle
            )
        )

        pruneOldData(referenceDate: now)

        unsavedSnapshotCount += 1
        if unsavedSnapshotCount >= snapshotsPerSave {
            unsavedSnapshotCount = 0
            scheduleSave()
        }
    }

    private func updateCurrentSession(activeApp: AppIdentity?, windowTitle: String?, isIdle: Bool, at timestamp: Date) {
        let targetKey = sessionKey(app: activeApp, windowTitle: windowTitle, isIdle: isIdle)
        let currentKey = sessionKey(app: currentSessionApp, windowTitle: currentSessionWindowTitle, isIdle: false)

        if targetKey != currentKey {
            closeCurrentSession(at: timestamp)

            if let activeApp, !isIdle {
                currentSessionStart = timestamp
                currentSessionApp = activeApp
                currentSessionWindowTitle = windowTitle
            }
        }
    }

    private func closeCurrentSession(at timestamp: Date) {
        guard let startedAt = currentSessionStart, let app = currentSessionApp else {
            currentSessionStart = nil
            currentSessionApp = nil
            currentSessionWindowTitle = nil
            return
        }

        let endedAt = timestamp < startedAt ? startedAt : timestamp
        if endedAt > startedAt {
            data.sessions.append(
                ForegroundSession(
                    app: app,
                    windowTitle: currentSessionWindowTitle,
                    startedAt: startedAt,
                    endedAt: endedAt
                )
            )
        }

        currentSessionStart = nil
        currentSessionApp = nil
        currentSessionWindowTitle = nil
    }

    private func runningRegularApps() -> [AppIdentity] {
        let candidates = NSWorkspace.shared.runningApplications.compactMap(appIdentity(from:))
        var seen = Set<String>()
        var unique: [AppIdentity] = []

        for app in candidates {
            if seen.insert(app.id).inserted {
                unique.append(app)
            }
        }

        return unique
    }

    private func appIdentity(from application: NSRunningApplication) -> AppIdentity? {
        guard application.activationPolicy == .regular else {
            return nil
        }

        let fallbackName = application.bundleIdentifier ?? "Unknown App"
        let name = application.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return AppIdentity(bundleIdentifier: application.bundleIdentifier, name: (name?.isEmpty == false ? name! : fallbackName))
    }

    private func focusedWindowTitle(for app: NSRunningApplication?) -> String? {
        guard accessibilityTrusted else {
            return nil
        }

        guard let pid = app?.processIdentifier else {
            return nil
        }

        let appElement = AXUIElementCreateApplication(pid)

        var focusedWindow: CFTypeRef?
        let focusedWindowStatus = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedWindow)
        guard focusedWindowStatus == .success, let focusedWindow else {
            return nil
        }

        var titleValue: CFTypeRef?
        let titleStatus = AXUIElementCopyAttributeValue(focusedWindow as! AXUIElement, kAXTitleAttribute as CFString, &titleValue)
        guard titleStatus == .success, let title = titleValue as? String else {
            return nil
        }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func refreshAccessibilityState() {
        accessibilityTrusted = AXIsProcessTrusted()
    }

    private func aggregateSnapshotSeconds(in interval: DateInterval) -> (appMetrics: [AppIdentity: (foreground: TimeInterval, running: TimeInterval)], idle: TimeInterval) {
        guard !data.snapshots.isEmpty else {
            return ([:], 0)
        }

        var samples = data.snapshots.filter { $0.timestamp >= interval.start && $0.timestamp <= interval.end }
        if let preceding = data.snapshots.last(where: { $0.timestamp < interval.start }) {
            samples.insert(preceding, at: 0)
        }

        guard !samples.isEmpty else {
            return ([:], 0)
        }

        var appMetrics: [AppIdentity: (foreground: TimeInterval, running: TimeInterval)] = [:]
        var idleSeconds: TimeInterval = 0

        for index in samples.indices {
            let sample = samples[index]
            let segmentStart = maxDate(sample.timestamp, interval.start)
            let nextTimestamp = index + 1 < samples.count ? samples[index + 1].timestamp : minDate(Date(), interval.end)
            let segmentEnd = minDate(nextTimestamp, interval.end)
            let seconds = segmentEnd.timeIntervalSince(segmentStart)

            if seconds <= 0 {
                continue
            }

            for app in sample.runningApps {
                let existing = appMetrics[app] ?? (foreground: 0, running: 0)
                appMetrics[app] = (foreground: existing.foreground, running: existing.running + seconds)
            }

            if sample.isIdle {
                idleSeconds += seconds
            } else if let active = sample.activeApp {
                let existing = appMetrics[active] ?? (foreground: 0, running: 0)
                appMetrics[active] = (foreground: existing.foreground + seconds, running: existing.running)
            }
        }

        return (appMetrics, idleSeconds)
    }

    private func manualDuration(in interval: DateInterval) -> TimeInterval {
        data.manualEntries.reduce(0) { partialResult, entry in
            let endDate = entry.endedAt ?? Date()
            return partialResult + overlapSeconds(start: entry.startedAt, end: endDate, interval: interval)
        }
    }

    private func pruneOldData(referenceDate: Date) {
        let cutoff = referenceDate.addingTimeInterval(-Double(retentionDays) * 24 * 60 * 60)
        data.snapshots.removeAll(where: { $0.timestamp < cutoff })
        data.sessions.removeAll(where: { $0.endedAt < cutoff })
        data.manualEntries.removeAll(where: {
            if let endedAt = $0.endedAt {
                return endedAt < cutoff
            }
            return false
        })
    }

    private func scheduleSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, !Task.isCancelled else {
                return
            }
            self.persist()
        }
    }

    private func persist() {
        do {
            var payload = data
            if let startedAt = currentSessionStart, let app = currentSessionApp {
                let endedAt = Date()
                if endedAt > startedAt {
                    payload.sessions.append(
                        ForegroundSession(
                            app: app,
                            windowTitle: currentSessionWindowTitle,
                            startedAt: startedAt,
                            endedAt: endedAt
                        )
                    )
                }
            }

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

            let encoded = try encoder.encode(payload)
            try encoded.write(to: storageURL, options: .atomic)
        } catch {
            lastError = "Failed to save tracker data: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            return
        }

        do {
            let raw = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            data = try decoder.decode(TrackerData.self, from: raw)
        } catch {
            lastError = "Failed to load tracker data: \(error.localizedDescription)"
            data = .empty
        }
    }

    private func makeCSVReport() -> String {
        var rows: [String] = []
        rows.append("app_name,bundle_identifier,foreground_seconds,running_seconds")

        for row in appReportRows() {
            let bundle = row.app.bundleIdentifier ?? ""
            rows.append(
                "\(row.app.name.csvEscaped),\(bundle.csvEscaped),\(Int(row.foregroundSeconds)),\(Int(row.runningSeconds))"
            )
        }

        rows.append("")
        rows.append("manual_title,start,end,duration_seconds,notes")

        for entry in manualEntriesInSelectedInterval() {
            let start = entry.startedAt
            let end = entry.endedAt ?? Date()
            let overlap = overlapSeconds(start: start, end: end, interval: selectedInterval)
            if overlap <= 0 {
                continue
            }

            rows.append(
                "\(entry.title.csvEscaped),\(start.timestampString.csvEscaped),\(end.timestampString.csvEscaped),\(Int(overlap)),\((entry.notes ?? "").csvEscaped)"
            )
        }

        return rows.joined(separator: "\n")
    }

    private func overlapSeconds(start: Date, end: Date, interval: DateInterval) -> TimeInterval {
        let overlapStart = maxDate(start, interval.start)
        let overlapEnd = minDate(end, interval.end)
        return max(0, overlapEnd.timeIntervalSince(overlapStart))
    }

    private func sessionKey(app: AppIdentity?, windowTitle: String?, isIdle: Bool) -> String? {
        guard !isIdle, let app else {
            return nil
        }
        let window = windowTitle?.lowercased() ?? ""
        return "\(app.id)|\(window)"
    }

    private static func makeStorageURL() -> URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = root.appendingPathComponent("TimeTracker", isDirectory: true)

        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        return folder.appendingPathComponent("tracker-data.json")
    }

    private static let filenameDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return formatter
    }()
}

private func maxDate(_ lhs: Date, _ rhs: Date) -> Date {
    lhs > rhs ? lhs : rhs
}

private func minDate(_ lhs: Date, _ rhs: Date) -> Date {
    lhs < rhs ? lhs : rhs
}
