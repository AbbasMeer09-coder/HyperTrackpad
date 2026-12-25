import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

struct PreferencesView: View {
    @ObservedObject var multitouchManager: MultitouchManager
    @ObservedObject var modifierKeyMonitor: ModifierKeyMonitor
    @StateObject private var viewModel = PreferencesViewModel()
    @AppStorage("invertDrawingY") private var invertDrawingY = false

    var body: some View {
        Form {
            Section("Controls") {
                Picker("Trigger key", selection: Binding(
                    get: { multitouchManager.triggerKey },
                    set: { key in
                        multitouchManager.setTriggerKey(key)
                        modifierKeyMonitor.setTriggerKey(key)
                    }
                )) {
                    ForEach(TriggerKey.allCases) { key in
                        Text(key.title).tag(key)
                    }
                }
                Text(triggerKeyGuidance)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Invert slider direction", isOn: $multitouchManager.invertSliderDirection)
                Text("Off: slide up to increase and down to decrease.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Invert drawing Y direction", isOn: $invertDrawingY)

                Toggle("Haptic feedback", isOn: Binding(
                    get: { viewModel.hapticsEnabled },
                    set: viewModel.setHaptics
                ))
                Toggle("Launch at login", isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: viewModel.updateLaunchAtLogin
                ))
            }

            Section("Tracking") {
                Slider(value: $multitouchManager.scrollSensitivity, in: 0.5...2.0, step: 0.1) {
                    Text("Edge control sensitivity")
                }
                Toggle(
                    "Global pointer tracking",
                    isOn: Binding(
                        get: { multitouchManager.isMonitoring },
                        set: { enabled in
                            if enabled {
                                multitouchManager.startMonitoring()
                            } else {
                                modifierKeyMonitor.setMonitoring(false)
                                multitouchManager.stopMonitoring()
                            }
                        }
                    )
                )
                Toggle(
                    "Ghost-Lock cursor",
                    isOn: Binding(
                        get: { modifierKeyMonitor.isMonitoring },
                        set: { modifierKeyMonitor.setMonitoring($0) }
                    )
                )
                .disabled(!multitouchManager.isUsingPrivateMultitouch)

                if let error = modifierKeyMonitor.errorMessage ?? multitouchManager.errorMessage ?? viewModel.loginError {
                    Text(error)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("Status") {
                LabeledContent("Input Monitoring", value: multitouchManager.isMonitoring ? "Active" : "Permission required")
                LabeledContent(
                    "Contact source",
                    value: multitouchManager.isUsingPrivateMultitouch ? "Raw trackpad" : "Pointer fallback"
                )
                Text("Raw contacts use an undocumented private framework when available; the public fallback tracks pointer movement.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                LabeledContent(
                    "Input Monitoring",
                    value: CGPreflightListenEventAccess() ? "Allowed" : "Required"
                )
                LabeledContent(
                    "Accessibility",
                    value: AXIsProcessTrusted() ? "Allowed" : "Required"
                )
                HStack {
                    Button("Input Monitoring Settings") {
                        openPrivacySettings(pane: "Privacy_ListenEvent")
                    }
                    Button("Accessibility Settings") {
                        openPrivacySettings(pane: "Privacy_Accessibility")
                    }
                }
            }
        }
        .padding(24)
        .frame(minWidth: 440, minHeight: 420)
    }

    private func openPrivacySettings(pane: String) {
        let paths = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)",
            "x-apple.systempreferences:com.apple.preference.security?\(pane)"
        ]
        for path in paths {
            if let url = URL(string: path), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private var triggerKeyGuidance: String {
        if multitouchManager.triggerKey == .capsLock {
            return "Caps Lock toggles the trigger on or off."
        }
        return multitouchManager.triggerKey.isLeftHandedTrigger
            ? "Left-hand trigger; your right hand stays free for the trackpad."
            : "Right-hand trigger; your left hand stays free for the trackpad."
    }
}

private final class PreferencesViewModel: ObservableObject {
    @Published var hapticsEnabled = HapticFeedback.isEnabled
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?

    func setHaptics(_ enabled: Bool) {
        hapticsEnabled = enabled
        HapticFeedback.setEnabled(enabled)
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = enabled
            loginError = nil
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginError = error.localizedDescription
        }
    }
}
