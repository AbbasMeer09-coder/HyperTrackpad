import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var isAccessibilityTrusted = AXIsProcessTrusted()
    let userPreferences = UserPreferences()
    let customGestureStore = CustomGestureStore()
    let multitouchManager = MultitouchManager()
    let modifierKeyMonitor = ModifierKeyMonitor()
    lazy var actionCoordinator = SystemActionCoordinator(
        manager: multitouchManager,
        userPreferences: userPreferences,
        gestureStore: customGestureStore,
        prepareForScreenshot: { [weak self] in self?.prepareForScreenshot() },
        finishScreenshot: { [weak self] in self?.finishScreenshot() }
    )

    private var statusBarController: StatusBarController?
    private var overlayController: HUDOverlayPanelController?
    private var dashboardPreviousActivationPolicy: NSApplication.ActivationPolicy?
    private var activationObserver: NSObjectProtocol?
    private var windowActivationObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        HapticFeedback.registerDefaults()
        refreshPermissionState()
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissionState()
            }
        }
        windowActivationObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            Task { @MainActor [weak self] in
                self?.configureWindow(for: window)
            }
        }
        NSApp.windows.forEach(configureWindow)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    deinit {
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
        if let windowActivationObserver {
            NotificationCenter.default.removeObserver(windowActivationObserver)
        }
    }

    func refreshPermissionState() {
        isAccessibilityTrusted = AXIsProcessTrusted()
    }

    private func configureWindow(for window: NSWindow) {
        if window.title == "HyperTrack" {
            let dashboardStyle: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
            if window.styleMask != dashboardStyle {
                window.styleMask = dashboardStyle
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        guard let closeButton = window.standardWindowButton(.closeButton) else { return }
        closeButton.target = self
        closeButton.action = #selector(hideWindow(_:))
    }

    @objc private func hideWindow(_ sender: NSButton) {
        sender.window?.orderOut(nil)
        restoreDashboardActivationPolicyIfNeeded()
    }

    private func restoreDashboardActivationPolicyIfNeeded() {
        guard let previousPolicy = dashboardPreviousActivationPolicy,
              !NSApp.windows.contains(where: { $0.isVisible && !($0 is NSPanel) }) else { return }
        dashboardPreviousActivationPolicy = nil
        NSApp.setActivationPolicy(previousPolicy)
    }

    private func prepareForScreenshot() {
        overlayController?.hideForScreenshot()
        modifierKeyMonitor.releaseCursor()
    }

    private func finishScreenshot() {
        overlayController?.restoreAfterScreenshot()
    }

    func configure(openWindow: @escaping (String) -> Void) {
        guard statusBarController == nil else { return }
        overlayController = HUDOverlayPanelController(
            multitouchManager: multitouchManager,
            actionCoordinator: actionCoordinator
        )
        statusBarController = StatusBarController(
            openManual: { [weak self] in self?.showDashboard(openWindow) },
            openPreferences: { openWindow("preferences") },
            openPermissions: { openWindow("permissions") },
            onTriggerKeyChanged: { [weak self] key in
                self?.multitouchManager.setTriggerKey(key)
                self?.modifierKeyMonitor.setTriggerKey(key)
            }
        )
    }

    private func showDashboard(_ openWindow: @escaping (String) -> Void) {
        if dashboardPreviousActivationPolicy == nil {
            dashboardPreviousActivationPolicy = NSApp.activationPolicy()
        }
        NSApp.setActivationPolicy(.regular)
        openWindow("manual")
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak self] in
            guard let window = NSApp.windows.first(where: { $0.title == "HyperTrack" }) else { return }
            self?.configureWindow(for: window)
        }
    }
}

@MainActor
private final class HUDOverlayPanelController {
    private let panel: NSPanel
    private var subscription: AnyCancellable?
    private var screenParametersObserver: NSObjectProtocol?
    private var visibilityGeneration = 0
    private var requestedVisibility = false
    private var isScreenshotSuppressed = false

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
        requestedVisibility = visible
        guard !isScreenshotSuppressed else {
            panel.alphaValue = 0
            panel.orderOut(nil)
            return
        }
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

    func hideForScreenshot() {
        isScreenshotSuppressed = true
        visibilityGeneration += 1
        panel.alphaValue = 0
        panel.orderOut(nil)
    }

    func restoreAfterScreenshot() {
        isScreenshotSuppressed = false
        setVisible(requestedVisibility)
    }

    private func updatePanelFrame() {
        guard let screen = NSScreen.main else { return }
        panel.setFrame(screen.frame, display: true)
    }
}
