import AppKit

final class StatusBarController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let openManual: () -> Void
    private let openPreferences: () -> Void
    private let openPermissions: () -> Void
    private let onTriggerKeyChanged: (TriggerKey) -> Void
    private let hapticsItem = NSMenuItem(title: "Haptic Feedback", action: #selector(toggleHaptics), keyEquivalent: "")
    private let triggerKeyItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let triggerKeyMenu = NSMenu()

    init(
        openManual: @escaping () -> Void,
        openPreferences: @escaping () -> Void,
        openPermissions: @escaping () -> Void,
        onTriggerKeyChanged: @escaping (TriggerKey) -> Void
    ) {
        self.openManual = openManual
        self.openPreferences = openPreferences
        self.openPermissions = openPermissions
        self.onTriggerKeyChanged = onTriggerKeyChanged
        super.init()

        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "hand.draw.fill",
                accessibilityDescription: "HyperTrack"
            )
            button.toolTip = "HyperTrack"
        }

        let menu = NSMenu()
        menu.addItem(item("Open User Manual & Playground...", action: #selector(openManualWindow)))
        menu.addItem(.separator())
        hapticsItem.target = self
        updateHapticsState()
        menu.addItem(hapticsItem)
        triggerKeyItem.submenu = triggerKeyMenu
        updateTriggerKeyMenu()
        menu.addItem(triggerKeyItem)
        menu.addItem(item("Preferences", action: #selector(openPreferencesWindow)))
        menu.addItem(item("Check Permissions", action: #selector(openPermissionsWindow)))
        menu.addItem(.separator())
        menu.addItem(item("Quit HyperTrack", action: #selector(quit)))
        statusItem.menu = menu
    }

    @objc private func openManualWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openManual()
    }

    @objc private func openPreferencesWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openPreferences()
    }

    @objc private func openPermissionsWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openPermissions()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func toggleHaptics() {
        HapticFeedback.setEnabled(!HapticFeedback.isEnabled)
        updateHapticsState()
    }

    @objc private func selectTriggerKey(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let key = TriggerKey(rawValue: rawValue) else {
            return
        }
        onTriggerKeyChanged(key)
        updateTriggerKeyMenu(selected: key)
    }

    private func updateHapticsState() {
        hapticsItem.state = HapticFeedback.isEnabled ? .on : .off
    }

    private func updateTriggerKeyMenu(selected key: TriggerKey = HapticFeedback.selectedTriggerKey) {
        triggerKeyItem.title = "Trigger Key: \(key.title)"
        triggerKeyMenu.removeAllItems()
        for option in TriggerKey.allCases {
            let menuItem = NSMenuItem(title: option.title, action: #selector(selectTriggerKey(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = option.rawValue
            menuItem.state = option == key ? .on : .off
            triggerKeyMenu.addItem(menuItem)
        }
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        return menuItem
    }
}
