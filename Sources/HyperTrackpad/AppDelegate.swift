import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let userPreferences = UserPreferences()
    let customGestureStore = CustomGestureStore()
    let multitouchManager = MultitouchManager()
    let modifierKeyMonitor = ModifierKeyMonitor()
    lazy var actionCoordinator = SystemActionCoordinator(
        manager: multitouchManager,
        userPreferences: userPreferences,
        gestureStore: customGestureStore
    )

    private var statusBarController: StatusBarController?
    private var overlayController: HUDOverlayPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        HapticFeedback.registerDefaults()
    }

    func configure(openWindow: @escaping (String) -> Void) {
        guard statusBarController == nil else { return }
        overlayController = HUDOverlayPanelController(
            multitouchManager: multitouchManager,
            actionCoordinator: actionCoordinator
        )
        statusBarController = StatusBarController(
            openManual: { openWindow("manual") },
            openPreferences: { openWindow("preferences") },
            openPermissions: { openWindow("permissions") },
            onTriggerKeyChanged: { [weak self] key in
                self?.multitouchManager.setTriggerKey(key)
                self?.modifierKeyMonitor.setTriggerKey(key)
            }
        )
    }
}

@MainActor
private final class HUDOverlayPanelController {
    private let panel: NSPanel
    private var subscription: AnyCancellable?
    private var screenParametersObserver: NSObjectProtocol?
    private var visibilityGeneration = 0

    init(multitouchManager: MultitouchManager, actionCoordinator: SystemActionCoordinator) {
        let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 800, height: 600)
        panel = NSPanel(
            contentRect: screenFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0
        panel.contentView = NSHostingView(
            rootView: HUDOverlayView(
                multitouchManager: multitouchManager,
                actionCoordinator: actionCoordinator
            )
        )

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.updatePanelFrame()
            }
        }

        subscription = Publishers.CombineLatest3(
            multitouchManager.$isTriggerPressed,
            actionCoordinator.$notificationMessage,
            actionCoordinator.$isTopBarExpanded
        )
            .map { $0.0 || $0.1 != nil || $0.2 }
            .removeDuplicates()
            .sink { [weak self] visible in
                DispatchQueue.main.async {
                    self?.setVisible(visible)
                }
            }
    }

    deinit {
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
    }

    private func setVisible(_ visible: Bool) {
        visibilityGeneration += 1
        let generation = visibilityGeneration
        if visible {
            updatePanelFrame()
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 0.96
            }
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                panel.animator().alphaValue = 0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                guard let self, self.visibilityGeneration == generation else { return }
                self.panel.orderOut(nil)
            }
        }

    }

    private func updatePanelFrame() {
        guard let screen = NSScreen.main else { return }
        panel.setFrame(screen.frame, display: true)
    }
}
