import AppKit
import Combine
import CoreGraphics

final class SystemActionCoordinator: ObservableObject {
    @Published private(set) var statusMessage = "Hold right Option and move the pointer to control."
    @Published private(set) var errorMessage: String?
    @Published private(set) var stroke: [CGPoint] = []
    @Published private(set) var notificationMessage: String?
    @Published private(set) var notificationIcon = "sparkles"
    @Published private(set) var notificationIsSuccess = false
    @Published private(set) var volumePercent: Int?
    @Published private(set) var brightnessPercent: Int?
    @Published private(set) var activeQuickAction = "Mute"
    @Published private(set) var activeZone: TrackpadZone = .center
    @Published private(set) var isTopBarExpanded = false
    @Published private(set) var releasedTopBarSlotIndex: Int?

    let userPreferences: UserPreferences

    private let manager: MultitouchManager
    private let gestureStore: CustomGestureStore
    private let systemController: SystemController
    private let prepareForScreenshot: () -> Void
    private let finishScreenshot: () -> Void
    private let recognizer = DollarOneRecognizer()
    private var subscriptions = Set<AnyCancellable>()
    private var adjustmentAnchorY: CGFloat?
    private var lastZone: TrackpadZone = .center
    private var hasActiveTouch = false
    private var notificationGeneration = 0
    private var topBarGeneration = 0

    var topBarSlots: [TopBarSlot] { userPreferences.topBarSlots }
    var activeTopBarSlotIndex: Int { manager.activeTopBarSlotIndex }

    init(
        manager: MultitouchManager,
        userPreferences: UserPreferences,
        gestureStore: CustomGestureStore,
        systemController: SystemController = SystemController(),
        prepareForScreenshot: @escaping () -> Void = {},
        finishScreenshot: @escaping () -> Void = {}
    ) {
        self.manager = manager
        self.userPreferences = userPreferences
        self.gestureStore = gestureStore
        self.systemController = systemController
        self.prepareForScreenshot = prepareForScreenshot
        self.finishScreenshot = finishScreenshot
        manager.setTopBarSlotCount(userPreferences.topBarSlots.count)

        userPreferences.$topBarSlots
            .sink { [weak self] slots in
                self?.manager.setTopBarSlotCount(slots.count)
            }
            .store(in: &subscriptions)
        gestureStore.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &subscriptions)

        manager.$currentFrame
            .sink { [weak self] frame in self?.consume(frame) }
            .store(in: &subscriptions)
        manager.$isTriggerPressed
            .dropFirst()
            .sink { [weak self] pressed in
                if pressed {
                    self?.beginStroke()
                } else {
                    self?.finishStroke()
                }
            }
            .store(in: &subscriptions)
    }

    private func beginStroke() {
        stroke = []
        adjustmentAnchorY = nil
        hasActiveTouch = false
        errorMessage = nil
        notificationMessage = nil
        releasedTopBarSlotIndex = nil
        isTopBarExpanded = false
        activeZone = .center
        if let value = try? systemController.volumePercent() {
            volumePercent = value
        }
        brightnessPercent = systemController.brightnessPercent()
        statusMessage = "Move the pointer to draw a gesture or use an edge control."
    }

    private func consume(_ frame: TouchFrame) {
        guard manager.isTriggerPressed else {
            hasActiveTouch = false
            return
        }
        if frame.touches.contains(where: { $0.state == .lifted }) {
            hasActiveTouch = false
            finishStroke()
            return
        }
        guard let touch = frame.touches.first(where: { $0.state != .lifted }) else {
            if hasActiveTouch {
                hasActiveTouch = false
                finishStroke()
            }
            return
        }
        if !hasActiveTouch {
            notificationMessage = nil
        }
        hasActiveTouch = true
        activeZone = frame.activeZone
        if frame.activeZone != .top, releasedTopBarSlotIndex == nil {
            isTopBarExpanded = false
        }

        if frame.activeZone == .center {
            let point = CGPoint(x: touch.x, y: touch.y)
            if let previous = stroke.last {
                if stroke.count < 500, previous.distance(to: point) > 0.0015 {
                    stroke.append(point)
                }
            } else if stroke.count < 500 {
                stroke.append(point)
            }
        }
        if frame.activeZone == .top {
            let selectedIndex = manager.activeTopBarSlotIndex
            if userPreferences.topBarSlots.indices.contains(selectedIndex) {
                activeQuickAction = userPreferences.topBarSlots[selectedIndex].title
            }
            isTopBarExpanded = true
            releasedTopBarSlotIndex = nil
        }

        if frame.activeZone != lastZone {
            lastZone = frame.activeZone
            adjustmentAnchorY = touch.y
            return
        }

        guard frame.activeZone == .left || frame.activeZone == .right else {
            adjustmentAnchorY = nil
            return
        }

        let turboMultiplier = manager.isTurboMode ? 1.7 : 1.0
        let threshold = 0.035 / CGFloat(manager.scrollSensitivity * turboMultiplier)
        guard let adjustmentAnchorY, abs(touch.y - adjustmentAnchorY) >= threshold else { return }

        let movingUp = touch.y < adjustmentAnchorY
        let direction: Float = movingUp == manager.invertSliderDirection ? -1 : 1
        let delta = direction * Float(turboMultiplier)
        self.adjustmentAnchorY = touch.y
        do {
            let crossedThreshold: Bool
            if frame.activeZone == .left {
                crossedThreshold = try systemController.setBrightness(delta: delta)
                brightnessPercent = systemController.brightnessPercent()
                statusMessage = delta > 0 ? "Brightness up." : "Brightness down."
            } else {
                crossedThreshold = try systemController.setVolume(delta: delta)
                volumePercent = try systemController.volumePercent()
                statusMessage = delta > 0 ? "Volume up." : "Volume down."
            }
            if crossedThreshold {
                HapticFeedback.thresholdTick(triggerHeld: manager.isTriggerKeyPhysicallyHeld)
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "Edge control failed."
        }
    }

    private func finishStroke() {
        let finishedZone = lastZone
        defer {
            stroke = []
            adjustmentAnchorY = nil
            lastZone = .center
            activeZone = .center
            hasActiveTouch = false
        }

        if finishedZone == .top {
            executeTopBarSlot(at: manager.activeTopBarSlotIndex)
            return
        }

        if let match = recognizer.recognize(stroke, customGestures: gestureStore.gestures) {
            if let gesture = match.customGesture, let action = gesture.userAction {
                execute(action, target: gesture.targetAppPath, message: "Ran \(gesture.name).")
                let succeeded = errorMessage == nil
                showNotification(
                    feedbackText("\(action.title) ('\(gesture.name)')", succeeded: succeeded),
                    success: succeeded,
                    icon: action.defaultIcon
                )
                return
            }
            if let action = action(forGesture: match.name) {
                perform(action, message: "Recognized \(match.name) (\(Int(match.score * 100))%).")
                let succeeded = errorMessage == nil
                showNotification(
                    feedbackText("\(actionTitle(for: action)) (Letter '\(match.name)')", succeeded: succeeded),
                    success: succeeded,
                    icon: icon(for: action)
                )
                return
            }
        }

        if finishedZone == .bottom, stroke.count < 8 {
            perform(.playPause, message: "Media play/pause.")
        } else if finishedZone == .center, stroke.count >= 2 {
            statusMessage = "Gesture not recognized. Try a saved or built-in shape."
            showNotification("Gesture not recognized. Try again", success: false, icon: "questionmark.circle")
        }
    }

    private func executeTopBarSlot(at index: Int) {
        guard userPreferences.topBarSlots.indices.contains(index) else { return }
        let slot = userPreferences.topBarSlots[index]
        activeQuickAction = slot.title
        releasedTopBarSlotIndex = index
        isTopBarExpanded = true
        topBarGeneration += 1
        let generation = topBarGeneration
        execute(slot.actionType, target: slot.targetAppPath, message: "\(slot.title).")
        let succeeded = errorMessage == nil
        showNotification(
            feedbackText(slot.title, succeeded: succeeded),
            success: succeeded,
            icon: slot.icon
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
            guard let self, self.topBarGeneration == generation else { return }
            self.isTopBarExpanded = false
            self.releasedTopBarSlotIndex = nil
        }
    }

    private func showNotification(_ message: String, success: Bool, icon: String) {
        notificationGeneration += 1
        let generation = notificationGeneration
        notificationMessage = message
        notificationIcon = icon
        notificationIsSuccess = success
        DispatchQueue.main.asyncAfter(deadline: .now() + (success ? 1.2 : 2.2)) { [weak self] in
            guard let self, self.notificationGeneration == generation else { return }
            self.notificationMessage = nil
        }
    }

    private func feedbackText(_ message: String, succeeded: Bool) -> String {
        guard !succeeded, let errorMessage else { return message }
        return "\(message) — \(errorMessage)"
    }

    private func actionTitle(for action: QuickAction) -> String {
        switch action {
        case .mute: return "Toggle Mute"
        case .screenshot: return "Area Screenshot"
        case .showDesktop: return "Show Desktop"
        case .playPause: return "Media"
        case .quickNotes: return "Quick Notes"
        case .closeWindow: return "Close Window"
        case .calculator: return "Calculator"
        case .spotlight: return "Spotlight"
        }
    }

    private func icon(for action: QuickAction) -> String {
        switch action {
        case .mute: return "speaker.slash"
        case .screenshot: return "viewfinder"
        case .showDesktop: return "rectangle.on.rectangle"
        case .playPause: return "playpause"
        case .quickNotes: return "note.text"
        case .closeWindow: return "xmark.app"
        case .calculator: return "plus.forwardslash.minus"
        case .spotlight: return "magnifyingglass"
        }
    }

    private func action(forGesture name: String) -> QuickAction? {
        switch name {
        case "S": return .screenshot
        case "M": return .mute
        case "W": return .closeWindow
        case "C": return .calculator
        case "O": return .quickNotes
        case "V": return .playPause
        case "T": return .spotlight
        default: return nil
        }
    }

    private func perform(_ action: QuickAction, message: String) {
        if action == .screenshot {
            triggerScreenshot(message: message)
            return
        }
        do {
            try systemController.executeAction(for: action)
            statusMessage = message
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "Action failed."
        }
    }

    private func execute(_ action: UserActionType, target: String?, message: String) {
        if action == .screenshot {
            triggerScreenshot(message: message)
            return
        }
        do {
            try systemController.executeAction(type: action, target: target)
            statusMessage = message
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "Action failed."
        }
    }

    private func triggerScreenshot(message: String) {
        prepareForScreenshot()
        statusMessage = message
        errorMessage = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.systemController.triggerScreenshot { [weak self] result in
                guard let self else { return }
                self.finishScreenshot()
                if case .failure(let error) = result {
                    self.errorMessage = error.localizedDescription
                    self.statusMessage = "Action failed."
                }
            }
        }
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}
