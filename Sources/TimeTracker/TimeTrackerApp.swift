import AppKit
import SwiftUI

@main
struct TimeTrackerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = TrackerStore()

    var body: some Scene {
        WindowGroup("Time Tracker", id: "main") {
            DashboardView()
                .environmentObject(store)
                .frame(minWidth: 980, minHeight: 700)
        }

        MenuBarExtra("Time Tracker", systemImage: "hourglass") {
            MenuBarContentView()
                .environmentObject(store)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(store)
                .padding(20)
                .frame(width: 420)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private struct MenuBarContentView: View {
    @EnvironmentObject private var store: TrackerStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today")
                .font(.headline)

            LabeledContent("Top App", value: store.topAppName)
            LabeledContent("Foreground", value: store.foregroundTotalSeconds.durationString)
            LabeledContent("Idle", value: store.idleTotalSeconds.durationString)

            Divider()

            Button("Open Dashboard") {
                openWindow(id: "main")
                store.bringAppToFront()
            }
            .keyboardShortcut("o", modifiers: [.command])

            Button("Close to Menu Bar") {
                store.closeMainWindowKeepRunning()
            }

            Button(store.isTracking ? "Pause Tracking" : "Resume Tracking") {
                store.toggleTracking()
            }
            .keyboardShortcut("p", modifiers: [.command])

            Divider()

            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            if let error = store.lastError {
                Divider()
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: 300)
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var store: TrackerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("App Settings")
                .font(.title3.weight(.semibold))

            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )
            )

            Text("Close the dashboard window at any time; tracking continues in the menu bar.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Close Dashboard") {
                    store.closeMainWindowKeepRunning()
                }

                Spacer()

                Button("Open Accessibility Settings") {
                    store.openAccessibilitySettings()
                }
            }
        }
    }
}
