import AppKit

enum TriggerKey: String, CaseIterable, Identifiable, Codable {
    case fnKey = "fn / Globe (Bottom Left)"
    case leftShift = "Left Shift ⇧ (Left Hand)"
    case leftOption = "Left Option ⌥ (Left Hand)"
    case capsLock = "Caps Lock (Left Hand)"
    case leftControl = "Left Control ⌃ (Left Hand)"
    case leftCommand = "Left Command ⌘ (Left Hand)"
    case rightShift = "Right Shift ⇧ (Right Hand)"
    case rightControl = "Right Control ⌃ (Right Hand)"
    case rightOption = "Right Option ⌥ (Right Hand)"
    case rightCommand = "Right Command ⌘ (Right Hand)"

    var id: String { rawValue }

    var title: String { rawValue }

    var isLeftHandedTrigger: Bool {
        self == .fnKey || self == .leftShift || self == .leftOption || self == .capsLock
            || self == .leftControl || self == .leftCommand
    }

    var keyCode: Int64 {
        switch self {
        case .fnKey: return 63
        case .leftShift: return 56
        case .leftOption: return 58
        case .capsLock: return 57
        case .leftControl: return 59
        case .leftCommand: return 55
        case .rightShift: return 60
        case .rightControl: return 62
        case .rightOption: return 61
        case .rightCommand: return 54
        }
    }

    func isPressed(afterFlagsChanged event: CGEvent) -> Bool {
        let flags = event.flags.rawValue
        switch self {
        case .fnKey:
            return flags & CGEventFlags.maskSecondaryFn.rawValue != 0
        case .leftShift:
            return flags & DeviceModifierMask.leftShift != 0
        case .leftOption:
            return flags & DeviceModifierMask.leftOption != 0
        case .capsLock:
            return flags & CGEventFlags.maskAlphaShift.rawValue != 0
        case .leftControl:
            return flags & DeviceModifierMask.leftControl != 0
        case .leftCommand:
            return flags & DeviceModifierMask.leftCommand != 0
        case .rightShift:
            return flags & DeviceModifierMask.rightShift != 0
        case .rightControl:
            return flags & DeviceModifierMask.rightControl != 0
        case .rightOption:
            return flags & DeviceModifierMask.rightOption != 0
        case .rightCommand:
            return flags & DeviceModifierMask.rightCommand != 0
        }
    }
}

// Device-dependent event.flags masks from the public IOLLEvent definitions.
private enum DeviceModifierMask {
    static let leftControl: UInt64 = 0x00000001
    static let leftShift: UInt64 = 0x00000002
    static let rightShift: UInt64 = 0x00000004
    static let leftCommand: UInt64 = 0x00000008
    static let rightCommand: UInt64 = 0x00000010
    static let leftOption: UInt64 = 0x00000020
    static let rightOption: UInt64 = 0x00000040
    static let rightControl: UInt64 = 0x00002000
}

enum HapticFeedback {
    private static let hapticsEnabledKey = "isHapticsEnabled"
    private static let triggerKeyKey = "hyperTrackTriggerKey"

    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: hapticsEnabledKey)
    }

    static var selectedTriggerKey: TriggerKey {
        guard let rawValue = UserDefaults.standard.string(forKey: triggerKeyKey) else {
            return .rightOption
        }
        if let key = TriggerKey(rawValue: rawValue) {
            return key
        }
        switch rawValue {
        case "fn": return .fnKey
        case "capsLock": return .capsLock
        case "rightOption": return .rightOption
        default: return .rightOption
        }
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            hapticsEnabledKey: false,
            "invertSliderDirection": false,
            triggerKeyKey: TriggerKey.rightOption.rawValue
        ])
    }

    static func setEnabled(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: hapticsEnabledKey)
    }

    static func setTriggerKey(_ key: TriggerKey) {
        UserDefaults.standard.set(key.rawValue, forKey: triggerKeyKey)
    }

    static func thresholdTick(triggerHeld: Bool) {
        guard triggerHeld, isEnabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(
            .levelChange,
            performanceTime: .now
        )
    }
}
