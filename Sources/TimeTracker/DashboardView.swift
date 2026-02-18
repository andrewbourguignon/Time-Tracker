import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var store: TrackerStore

    @State private var showResetConfirmation = false

    private var reportRows: [AppReportRow] {
        store.appReportRows()
    }

    private var timelineRows: [TimelineItem] {
        store.timelineItems()
    }

    private var manualRows: [ManualEntry] {
        store.manualEntriesInSelectedInterval()
    }

    private var weeklyRows: [WeeklyReportRow] {
        store.weeklyReportRows()
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(spacing: 14) {
                    if !store.accessibilityTrusted {
                        accessibilityCallout
                    }

                    metricsRow

                    HStack(alignment: .top, spacing: 14) {
                        VStack(spacing: 14) {
                            usageSection
                            weeklySection
                            timelineSection
                        }
                        .frame(maxWidth: .infinity)

                        manualSection
                            .frame(width: 320)
                    }
                }
                .padding(16)
            }

            if let error = store.lastError {
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .font(.subheadline)
                    Spacer()
                    Button("Dismiss") {
                        store.clearError()
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.08))
            }
        }
        .alert("Reset all tracking data?", isPresented: $showResetConfirmation) {
            Button("Reset", role: .destructive) {
                store.resetAllData()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This permanently deletes app usage history, timeline entries, and manual timers.")
        }
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Time Tracker")
                        .font(.title.weight(.semibold))
                    Text("Minimal local app usage tracking")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Export CSV") {
                    store.exportReportCSV()
                }

                Button("Reset Data", role: .destructive) {
                    showResetConfirmation = true
                }

                Button("Close to Menu Bar") {
                    store.closeMainWindowKeepRunning()
                }

                Button(store.isTracking ? "Pause" : "Resume") {
                    store.toggleTracking()
                }
                .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 10) {
                Picker("Range", selection: $store.rangePreset) {
                    ForEach(RangePreset.allCases) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 360)

                if store.rangePreset == .custom {
                    DatePicker("Start", selection: $store.customRangeStart, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                    DatePicker("End", selection: $store.customRangeEnd, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }

                Toggle(
                    "Launch at Login",
                    isOn: Binding(
                        get: { store.launchAtLoginEnabled },
                        set: { store.setLaunchAtLogin($0) }
                    )
                )
                .toggleStyle(.checkbox)

                Spacer()
            }
        }
    }

    private var accessibilityCallout: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .foregroundStyle(.yellow)

            Text("Enable Accessibility permission if you want focused window titles in the timeline.")
                .font(.subheadline)

            Spacer()

            Button("Request Access") {
                store.requestAccessibilityPermissions()
            }

            Button("Open Settings") {
                store.openAccessibilitySettings()
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.yellow.opacity(0.1))
        )
    }

    private var metricsRow: some View {
        HStack(spacing: 10) {
            SummaryCard(title: "Foreground", value: store.foregroundTotalSeconds.durationString)
            SummaryCard(title: "Running", value: store.runningTotalSeconds.durationString)
            SummaryCard(title: "Manual", value: store.manualTotalSeconds.durationString)
            SummaryCard(title: "Idle", value: store.idleTotalSeconds.durationString)
            SummaryCard(title: "Top", value: store.topAppName)
        }
    }

    private var usageSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Usage")
                    .font(.headline)

                if reportRows.isEmpty {
                    EmptyStateView(message: "No usage data in this range.")
                } else {
                    VStack(spacing: 6) {
                        ForEach(reportRows.prefix(20)) { row in
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.app.name)
                                        .font(.subheadline.weight(.medium))
                                    Text(row.app.bundleIdentifier ?? "No bundle identifier")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text(row.foregroundSeconds.durationString)
                                        .font(.subheadline.weight(.semibold))
                                    Text("Run \(row.runningSeconds.durationString)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private var weeklySection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Weekly")
                    .font(.headline)

                if weeklyRows.isEmpty {
                    EmptyStateView(message: "Not enough data yet.")
                } else {
                    VStack(spacing: 5) {
                        ForEach(weeklyRows.reversed()) { row in
                            HStack {
                                Text(row.weekLabel)
                                    .font(.subheadline.weight(.medium))
                                    .frame(width: 62, alignment: .leading)
                                Text("FG \(row.foregroundSeconds.durationString)")
                                    .font(.caption)
                                Text("Manual \(row.manualSeconds.durationString)")
                                    .font(.caption)
                                Spacer()
                                Text(row.topAppName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private var timelineSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Timeline")
                    .font(.headline)

                if timelineRows.isEmpty {
                    EmptyStateView(message: "No timeline entries in this range.")
                } else {
                    VStack(spacing: 6) {
                        ForEach(timelineRows.prefix(40)) { row in
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(row.isManual ? Color.orange : Color.accentColor)
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 4)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.title)
                                        .font(.subheadline.weight(.medium))
                                    Text(row.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 1) {
                                    Text("\(row.startedAt.timestampString) → \(row.endedAt.timestampString)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(row.endedAt.timeIntervalSince(row.startedAt).durationString)
                                        .font(.caption.weight(.semibold))
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }

    private var manualSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text("Manual Timer")
                    .font(.headline)

                TextField("Timer title", text: $store.newManualTitle)

                if let active = store.activeManualEntry {
                    HStack {
                        Text("Running")
                            .font(.subheadline)
                        Spacer()
                        Text(Date().timeIntervalSince(active.startedAt).durationString)
                            .font(.subheadline.weight(.semibold))
                    }

                    Button("Stop") {
                        store.stopManualTimer()
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button("Start") {
                        store.startManualTimer()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Divider()

                if manualRows.isEmpty {
                    EmptyStateView(message: "No manual entries in this range.")
                } else {
                    VStack(spacing: 6) {
                        ForEach(manualRows.prefix(10)) { entry in
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(entry.title)
                                        .font(.subheadline.weight(.medium))
                                    let end = entry.endedAt ?? Date()
                                    Text("\(entry.startedAt.timestampString) → \(end.timestampString)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Text((entry.endedAt ?? Date()).timeIntervalSince(entry.startedAt).durationString)
                                    .font(.caption.weight(.semibold))

                                Button("Delete") {
                                    store.deleteManualEntry(entry)
                                }
                                .font(.caption)
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }
}

private struct SummaryCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.gray.opacity(0.08))
        )
    }
}

private struct EmptyStateView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }
}
