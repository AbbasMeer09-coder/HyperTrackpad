import Combine
import CoreGraphics
import Foundation

enum UserActionType: String, CaseIterable, Identifiable, Codable {
    case launchApp
    case screenshot
    case toggleMute
    case showDesktop
    case openURL
    case runShellCommand
    case playPause
    case quickNotes
    case closeWindow
    case calculator
    case spotlight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launchApp: return "Launch App"
        case .screenshot: return "Screenshot"
        case .toggleMute: return "Toggle Mute"
        case .showDesktop: return "Show Desktop"
        case .openURL: return "Open URL"
        case .runShellCommand: return "Run Command (JSON arguments)"
        case .playPause: return "Media Play/Pause"
        case .quickNotes: return "Quick Notes"
        case .closeWindow: return "Close Window"
        case .calculator: return "Calculator"
        case .spotlight: return "Spotlight"
        }
    }

    var defaultIcon: String {
        switch self {
        case .launchApp: return "app"
        case .screenshot: return "viewfinder"
        case .toggleMute: return "speaker.slash"
        case .showDesktop: return "rectangle.on.rectangle"
        case .openURL: return "link"
        case .runShellCommand: return "terminal"
        case .playPause: return "playpause"
        case .quickNotes: return "note.text"
        case .closeWindow: return "xmark.app"
        case .calculator: return "plus.forwardslash.minus"
        case .spotlight: return "magnifyingglass"
        }
    }
}

struct TopBarSlot: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var icon: String
    var actionType: UserActionType
    var targetAppPath: String?

    init(
        id: UUID = UUID(),
        title: String,
        icon: String,
        actionType: UserActionType,
        targetAppPath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.actionType = actionType
        self.targetAppPath = targetAppPath
    }
}

struct UserGesture: Codable, Identifiable {
    var id: UUID
    var name: String
    var templatePoints: [CGPoint]
    var actionType: String
    var targetAppPath: String?

    init(
        id: UUID = UUID(),
        name: String,
        templatePoints: [CGPoint],
        actionType: String,
        targetAppPath: String? = nil
    ) {
        self.id = id
        self.name = name
        self.templatePoints = templatePoints
        self.actionType = actionType
        self.targetAppPath = targetAppPath
    }

    var userAction: UserActionType? {
        UserActionType(rawValue: actionType)
    }
}

final class CustomGestureStore: ObservableObject {
    @Published private(set) var gestures: [UserGesture] = []

    private let defaults: UserDefaults
    private let storageKey = "customGestures"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: storageKey) else { return }
        do {
            gestures = try JSONDecoder().decode([UserGesture].self, from: data)
        } catch {
            NSLog("Could not load saved gestures: %@", error.localizedDescription)
        }
    }

    func save(_ gesture: UserGesture) {
        var updated = gestures.filter { $0.id != gesture.id }
        updated.append(gesture)
        persist(updated)
    }

    @discardableResult
    func addGesture(
        name: String,
        points: [CGPoint],
        action: UserActionType,
        targetAppPath: String? = nil
    ) -> UserGesture? {
        let gesture = UserGesture(
            name: name,
            templatePoints: points,
            actionType: action.rawValue,
            targetAppPath: targetAppPath
        )
        var updated = gestures
        updated.append(gesture)
        return persist(updated) ? gesture : nil
    }

    func delete(_ gesture: UserGesture) {
        persist(gestures.filter { $0.id != gesture.id })
    }

    @discardableResult
    private func persist(_ updated: [UserGesture]) -> Bool {
        do {
            let data = try JSONEncoder().encode(updated)
            defaults.set(data, forKey: storageKey)
            gestures = updated
            return true
        } catch {
            NSLog("Could not save gestures: %@", error.localizedDescription)
            return false
        }
    }
}

final class UserPreferences: ObservableObject {
    @Published private(set) var topBarSlots: [TopBarSlot] = []

    private let defaults: UserDefaults
    private let storageKey = "topBarSlots"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey) {
            do {
                let slots = try JSONDecoder().decode([TopBarSlot].self, from: data)
                topBarSlots = slots.isEmpty ? Self.defaultSlots : slots
                if slots.isEmpty { persist() }
            } catch {
                NSLog("Could not load top bar slots: %@", error.localizedDescription)
                topBarSlots = Self.defaultSlots
                persist()
            }
        } else {
            topBarSlots = Self.defaultSlots
            persist()
        }
    }

    func update(_ slot: TopBarSlot) {
        guard let index = topBarSlots.firstIndex(where: { $0.id == slot.id }) else { return }
        var updated = topBarSlots
        updated[index] = slot
        topBarSlots = updated
        persist()
    }

    func moveSlot(from sourceID: UUID, to destinationID: UUID) {
        guard let source = topBarSlots.firstIndex(where: { $0.id == sourceID }),
              let destination = topBarSlots.firstIndex(where: { $0.id == destinationID }),
              source != destination else { return }
        var updated = topBarSlots
        let slot = updated.remove(at: source)
        updated.insert(slot, at: destination)
        topBarSlots = updated
        persist()
    }

    private func persist() {
        do {
            defaults.set(try JSONEncoder().encode(topBarSlots), forKey: storageKey)
        } catch {
            NSLog("Could not save top bar slots: %@", error.localizedDescription)
        }
    }

    private static let defaultSlots = [
        TopBarSlot(title: "Mute", icon: "speaker.slash", actionType: .toggleMute),
        TopBarSlot(title: "Screenshot", icon: "viewfinder", actionType: .screenshot),
        TopBarSlot(title: "Desktop", icon: "rectangle.on.rectangle", actionType: .showDesktop),
        TopBarSlot(title: "Notes", icon: "note.text", actionType: .quickNotes),
        TopBarSlot(title: "Calculator", icon: "plus.forwardslash.minus", actionType: .calculator)
    ]
}
