import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Darwin

enum TrackpadZone: String, CaseIterable, Identifiable {
    case left
    case right
    case top
    case bottom
    case center

    var id: String { rawValue }
}

enum TouchState {
    case down
    case moving
    case lifted
}

struct TrackpadTouch {
    let id: Int
    let x: CGFloat
    let y: CGFloat
    let pressure: CGFloat
    let state: TouchState
}

struct TouchFrame {
    let touches: [TrackpadTouch]
    let activeZone: TrackpadZone
}

private struct MTPoint {
    var x: Float
    var y: Float
}

private struct MTVector {
    var position: MTPoint
    var velocity: MTPoint
}

private struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var pathIndex: Int32
    var state: UInt32
    var fingerID: Int32
    var handID: Int32
    var normalizedVector: MTVector
    var size: Float
    var field9: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absoluteVector: MTVector
    var field14: Int32
    var field15: Int32
    var zDensity: Float
}

private typealias MTFrameCallback = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?,
    Int,
    Double,
    Int
) -> Void
private typealias MTCreateDefaultFunction = @convention(c) () -> UnsafeMutableRawPointer?
private typealias MTRegisterCallbackFunction = @convention(c) (
    UnsafeMutableRawPointer,
    MTFrameCallback
) -> Void
private typealias MTDeviceStartFunction = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
private typealias MTDeviceStopFunction = @convention(c) (UnsafeMutableRawPointer) -> Int32
private typealias MTDeviceReleaseFunction = @convention(c) (UnsafeMutableRawPointer) -> Void

private final class MTCallbackRegistry {
    static let shared = MTCallbackRegistry()

    private let lock = NSLock()
    private weak var storedManager: MultitouchManager?

    var manager: MultitouchManager? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storedManager
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storedManager = newValue
        }
    }
}

final class MultitouchManager: ObservableObject {
    @Published private(set) var currentFrame = TouchFrame(touches: [], activeZone: .center)
    @Published private(set) var isTriggerPressed = false
    @Published private(set) var isTriggerKeyPhysicallyHeld = false
    @Published private(set) var isMonitoring = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isTurboMode = false
    @Published private(set) var isUsingPrivateMultitouch = false
    @Published private(set) var activeTopBarSlotIndex = 0
    @Published private(set) var triggerKey: TriggerKey
    @Published var scrollSensitivity = 1.0
    @Published var invertSliderDirection: Bool {
        didSet {
            UserDefaults.standard.set(invertSliderDirection, forKey: "invertSliderDirection")
        }
    }
    @Published private(set) var trackingModeDescription = "Starting global tracking…"

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var lastTouch: TrackpadTouch?
    private var frameGeneration = 0
    private let frameLock = NSLock()
    private var pendingFrame: TouchFrame?
    private var pendingTurboMode: Bool?
    private var frameTimer: DispatchSourceTimer?
    private var mtFramework: UnsafeMutableRawPointer?
    private var mtDevice: UnsafeMutableRawPointer?
    private var mtUnregisterCallback: MTRegisterCallbackFunction?
    private var mtDeviceStop: MTDeviceStopFunction?
    private var mtDeviceRelease: MTDeviceReleaseFunction?
    private var usesPrivateMultitouch = false
    private var topBarSlotCount = 5
    private var wakeObserver: NSObjectProtocol?

    init() {
        triggerKey = HapticFeedback.selectedTriggerKey
        invertSliderDirection = UserDefaults.standard.bool(forKey: "invertSliderDirection")
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.restartAfterWake()
        }
        startMonitoring()
    }

    deinit {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        frameTimer?.cancel()
        stopPrivateMultitouch()
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
    }

    func startMonitoring() {
        guard eventTap == nil else { return }

        usesPrivateMultitouch = startPrivateMultitouch()
        isUsingPrivateMultitouch = usesPrivateMultitouch
        let eventTypes: [CGEventType] = [
            .flagsChanged,
        ]
        let pointerEventTypes: [CGEventType] = usesPrivateMultitouch ? [] : [
            .mouseMoved,
            .leftMouseDown,
            .leftMouseUp,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged
        ]
        let mask = (eventTypes + pointerEventTypes).reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: multitouchEventTapCallback,
            userInfo: userInfo
        ) else {
            stopPrivateMultitouch()
            usesPrivateMultitouch = false
            isUsingPrivateMultitouch = false
            trackingModeDescription = "Global tracking unavailable"
            errorMessage = "Input Monitoring permission is required for global pointer tracking."
            return
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            stopPrivateMultitouch()
            usesPrivateMultitouch = false
            isUsingPrivateMultitouch = false
            trackingModeDescription = "Global tracking unavailable"
            errorMessage = "Could not create the global pointer-monitor run loop source."
            return
        }

        eventTap = tap
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        isMonitoring = true
        startFrameTimer()
        errorMessage = nil
        trackingModeDescription = usesPrivateMultitouch
            ? "Raw trackpad contacts (private framework)"
            : "Global pointer fallback (raw contacts unavailable)"
    }

    func stopMonitoring() {
        stopPrivateMultitouch()
        usesPrivateMultitouch = false
        isUsingPrivateMultitouch = false
        publishPendingFrame()
        publishLiftedTouch()
        publishPendingFrame()
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
            CFMachPortInvalidate(eventTap)
        }
        runLoopSource = nil
        eventTap = nil
        isMonitoring = false
        isTriggerPressed = false
        isTriggerKeyPhysicallyHeld = false
        trackingModeDescription = "Global tracking stopped"
        frameTimer?.cancel()
        frameTimer = nil
    }

    func setTriggerKey(_ key: TriggerKey) {
        guard key != triggerKey else { return }
        if isTriggerPressed {
            isTriggerKeyPhysicallyHeld = false
            publishPendingFrame()
            publishLiftedTouch()
            publishPendingFrame()
            isTriggerPressed = false
        }
        triggerKey = key
        HapticFeedback.setTriggerKey(key)
    }

    fileprivate func handle(event type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            isTriggerKeyPhysicallyHeld = false
            if isTriggerPressed {
                publishPendingFrame()
            }
            isTriggerPressed = false
            publishLiftedTouch()
            return
        }

        if type == .flagsChanged,
           event.getIntegerValueField(.keyboardEventKeycode) == triggerKey.keyCode {
            let pressed = triggerKey.isPressed(afterFlagsChanged: event)
            guard pressed != isTriggerPressed else { return }
            isTriggerKeyPhysicallyHeld = pressed && triggerKey != .capsLock
            if !pressed {
                publishPendingFrame()
            }
            isTriggerPressed = pressed

            if usesPrivateMultitouch {
                return
            } else if isTriggerPressed {
                publishPointer(at: NSEvent.mouseLocation, state: .down)
            } else {
                publishLiftedTouch()
            }
            return
        }

        guard !usesPrivateMultitouch,
              isTriggerPressed,
              [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
               .rightMouseDragged, .otherMouseDragged].contains(type) else {
            return
        }

        publishPointer(at: NSEvent.mouseLocation, state: lastTouch == nil ? .down : .moving)
    }

    private func publishPointer(at point: CGPoint, state: TouchState) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }),
              screen.frame.width > 0,
              screen.frame.height > 0 else {
            return
        }

        let x = min(max((point.x - screen.frame.minX) / screen.frame.width, 0), 1)
        let y = min(max(TrackpadCoordinateConverter.pointerY(pointY: point.y, screenFrame: screen.frame), 0), 1)
        let touch = TrackpadTouch(id: 0, x: x, y: y, pressure: 0, state: state)
        lastTouch = touch
        enqueueFrame(TouchFrame(touches: [touch], activeZone: zone(atX: x, y: y)), turboMode: false)
    }

    fileprivate func enqueuePrivateFrame(_ rawTouches: [MTTouch]) {
        let touches = rawTouches.map { touch -> TrackpadTouch in
            let candidates = [touch.size, touch.zDensity].filter { $0.isFinite && (0...1).contains($0) }
            return TrackpadTouch(
                id: Int(touch.fingerID),
                x: unit(touch.normalizedVector.position.x),
                y: TrackpadCoordinateConverter.topLeftY(
                    fromBottomLeftY: unit(touch.normalizedVector.position.y)
                ),
                pressure: CGFloat(candidates.max() ?? 0),
                state: touchState(for: touch.state)
            )
        }

        let activeTouches = touches.filter { $0.state != .lifted }
        let zoneTouches = activeTouches.isEmpty ? touches : activeTouches
        let activeZone = zoneTouches.isEmpty
            ? TrackpadZone.center
            : zone(
                atX: zoneTouches.map(\.x).reduce(0, +) / CGFloat(zoneTouches.count),
                y: zoneTouches.map(\.y).reduce(0, +) / CGFloat(zoneTouches.count)
            )
        enqueueFrame(
            TouchFrame(touches: touches, activeZone: activeZone),
            turboMode: touches.contains { $0.state != .lifted && $0.pressure > 0.7 }
        )
    }

    private func startPrivateMultitouch() -> Bool {
        guard MemoryLayout<MTTouch>.stride == 96,
              MemoryLayout<MTTouch>.offset(of: \.normalizedVector) == 32,
              MemoryLayout<MTTouch>.offset(of: \.size) == 48,
              MemoryLayout<MTTouch>.offset(of: \.zDensity) == 92,
              let framework = dlopen(
                "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                RTLD_NOW
              ) else {
            return false
        }

        guard let createSymbol = dlsym(framework, "MTDeviceCreateDefault"),
              let registerSymbol = dlsym(framework, "MTRegisterContactFrameCallback"),
              let unregisterSymbol = dlsym(framework, "MTUnregisterContactFrameCallback"),
              let startSymbol = dlsym(framework, "MTDeviceStart"),
              let stopSymbol = dlsym(framework, "MTDeviceStop"),
              let releaseSymbol = dlsym(framework, "MTDeviceRelease") else {
            dlclose(framework)
            return false
        }

        let create = unsafeBitCast(createSymbol, to: MTCreateDefaultFunction.self)
        let register = unsafeBitCast(registerSymbol, to: MTRegisterCallbackFunction.self)
        let unregister = unsafeBitCast(unregisterSymbol, to: MTRegisterCallbackFunction.self)
        let start = unsafeBitCast(startSymbol, to: MTDeviceStartFunction.self)
        let stop = unsafeBitCast(stopSymbol, to: MTDeviceStopFunction.self)
        let release = unsafeBitCast(releaseSymbol, to: MTDeviceReleaseFunction.self)

        guard let device = create() else {
            dlclose(framework)
            return false
        }

        MTCallbackRegistry.shared.manager = self
        register(device, mtContactFrameCallback)
        let status = start(device, 0)
        guard status == 0 else {
            unregister(device, mtContactFrameCallback)
            release(device)
            MTCallbackRegistry.shared.manager = nil
            dlclose(framework)
            return false
        }

        mtFramework = framework
        mtDevice = device
        mtUnregisterCallback = unregister
        mtDeviceStop = stop
        mtDeviceRelease = release
        return true
    }

    private func restartAfterWake() {
        guard isMonitoring else { return }
        stopMonitoring()
        startMonitoring()
    }

    private func stopPrivateMultitouch() {
        if let mtDevice {
            mtUnregisterCallback?(mtDevice, mtContactFrameCallback)
            _ = mtDeviceStop?(mtDevice)
            mtDeviceRelease?(mtDevice)
        }
        MTCallbackRegistry.shared.manager = nil
        if let mtFramework {
            dlclose(mtFramework)
        }
        mtFramework = nil
        mtDevice = nil
        mtUnregisterCallback = nil
        mtDeviceStop = nil
        mtDeviceRelease = nil
    }

    private func enqueueFrame(_ frame: TouchFrame, turboMode: Bool?) {
        frameLock.lock()
        if frame.touches.isEmpty,
           pendingFrame?.touches.contains(where: { $0.state == .lifted }) == true {
            pendingTurboMode = turboMode
            frameLock.unlock()
            return
        }
        pendingFrame = frame
        pendingTurboMode = turboMode
        frameLock.unlock()
    }

    private func publishPendingFrame() {
        frameLock.lock()
        let frame = pendingFrame
        let turboMode = pendingTurboMode
        pendingFrame = nil
        pendingTurboMode = nil
        frameLock.unlock()

        if let frame {
            if let touch = frame.touches.first(where: { $0.state != .lifted }),
               frame.activeZone == .top {
                let slotCount = max(topBarSlotCount, 1)
                activeTopBarSlotIndex = min(
                    slotCount - 1,
                    max(0, Int(touch.x * CGFloat(slotCount)))
                )
            }
            currentFrame = frame
        }

        if let turboMode {
            isTurboMode = turboMode
        }
    }

    func setTopBarSlotCount(_ count: Int) {
        topBarSlotCount = max(count, 1)
        activeTopBarSlotIndex = min(activeTopBarSlotIndex, topBarSlotCount - 1)
    }

    private func startFrameTimer() {
        guard frameTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(
            deadline: .now() + .nanoseconds(16_666_667),
            repeating: .nanoseconds(16_666_667),
            leeway: .milliseconds(2)
        )
        timer.setEventHandler { [weak self] in
            self?.publishPendingFrame()
        }
        frameTimer = timer
        timer.resume()
    }

    private func unit(_ value: Float) -> CGFloat {
        guard value.isFinite else { return 0 }
        return CGFloat(min(max(value, 0), 1))
    }

    private func touchState(for state: UInt32) -> TouchState {
        switch state {
        case 1, 3: return .down
        case 2, 4: return .moving
        case 0, 5, 6, 7: return .lifted
        default: return .lifted
        }
    }

    private func publishLiftedTouch() {
        let activeTouches = currentFrame.touches.filter { $0.state != .lifted }
        if !activeTouches.isEmpty {
            enqueueFrame(
                TouchFrame(
                    touches: activeTouches.map {
                    TrackpadTouch(id: $0.id, x: $0.x, y: $0.y, pressure: $0.pressure, state: .lifted)
                    },
                    activeZone: currentFrame.activeZone
                ),
                turboMode: false
            )
        } else if let lastTouch {
            enqueueFrame(
                TouchFrame(
                    touches: [
                        TrackpadTouch(
                            id: lastTouch.id,
                            x: lastTouch.x,
                            y: lastTouch.y,
                            pressure: lastTouch.pressure,
                            state: .lifted
                        )
                    ],
                    activeZone: zone(atX: lastTouch.x, y: lastTouch.y)
                ),
                turboMode: false
            )
        } else {
            return
        }
        self.lastTouch = nil
        frameGeneration += 1
        let generation = frameGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.frameGeneration == generation, !self.isTriggerPressed else { return }
            self.enqueueFrame(
                TouchFrame(touches: [], activeZone: self.currentFrame.activeZone),
                turboMode: false
            )
        }
    }

    private func zone(atX x: CGFloat, y: CGFloat) -> TrackpadZone {
        if y < 0.15 { return .top }
        if x < 0.1 { return .left }
        if x > 0.9 { return .right }
        if y > 0.9 { return .bottom }
        return .center
    }
}

private let mtContactFrameCallback: MTFrameCallback = {
    _, touches, count, _, _ in
    guard (0...32).contains(count),
          let manager = MTCallbackRegistry.shared.manager else {
        return
    }
    let frame: [MTTouch]
    if count == 0 {
        frame = []
    } else if let touches {
        let touchBuffer = touches.assumingMemoryBound(to: MTTouch.self)
        frame = Array(UnsafeBufferPointer(start: touchBuffer, count: count))
    } else {
        return
    }
    manager.enqueuePrivateFrame(frame)
}

private let multitouchEventTapCallback: CGEventTapCallBack = {
    _, type, event, userInfo in
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let manager = Unmanaged<MultitouchManager>.fromOpaque(userInfo).takeUnretainedValue()
    manager.handle(event: type, event: event)
    return Unmanaged.passUnretained(event)
}
