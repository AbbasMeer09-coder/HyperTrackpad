import AppKit
import Combine
import CoreGraphics

final class ModifierKeyMonitor: ObservableObject {
    @Published private(set) var isMonitoring = false
    @Published private(set) var isAnchored = false
    @Published private(set) var errorMessage: String?

    private var triggerKey = HapticFeedback.selectedTriggerKey
    private var keyboardEventTap: CFMachPort?
    private var cursorEventTap: CFMachPort?
    private var keyboardRunLoopSource: CFRunLoopSource?
    private var cursorRunLoopSource: CFRunLoopSource?
    private var anchorPosition: CGPoint?
    private var ghostLockActive = false
    private var triggerKeyIsDown = false
    private var cursorLockFailsafe: DispatchWorkItem?
    private var restoreRetry: DispatchWorkItem?
    private var restoreGeneration = 0
    private var wakeObserver: NSObjectProtocol?

    init() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recoverAfterWake()
        }
    }

    deinit {
        cursorLockFailsafe?.cancel()
        restoreRetry?.cancel()
        if let anchorPosition {
            CGWarpMouseCursorPosition(anchorPosition)
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        for source in [keyboardRunLoopSource, cursorRunLoopSource].compactMap({ $0 }) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        for tap in [keyboardEventTap, cursorEventTap].compactMap({ $0 }) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
    }

    func setMonitoring(_ enabled: Bool) {
        guard enabled != isMonitoring else { return }
        errorMessage = nil

        if enabled {
            installEventTap()
        } else {
            uninstallEventTap()
        }
    }

    func setTriggerKey(_ key: TriggerKey) {
        guard triggerKey != key else { return }
        restoreCursor()
        triggerKeyIsDown = false
        triggerKey = key
    }

    private func installEventTap() {
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        let flagsChangedMask = CGEventMask(1) << CGEventType.flagsChanged.rawValue

        guard let keyboardTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: flagsChangedMask,
            callback: modifierKeyEventTapCallback,
            userInfo: userInfo
        ) else {
            errorMessage = "Enable Input Monitoring and Accessibility for HyperTrack in System Settings, then try again."
            return
        }

        guard let keyboardSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, keyboardTap, 0) else {
            CFMachPortInvalidate(keyboardTap)
            errorMessage = "Could not create the modifier-key monitor run loop source."
            return
        }

        let pointerEventTypes: [CGEventType] = [
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged
        ]
        let pointerMask = pointerEventTypes.reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }

        guard let cursorTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: pointerMask,
            callback: modifierKeyEventTapCallback,
            userInfo: userInfo
        ) else {
            CFRunLoopSourceInvalidate(keyboardSource)
            CFMachPortInvalidate(keyboardTap)
            errorMessage = "Enable Input Monitoring and Accessibility for HyperTrack in System Settings, then try again."
            return
        }

        guard let cursorSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, cursorTap, 0) else {
            CFRunLoopSourceInvalidate(keyboardSource)
            CFMachPortInvalidate(keyboardTap)
            CFMachPortInvalidate(cursorTap)
            errorMessage = "Could not create the cursor-monitor run loop source."
            return
        }

        keyboardEventTap = keyboardTap
        cursorEventTap = cursorTap
        keyboardRunLoopSource = keyboardSource
        cursorRunLoopSource = cursorSource
        CFRunLoopAddSource(CFRunLoopGetMain(), keyboardSource, .commonModes)
        CFRunLoopAddSource(CFRunLoopGetMain(), cursorSource, .commonModes)
        CGEvent.tapEnable(tap: keyboardTap, enable: true)
        CGEvent.tapEnable(tap: cursorTap, enable: true)
        isMonitoring = true
    }

    private func uninstallEventTap() {
        restoreCursor()
        for source in [keyboardRunLoopSource, cursorRunLoopSource].compactMap({ $0 }) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        for tap in [keyboardEventTap, cursorEventTap].compactMap({ $0 }) {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        keyboardRunLoopSource = nil
        cursorRunLoopSource = nil
        keyboardEventTap = nil
        cursorEventTap = nil
        isMonitoring = false
    }

    fileprivate func handle(event type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            restoreCursor()
            triggerKeyIsDown = false
            for tap in [keyboardEventTap, cursorEventTap].compactMap({ $0 }) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if type == .flagsChanged,
           event.getIntegerValueField(.keyboardEventKeycode) == triggerKey.keyCode {
            let pressed = triggerKey.isPressed(afterFlagsChanged: event)
            if pressed != triggerKeyIsDown {
                triggerKeyIsDown = pressed
                if pressed && !ghostLockActive {
                    restoreGeneration += 1
                    restoreRetry?.cancel()
                    anchorPosition = event.location
                    ghostLockActive = true
                    scheduleCursorUnlockFailsafe()
                    DispatchQueue.main.async { self.isAnchored = true }
                } else if !pressed && ghostLockActive {
                    restoreCursor()
                }
            }
        }

        if ghostLockActive,
           [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type) {
            scheduleCursorUnlockFailsafe()
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func restoreCursor(retryCount: Int = 0, generation: Int? = nil) {
        let activeGeneration = generation ?? restoreGeneration
        guard activeGeneration == restoreGeneration else { return }
        guard let anchorPosition else { return }
        let target = NSScreen.screens.contains(where: { $0.frame.contains(anchorPosition) })
            ? anchorPosition
            : NSScreen.main.map { CGPoint(x: $0.visibleFrame.midX, y: $0.visibleFrame.midY) } ?? anchorPosition
        guard CGWarpMouseCursorPosition(target) == .success else {
            if retryCount < 3 {
                let retry = DispatchWorkItem { [weak self] in
                    self?.restoreCursor(retryCount: retryCount + 1, generation: activeGeneration)
                }
                restoreRetry = retry
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + (0.1 * pow(2, Double(retryCount))),
                    execute: retry
                )
            } else {
                ghostLockActive = false
                cursorLockFailsafe?.cancel()
                DispatchQueue.main.async {
                    self.isAnchored = false
                    self.errorMessage = "Could not restore the cursor to its anchor position; cursor lock was released."
                }
            }
            return
        }

        restoreRetry?.cancel()
        restoreRetry = nil
        cursorLockFailsafe?.cancel()
        cursorLockFailsafe = nil
        ghostLockActive = false
        self.anchorPosition = nil
        restoreGeneration += 1
        DispatchQueue.main.async {
            self.isAnchored = false
            self.errorMessage = nil
        }
    }

    private func scheduleCursorUnlockFailsafe() {
        cursorLockFailsafe?.cancel()
        let failsafe = DispatchWorkItem { [weak self] in
            guard let self, self.ghostLockActive else { return }
            self.restoreCursor()
        }
        cursorLockFailsafe = failsafe
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: failsafe)
    }

    private func recoverAfterWake() {
        guard isMonitoring else { return }
        let shouldRestore = anchorPosition != nil
        uninstallEventTap()
        installEventTap()
        if shouldRestore {
            restoreCursor()
        }
    }
}

private let modifierKeyEventTapCallback: CGEventTapCallBack = {
    _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<ModifierKeyMonitor>.fromOpaque(userInfo).takeUnretainedValue()
    return monitor.handle(event: type, event: event)
}
