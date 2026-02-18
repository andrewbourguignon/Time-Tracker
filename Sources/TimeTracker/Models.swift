import Foundation

struct AppIdentity: Codable, Hashable, Identifiable {
    var bundleIdentifier: String?
    var name: String

    var id: String {
        if let bundleIdentifier {
            return bundleIdentifier.lowercased()
        }
        return "name:\(name.lowercased())"
    }
}

struct UsageSnapshot: Codable, Identifiable {
    var id: UUID
    var timestamp: Date
    var runningApps: [AppIdentity]
    var activeApp: AppIdentity?
    var activeWindowTitle: String?
    var isIdle: Bool

    init(
        id: UUID = UUID(),
        timestamp: Date,
        runningApps: [AppIdentity],
        activeApp: AppIdentity?,
        activeWindowTitle: String?,
        isIdle: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.runningApps = runningApps
        self.activeApp = activeApp
        self.activeWindowTitle = activeWindowTitle
        self.isIdle = isIdle
    }
}

struct ForegroundSession: Codable, Identifiable {
    var id: UUID
    var app: AppIdentity
    var windowTitle: String?
    var startedAt: Date
    var endedAt: Date

    init(
        id: UUID = UUID(),
        app: AppIdentity,
        windowTitle: String?,
        startedAt: Date,
        endedAt: Date
    ) {
        self.id = id
        self.app = app
        self.windowTitle = windowTitle
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

struct ManualEntry: Codable, Identifiable {
    var id: UUID
    var title: String
    var startedAt: Date
    var endedAt: Date?
    var notes: String?

    init(
        id: UUID = UUID(),
        title: String,
        startedAt: Date,
        endedAt: Date? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case startedAt
        case endedAt
        case notes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decodeIfPresent(Date.self, forKey: .endedAt)
        notes = try container.decodeIfPresent(String.self, forKey: .notes)
    }
}

struct TrackerData: Codable {
    var snapshots: [UsageSnapshot]
    var sessions: [ForegroundSession]
    var manualEntries: [ManualEntry]

    static let empty = TrackerData(snapshots: [], sessions: [], manualEntries: [])

    init(
        snapshots: [UsageSnapshot],
        sessions: [ForegroundSession],
        manualEntries: [ManualEntry]
    ) {
        self.snapshots = snapshots
        self.sessions = sessions
        self.manualEntries = manualEntries
    }

    enum CodingKeys: String, CodingKey {
        case snapshots
        case sessions
        case manualEntries
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        snapshots = try container.decodeIfPresent([UsageSnapshot].self, forKey: .snapshots) ?? []
        sessions = try container.decodeIfPresent([ForegroundSession].self, forKey: .sessions) ?? []
        manualEntries = try container.decodeIfPresent([ManualEntry].self, forKey: .manualEntries) ?? []
    }
}

struct AppReportRow: Identifiable {
    let app: AppIdentity
    var foregroundSeconds: TimeInterval
    var runningSeconds: TimeInterval

    var id: String {
        app.id
    }
}

struct TimelineItem: Identifiable {
    var id: UUID
    var title: String
    var subtitle: String
    var startedAt: Date
    var endedAt: Date
    var isManual: Bool
}

struct WeeklyReportRow: Identifiable {
    var weekStart: Date
    var weekEnd: Date
    var foregroundSeconds: TimeInterval
    var runningSeconds: TimeInterval
    var manualSeconds: TimeInterval
    var idleSeconds: TimeInterval
    var topAppName: String

    var id: Date {
        weekStart
    }

    var weekLabel: String {
        Self.weekLabelFormatter.string(from: weekStart)
    }

    private static let weekLabelFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()
}

enum RangePreset: String, CaseIterable, Identifiable {
    case today = "Today"
    case last7Days = "7 Days"
    case last30Days = "30 Days"
    case custom = "Custom"

    var id: String { rawValue }
}

extension TimeInterval {
    var durationString: String {
        if self <= 0 {
            return "0m"
        }

        let rounded = Int(self.rounded())
        let hours = rounded / 3600
        let minutes = (rounded % 3600) / 60
        let seconds = rounded % 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        if minutes > 0 {
            return "\(minutes)m \(seconds)s"
        }
        return "\(seconds)s"
    }
}

extension Date {
    var timestampString: String {
        Self.shortDateTimeFormatter.string(from: self)
    }

    private static let shortDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()
}

extension String {
    var csvEscaped: String {
        if contains(",") || contains("\"") || contains("\n") {
            return "\"\(replacingOccurrences(of: "\"", with: "\"\""))\""
        }
        return self
    }
}
