import SwiftUI

@main
struct HyperTrackpadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("HyperTrack", id: "manual") {
            ManualWindowRoot(appDelegate: appDelegate)
        }
        .defaultSize(width: 960, height: 680)
        .defaultPosition(.top)
        .windowStyle(.hiddenTitleBar)

        Window("Preferences", id: "preferences") {
            PreferencesView(
                multitouchManager: appDelegate.multitouchManager,
                modifierKeyMonitor: appDelegate.modifierKeyMonitor
            )
        }
        .defaultSize(width: 440, height: 320)

        Window("Live Playground", id: "playground") {
            InteractivePlaygroundView(
                multitouchManager: appDelegate.multitouchManager,
                actionCoordinator: appDelegate.actionCoordinator
            )
                .padding(24)
        }
        .defaultSize(width: 700, height: 520)

        Window("System Permissions", id: "permissions") {
            UserManualView(
                appDelegate: appDelegate,
                multitouchManager: appDelegate.multitouchManager,
                actionCoordinator: appDelegate.actionCoordinator,
                modifierKeyMonitor: appDelegate.modifierKeyMonitor,
                userPreferences: appDelegate.userPreferences,
                customGestureStore: appDelegate.customGestureStore,
                showPermissionsInitially: true
            )
        }
        .defaultSize(width: 820, height: 620)
    }
}

private struct ManualWindowRoot: View {
    @Environment(\.openWindow) private var openWindow
    let appDelegate: AppDelegate

    var body: some View {
        UserManualView(
            appDelegate: appDelegate,
            multitouchManager: appDelegate.multitouchManager,
            actionCoordinator: appDelegate.actionCoordinator,
            modifierKeyMonitor: appDelegate.modifierKeyMonitor,
            userPreferences: appDelegate.userPreferences,
            customGestureStore: appDelegate.customGestureStore
        )
        .onAppear {
            appDelegate.configure { id in openWindow(id: id) }
        }
    }
}
