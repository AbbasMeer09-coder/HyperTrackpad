import AppKit
import ApplicationServices
import SwiftUI

private enum DashboardTab: String, CaseIterable, Identifiable {
    case guide = "Guide & Edges"
    case gestures = "Gesture Inks"
    case playground = "Live Playground"
    case customization = "Customization"
    case preferences = "Preferences"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .guide: return "book"
        case .gestures: return "scribble.variable"
        case .playground: return "scope"
        case .customization: return "slider.horizontal.3"
        case .preferences: return "gearshape"
        }
    }
}

struct UserManualView: View {
    @ObservedObject var appDelegate: AppDelegate
    @ObservedObject var multitouchManager: MultitouchManager
    @ObservedObject var actionCoordinator: SystemActionCoordinator
    @ObservedObject var modifierKeyMonitor: ModifierKeyMonitor
    @ObservedObject var userPreferences: UserPreferences
    @ObservedObject var customGestureStore: CustomGestureStore
    @StateObject private var viewModel: DashboardViewModel

    init(
        appDelegate: AppDelegate,
        multitouchManager: MultitouchManager,
        actionCoordinator: SystemActionCoordinator,
        modifierKeyMonitor: ModifierKeyMonitor,
        userPreferences: UserPreferences,
        customGestureStore: CustomGestureStore,
        showPermissionsInitially: Bool = false
    ) {
        self.appDelegate = appDelegate
        self.multitouchManager = multitouchManager
        self.actionCoordinator = actionCoordinator
        self.modifierKeyMonitor = modifierKeyMonitor
        self.userPreferences = userPreferences
        self.customGestureStore = customGestureStore
        _viewModel = StateObject(
            wrappedValue: DashboardViewModel(selection: showPermissionsInitially ? .preferences : .guide)
        )
    }

    private var permissionsAvailable: Bool {
        CGPreflightListenEventAccess() && appDelegate.isAccessibilityTrusted
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            tabBar
            Group {
                switch viewModel.selection {
                case .guide:
                    guideTab
                case .gestures:
                    gesturesTab
                case .playground:
                    InteractivePlaygroundView(
                        multitouchManager: multitouchManager,
                        actionCoordinator: actionCoordinator
                    )
                case .customization:
                    CustomizationView(
                        userPreferences: userPreferences,
                        gestureStore: customGestureStore
                    )
                case .preferences:
                    PreferencesView(
                        multitouchManager: multitouchManager,
                        modifierKeyMonitor: modifierKeyMonitor
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 850, minHeight: 550)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(
                    LinearGradient(colors: [.cyan, .blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 3) {
                Text("HyperTrack")
                    .font(.title2.weight(.bold))
                Text("Your trackpad as a spatial macro surface")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Label(
                permissionsAvailable ? "Active & Ready" : "Accessibility Permissions Required",
                systemImage: permissionsAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(permissionsAvailable ? Color.green : Color.orange)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background((permissionsAvailable ? Color.green : Color.orange).opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 18)
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(DashboardTab.allCases) { tab in
                Button {
                    viewModel.selection = tab
                } label: {
                    Label(tab.rawValue, systemImage: tab.icon)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(viewModel.selection == tab ? Color.accentColor : Color.secondary)
                        .background {
                            if viewModel.selection == tab {
                                RoundedRectangle(cornerRadius: 9).fill(Color.accentColor.opacity(0.12))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }

        .padding(6)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 13))
        .padding(.horizontal, 28)
        .padding(.bottom, 16)
    }

    private var guideTab: some View {
        HStack(spacing: 26) {
            trackpadDiagram
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 15) {
                Text("Explore the surface")
                    .font(.title2.weight(.semibold))
                Text("Hold your trigger key to activate. Slide along an edge or draw a letter in the center.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                edgeLegend("sun.max.fill", "Left Edge", "Brightness · Slide up/down", .orange)
                edgeLegend("speaker.wave.2.fill", "Right Edge", "Volume · Slide up/down", .blue)
                edgeLegend("bolt.fill", "Top Edge / Dynamic Island Shelf", "Slide across your slots, then release to run one", .purple)
                edgeLegend("backward.end.fill", "Bottom Edge", "Media timeline / Play-pause", .green)
                edgeLegend("scribble.variable", "Center Canvas", "Draw letters to trigger apps", .cyan)
                Label(actionCoordinator.statusMessage, systemImage: "sparkles")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
            .frame(maxWidth: 340)
        }
        .padding(28)
    }

    private var trackpadDiagram: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(LinearGradient(colors: [Color(nsColor: .controlBackgroundColor), .black.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                    .overlay(RoundedRectangle(cornerRadius: 30).stroke(.white.opacity(0.24), lineWidth: 1))
                    .shadow(color: .black.opacity(0.15), radius: 22, y: 10)
                VStack(spacing: 0) {
                    diagramEdge("⚡ Top Edge / Dynamic Notch: Quick Actions", color: .purple)
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        diagramEdge("☀️ Left Edge: Brightness (Slide Up/Down)", color: .orange, vertical: true)
                        Spacer(minLength: 8)
                        Text("✍️ Center\nDraw letters")
                            .font(.headline.weight(.medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.cyan)
                            .shadow(color: .cyan.opacity(0.8), radius: 12)
                        Spacer(minLength: 8)
                        diagramEdge("🔊 Right Edge: Volume (Slide Up/Down)", color: .blue, vertical: true)
                    }
                    Spacer(minLength: 0)
                    diagramEdge("🎞️ Bottom Edge: Media Timeline Scrub", color: .green)
                }
                .padding(14)
                .frame(width: size.width, height: size.height)
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                        .padding(68)
                }
            }

        }
        .frame(minWidth: 300, minHeight: 300)
    }

    private var gesturesTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Gesture Inks")
                .font(.title2.weight(.semibold))
            Text("Draw a single continuous stroke while holding the trigger key.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 14)], spacing: 14) {
                gestureCard("S", action: "Area Screenshot", symbol: "viewfinder", color: .green, path: "S")
                gestureCard("M", action: "Toggle Mute", symbol: "speaker.slash", color: .blue, path: "M")
                gestureCard("W", action: "Close Window", symbol: "xmark.app", color: .orange, path: "W")
                gestureCard("C", action: "Calculator", symbol: "plus.forwardslash.minus", color: .purple, path: "C")
                gestureCard("O", action: "Quick Notes", symbol: "note.text", color: .cyan, path: "O")
                gestureCard("V", action: "Media Play/Pause", symbol: "playpause", color: .mint, path: "V")
                gestureCard("T", action: "Spotlight", symbol: "magnifyingglass", color: .pink, path: "T")
            }
            Spacer(minLength: 0)
        }
        .padding(28)
    }

    private func edgeLegend(_ symbol: String, _ title: String, _ detail: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func diagramEdge(_ title: String, color: Color, vertical: Bool = false) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(color)
            .padding(vertical ? 9 : 8)
            .padding(.horizontal, vertical ? 5 : 10)
            .frame(maxWidth: vertical ? 86 : .infinity)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.45), lineWidth: 1))
            .shadow(color: color.opacity(0.3), radius: 8)
            .rotationEffect(vertical ? .degrees(-90) : .zero)
    }

    private func gestureCard(_ letter: String, action: String, symbol: String, color: Color, path: String) -> some View {
        HStack(spacing: 14) {
            Text(path)
                .font(.system(size: 48, weight: .medium, design: .rounded))
                .foregroundStyle(color)
                .frame(width: 68, height: 68)
                .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 6) {
                Text("'\(letter)'").font(.headline)
                Label(action, systemImage: symbol)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(color)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(0.18), lineWidth: 1))
    }
}

private final class DashboardViewModel: ObservableObject {
    @Published var selection: DashboardTab

    init(selection: DashboardTab) {
        self.selection = selection
    }
}
