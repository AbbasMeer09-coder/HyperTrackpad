import AppKit
import ApplicationServices
import AudioToolbox
import CoreAudio
import CoreGraphics
import Darwin

enum QuickAction: String, CaseIterable, Identifiable {
    case mute
    case screenshot
    case showDesktop
    case playPause
    case quickNotes
    case closeWindow
    case calculator
    case spotlight

    var id: String { rawValue }
}

enum SystemControllerError: LocalizedError {
    case audioOperation(OSStatus)
    case unavailableOutputDevice
    case brightnessOperation(OSStatus)
    case accessibilityPermissionRequired
    case eventPostFailed
    case screenshotCompletionMonitorFailed
    case applicationLaunchFailed(String)
    case invalidActionTarget(String)
    case commandLaunchFailed(String)

    var errorDescription: String? {
        switch self {
        case .audioOperation(let status):
            return "The system audio operation failed (OSStatus \(status))."
        case .unavailableOutputDevice:
            return "No system audio output device is available."
        case .brightnessOperation(let status):
            return "The display brightness operation failed (OSStatus \(status))."
        case .accessibilityPermissionRequired:
            return "Enable Accessibility for HyperTrack in System Settings to send system keyboard actions."
        case .eventPostFailed:
            return "macOS did not accept the requested keyboard action."
        case .screenshotCompletionMonitorFailed:
            return "Could not monitor the native screenshot selection."
        case .applicationLaunchFailed(let application):
            return "Could not open \(application)."
        case .invalidActionTarget(let action):
            return "A valid target is required for \(action)."
        case .commandLaunchFailed(let reason):
            return "Could not start the configured command: \(reason)"
        }
    }
}

final class SystemController {
    private let volumeStep: Float = 0.06
    private let displayServicesPath: String

    init(displayServicesPath: String = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices") {
        self.displayServicesPath = displayServicesPath
    }

    func volumePercent() throws -> Int {
        let device = try defaultOutputDevice()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard status == noErr else { throw SystemControllerError.audioOperation(status) }
        return Int((min(max(value, 0), 1) * 100).rounded())
    }

    func brightnessPercent() -> Int? {
        guard let framework = dlopen(
            displayServicesPath,
            RTLD_NOW
        ) else {
            return nil
        }
        defer { dlclose(framework) }
        guard let getSymbol = dlsym(framework, "DisplayServicesGetBrightness") else {
            return nil
        }
        typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
        let getBrightness = unsafeBitCast(getSymbol, to: GetBrightness.self)
        var brightness: Float = 0
        guard getBrightness(CGMainDisplayID(), &brightness) == 0, brightness.isFinite else {
            return nil
        }
        return Int((min(max(brightness, 0), 1) * 100).rounded())
    }

    func setVolume(delta: Float) throws -> Bool {
        let device = try defaultOutputDevice()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        let readStatus = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value)
        guard readStatus == noErr else { throw SystemControllerError.audioOperation(readStatus) }

        let previousLevel = value
        value = min(max(value + delta * volumeStep, 0), 1)
        let writeStatus = AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float>.size),
            &value
        )
        guard writeStatus == noErr else { throw SystemControllerError.audioOperation(writeStatus) }
        return Int(previousLevel * 10) != Int(value * 10)
    }

    func setBrightness(delta: Float) throws -> Bool {
        guard delta != 0 else { return false }
        if let framework = dlopen(
            displayServicesPath,
            RTLD_NOW
        ) {
            defer { dlclose(framework) }
            if let getSymbol = dlsym(framework, "DisplayServicesGetBrightness"),
               let setSymbol = dlsym(framework, "DisplayServicesSetBrightness") {
                typealias GetBrightness = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
                typealias SetBrightness = @convention(c) (UInt32, Float) -> Int32
                let getBrightness = unsafeBitCast(getSymbol, to: GetBrightness.self)
                let setBrightness = unsafeBitCast(setSymbol, to: SetBrightness.self)
                var brightness: Float = 0
                let display = CGMainDisplayID()
                if getBrightness(display, &brightness) == 0, brightness.isFinite {
                    let adjusted = min(max(brightness + delta * 0.05, 0), 1)
                    if setBrightness(display, adjusted) == 0 {
                        return Int(brightness * 10) != Int(adjusted * 10)
                    }
                }
            }
        }

        let keyCode: CGKeyCode = delta > 0 ? 120 : 122
        let steps = min(max(Int(abs(delta).rounded()), 1), 10)
        for _ in 0..<steps {
            try postKeyPress(keyCode)
        }
        return false
    }

    func executeAction(for action: QuickAction) throws {
        switch action {
        case .mute:
            try toggleOutputMute()
        case .screenshot:
            triggerScreenshot()
        case .showDesktop:
            try postKeyPress(103)
        case .playPause:
            try postKeyPress(100)
        case .quickNotes:
            try openApplication(at: "/System/Applications/Notes.app", name: "Notes")
        case .closeWindow:
            try postKeyPress(13, flags: .maskCommand)
        case .calculator:
            try openApplication(at: "/System/Applications/Calculator.app", name: "Calculator")
        case .spotlight:
            try postKeyPress(49, flags: .maskCommand)
        }
    }

    func executeAction(type: UserActionType, target: String?) throws {
        switch type {
        case .launchApp:
            guard let target, !target.isEmpty else {
                throw SystemControllerError.invalidActionTarget(type.title)
            }
            try openApplication(at: target, name: URL(fileURLWithPath: target).lastPathComponent)
        case .openURL:
            guard let target,
                  let components = URLComponents(string: target),
                  ["http", "https"].contains(components.scheme?.lowercased() ?? ""),
                  let url = components.url,
                  NSWorkspace.shared.open(url) else {
                throw SystemControllerError.invalidActionTarget(type.title)
            }
        case .runShellCommand:
            guard let target,
                  let data = target.data(using: .utf8),
                  let arguments = try? JSONDecoder().decode([String].self, from: data),
                  let executable = arguments.first,
                  executable.hasPrefix("/"),
                  !executable.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw SystemControllerError.invalidActionTarget(type.title)
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = Array(arguments.dropFirst())
            do {
                try process.run()
            } catch {
                throw SystemControllerError.commandLaunchFailed(error.localizedDescription)
            }
        case .screenshot:
            try executeAction(for: .screenshot)
        case .toggleMute:
            try executeAction(for: .mute)
        case .showDesktop:
            try executeAction(for: .showDesktop)
        case .playPause:
            try executeAction(for: .playPause)
        case .quickNotes:
            try executeAction(for: .quickNotes)
        case .closeWindow:
            try executeAction(for: .closeWindow)
        case .calculator:
            try executeAction(for: .calculator)
        case .spotlight:
            try executeAction(for: .spotlight)
        }
    }

    func triggerScreenshot(completion: ((Result<Void, SystemControllerError>) -> Void)? = nil) {
        DispatchQueue.main.async {
            guard AXIsProcessTrusted() else {
                completion?(.failure(.accessibilityPermissionRequired))
                return
            }

            var completionMonitor: Any?
            var isFinishing = false
            completionMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp, .keyDown]
            ) { event in
                let selectionFinished = event.type != .keyDown || event.keyCode == 53
                guard selectionFinished else { return }

                DispatchQueue.main.async {
                    guard !isFinishing else { return }
                    isFinishing = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        if let completionMonitor {
                            NSEvent.removeMonitor(completionMonitor)
                        }
                        completion?(.success(()))
                    }
                }
            }

            guard completionMonitor != nil else {
                completion?(.failure(.screenshotCompletionMonitorFailed))
                return
            }

            guard let source = CGEventSource(stateID: .hidSystemState),
                  let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 21, keyDown: true),
                  let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 21, keyDown: false) else {
                if let completionMonitor {
                    NSEvent.removeMonitor(completionMonitor)
                }
                completion?(.failure(.eventPostFailed))
                return
            }

            let flags: CGEventFlags = [.maskCommand, .maskShift]
            keyDown.flags = flags
            keyUp.flags = flags
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }
    }

    private func toggleOutputMute() throws {
        let device = try defaultOutputDevice()
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let readStatus = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted)
        guard readStatus == noErr else { throw SystemControllerError.audioOperation(readStatus) }

        muted = muted == 0 ? 1 : 0
        let writeStatus = AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &muted
        )
        guard writeStatus == noErr else { throw SystemControllerError.audioOperation(writeStatus) }
    }

    private func defaultOutputDevice() throws -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        guard status == noErr else { throw SystemControllerError.audioOperation(status) }
        guard device != kAudioObjectUnknown else { throw SystemControllerError.unavailableOutputDevice }
        return device
    }

    private func postKeyPress(_ keyCode: CGKeyCode, flags: CGEventFlags = []) throws {
        guard AXIsProcessTrusted() else {
            throw SystemControllerError.accessibilityPermissionRequired
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            throw SystemControllerError.eventPostFailed
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func openApplication(at path: String, name: String) throws {
        let url = URL(fileURLWithPath: path)
        guard NSWorkspace.shared.open(url) else {
            throw SystemControllerError.applicationLaunchFailed(name)
        }
    }
}
