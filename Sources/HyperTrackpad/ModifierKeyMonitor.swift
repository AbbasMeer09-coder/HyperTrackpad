import AppKit
import Combine
import CoreGraphics

final class ModifierKeyMonitor: ObservableObject {
    @Published private(set) var isMonitoring = false
    @Published private(set) var isAnchored = false
    @Published private(set) var errorMessage: String?

    private var triggerKey = HapticFeedback.selectedTriggerKey
    private var cursorEventTap: CFMachPort?
    private var cursorRunLoopSource: CFRunLoopSource?
    private var globalFlagsMonitor: Any?
    private var localFlagsMonitor: Any?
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
        removeFlagsChangedMonitors()
        if let cursorRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), cursorRunLoopSource, .commonModes)
        }
        if let cursorEventTap {
            CGEvent.tapEnable(tap: cursorEventTap, enable: false)
            CFMachPortInvalidate(cursorEventTap)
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

    func releaseCursor() {
        restoreGeneration += 1
        restoreRetry?.cancel()
        restoreRetry = nil
        cursorLockFailsafe?.cancel()
        cursorLockFailsafe = nil
        ghostLockActive = false
        anchorPosition = nil
        isAnchored = false
        errorMessage = nil
    }

    private func installEventTap() {
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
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
            errorMessage = "Enable Input Monitoring and Accessibility for HyperTrack in System Settings, then try again."
            return
        }

        guard let cursorSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, cursorTap, 0) else {
            CFMachPortInvalidate(cursorTap)
            errorMessage = "Could not create the cursor-monitor run loop source."
            return
        }

        cursorEventTap = cursorTap
        cursorRunLoopSource = cursorSource
        CFRunLoopAddSource(CFRunLoopGetMain(), cursorSource, .commonModes)
        CGEvent.tapEnable(tap: cursorTap, enable: true)

        guard let globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: .flagsChanged,
            handler: { [weak self] event in
                self?.handleFlagsChanged(event: event)
            }
        ) else {
            uninstallEventTap()
            errorMessage = "Global modifier-key monitoring is unavailable. Enable Input Monitoring for HyperTrack in System Settings."
            return
        }
        globalFlagsMonitor = globalMonitor

        guard let localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: .flagsChanged,
            handler: { [weak self] event in
                self?.handleFlagsChanged(event: event)
                return event
            }
        ) else {
            uninstallEventTap()
            errorMessage = "Local modifier-key monitoring could not be started."
            return
        }
        localFlagsMonitor = localMonitor
        isMonitoring = true
    }

    private func uninstallEventTap() {
        restoreCursor()
        removeFlagsChangedMonitors()
        if let cursorRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), cursorRunLoopSource, .commonModes)
        }
        if let cursorEventTap {
            CGEvent.tapEnable(tap: cursorEventTap, enable: false)
            CFMachPortInvalidate(cursorEventTap)
        }
        cursorRunLoopSource = nil
        cursorEventTap = nil
        isMonitoring = false
    }

    private func removeFlagsChangedMonitors() {
        if let globalFlagsMonitor {
            NSEvent.removeMonitor(globalFlagsMonitor)
            self.globalFlagsMonitor = nil
        }
        if let localFlagsMonitor {
            NSEvent.removeMonitor(localFlagsMonitor)
            self.localFlagsMonitor = nil
        }
    }

    fileprivate func handle(event type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            restoreCursor()
            triggerKeyIsDown = false
            if let cursorEventTap {
                CGEvent.tapEnable(tap: cursorEventTap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if ghostLockActive,
           [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged].contains(type) {
            scheduleCursorUnlockFailsafe()
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleFlagsChanged(event: NSEvent) {
        guard Int64(event.keyCode) == triggerKey.keyCode,
              let cgEvent = event.cgEvent else {
            return
        }

        let pressed = triggerKey.isPressed(afterFlagsChanged: cgEvent)
        if pressed != triggerKeyIsDown {
            triggerKeyIsDown = pressed
            if pressed && !ghostLockActive {
                restoreGeneration += 1
                restoreRetry?.cancel()
                anchorPosition = cgEvent.location
                ghostLockActive = true
                scheduleCursorUnlockFailsafe()
                DispatchQueue.main.async { self.isAnchored = true }
            } else if !pressed && ghostLockActive {
                restoreCursor()
            }
        }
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
