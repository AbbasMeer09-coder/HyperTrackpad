import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CustomizationView: View {
    @ObservedObject var userPreferences: UserPreferences
    @ObservedObject var gestureStore: CustomGestureStore
    @StateObject private var viewModel = CustomizationViewModel()

    private var selectedSlot: TopBarSlot? {
        userPreferences.topBarSlots.first(where: { $0.id == viewModel.selectedSlotID })
            ?? userPreferences.topBarSlots.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                slotManager
                gestureStudio
            }
            .padding(28)
        }
    }

    private var slotManager: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Top Bar Slot Manager")
                .font(.title2.weight(.semibold))
            Text("Drag slots to reorder them. Slide along the top edge and release to run the highlighted action.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ForEach(userPreferences.topBarSlots) { slot in
                    Button {
                        viewModel.selectedSlotID = slot.id
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: slot.icon)
                                .font(.title3.weight(.semibold))
                            Text(slot.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 76)
                        .padding(8)
                        .background(
                            selectedSlot?.id == slot.id ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.04),
                            in: RoundedRectangle(cornerRadius: 13)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 13)
                                .stroke(selectedSlot?.id == slot.id ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .draggable(slot.id.uuidString)
                    .dropDestination(for: String.self) { items, _ in
                        guard let rawID = items.first,
                              let sourceID = UUID(uuidString: rawID) else { return false }
                        userPreferences.moveSlot(from: sourceID, to: slot.id)
                        return true
                    }
                }
            }

            if selectedSlot != nil {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                    GridRow {
                        Text("Label").foregroundStyle(.secondary)
                        TextField("Slot label", text: slotBinding(\.title))
                    }
                    GridRow {
                        Text("Icon").foregroundStyle(.secondary)
                        TextField("SF Symbol name", text: slotBinding(\.icon))
                    }
                    GridRow {
                        Text("Action").foregroundStyle(.secondary)
                        Picker("Action", selection: slotBinding(\.actionType)) {
                            ForEach(UserActionType.allCases) { action in
                                Text(action.title).tag(action)
                            }
                        }
                        .labelsHidden()
                    }
                    GridRow {
                        Text("Target").foregroundStyle(.secondary)
                        HStack {
                            TextField(targetPlaceholder(for: selectedSlot?.actionType), text: targetBinding)
                            if selectedSlot?.actionType == .launchApp {
                                Button("Choose App…", action: chooseApplication)
                            }
                        }
                    }
                }
                .font(.subheadline)
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var gestureStudio: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Gesture Studio")
                .font(.title2.weight(.semibold))
            Text("Draw a custom shape here, record the stroke, then assign an action. Saved shapes are matched alongside built-in letters.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            GeometryReader { geometry in
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.primary.opacity(0.035))
                    Path { path in
                        for (index, point) in viewModel.recordedPoints.enumerated() {
                            let position = CGPoint(
                                x: point.x * geometry.size.width,
                                y: (1 - point.y) * geometry.size.height
                            )
                            if index == 0 { path.move(to: position) }
                            else { path.addLine(to: position) }
                        }
                    }
                    .stroke(.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .shadow(color: .cyan.opacity(0.6), radius: 8)
                    if viewModel.recordedPoints.isEmpty {
                        Text(viewModel.isRecording ? "Draw your shape…" : "Draw a custom shape here")
                            .foregroundStyle(.secondary)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 16))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard viewModel.isRecording, geometry.size.width > 0, geometry.size.height > 0 else { return }
                            let point = CGPoint(
                                x: min(max(value.location.x / geometry.size.width, 0), 1),
                                y: 1 - min(max(value.location.y / geometry.size.height, 0), 1)
                            )
                            if let previous = viewModel.recordedPoints.last {
                                guard hypot(previous.x - point.x, previous.y - point.y) > 0.003 else { return }
                            }
                            viewModel.recordedPoints.append(point)
                        }
                )
            }
            .frame(height: 190)

            HStack {
                Button(viewModel.isRecording ? "Finish Recording" : "Record Stroke") {
                    if viewModel.isRecording {
                        viewModel.isRecording = false
                    } else {
                        viewModel.recordedPoints.removeAll()
                        viewModel.isRecording = true
                    }
                }
                .buttonStyle(.borderedProminent)
                Text("\(viewModel.recordedPoints.count) points")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                GridRow {
                    Text("Gesture name").foregroundStyle(.secondary)
                    TextField("e.g. Open music", text: $viewModel.gestureName)
                }
                GridRow {
                    Text("Assign action").foregroundStyle(.secondary)
                    Picker("Action", selection: $viewModel.gestureAction) {
                        ForEach(UserActionType.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                    .labelsHidden()
                }
                if requiresTarget(viewModel.gestureAction) {
                    GridRow {
                        Text("Target").foregroundStyle(.secondary)
                        HStack {
                            TextField(targetPlaceholder(for: viewModel.gestureAction), text: $viewModel.gestureTarget)
                            if viewModel.gestureAction == .launchApp {
                                Button("Choose App…", action: chooseGestureApplication)
                            }
                        }
                    }
                }
            }
            HStack {
                Button("Save Gesture", action: saveGesture)
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.recordedPoints.count < 10)
                if requiresTarget(viewModel.gestureAction)
                    && viewModel.gestureTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("A target is required for this action.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let saveMessage = viewModel.saveMessage {
                Label(saveMessage, systemImage: viewModel.saveMessageIsSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(viewModel.saveMessageIsSuccess ? Color.green : Color.red)
                    .transition(.opacity)
            }

            Divider()
            Text("Saved Gestures")
                .font(.headline)
            if gestureStore.gestures.isEmpty {
                Text("No custom gestures saved yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(gestureStore.gestures) { gesture in
                    HStack(spacing: 10) {
                        Image(systemName: gesture.userAction?.defaultIcon ?? "scribble.variable")
                            .foregroundStyle(.cyan)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(gesture.name).font(.subheadline.weight(.medium))
                            Text(gesture.userAction?.title ?? gesture.actionType)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Delete", role: .destructive) {
                            gestureStore.delete(gesture)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var targetBinding: Binding<String> {
        Binding(
            get: { selectedSlot?.targetAppPath ?? "" },
            set: { value in
                guard var slot = selectedSlot else { return }
                slot.targetAppPath = value.isEmpty ? nil : value
                userPreferences.update(slot)
            }
        )
    }

    private func slotBinding<Value>(_ keyPath: WritableKeyPath<TopBarSlot, Value>) -> Binding<Value> {
        Binding(
            get: { selectedSlot?[keyPath: keyPath] ?? userPreferences.topBarSlots[0][keyPath: keyPath] },
            set: { value in
                guard var slot = selectedSlot else { return }
                slot[keyPath: keyPath] = value
                userPreferences.update(slot)
            }
        )
    }

    private func targetPlaceholder(for action: UserActionType?) -> String {
        switch action {
        case .launchApp: return "/Applications/App.app"
        case .openURL: return "https://example.com"
        case .runShellCommand: return "[\"/usr/bin/open\", \"-a\", \"Music\"]"
        default: return "Not required"
        }
    }

    private func saveGesture() {
        guard viewModel.recordedPoints.count >= 10 else { return }
        let target = viewModel.gestureTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        if requiresTarget(viewModel.gestureAction), target.isEmpty {
            showSaveMessage("Choose a target before saving.", success: false)
            return
        }
        let trimmedName = viewModel.gestureName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Custom \(viewModel.gestureAction.title)" : trimmedName
        guard gestureStore.addGesture(
            name: finalName,
            points: viewModel.recordedPoints,
            action: viewModel.gestureAction,
            targetAppPath: requiresTarget(viewModel.gestureAction) ? target : nil
        ) != nil else {
            showSaveMessage("Could not save the gesture.", success: false)
            return
        }
        showSaveMessage("Saved successfully! 🎉", success: true)
        viewModel.gestureName = ""
        viewModel.gestureTarget = ""
        viewModel.recordedPoints.removeAll()
        viewModel.isRecording = false
    }

    private func showSaveMessage(_ message: String, success: Bool) {
        viewModel.saveMessageGeneration += 1
        let generation = viewModel.saveMessageGeneration
        viewModel.saveMessage = message
        viewModel.saveMessageIsSuccess = success
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard viewModel.saveMessageGeneration == generation else { return }
            viewModel.saveMessage = nil
        }
    }

    private func chooseApplication() {
        guard let slot = selectedSlot else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            var updated = slot
            updated.targetAppPath = url.path
            userPreferences.update(updated)
        }
    }

    private func chooseGestureApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            viewModel.gestureTarget = url.path
        }
    }

    private func requiresTarget(_ action: UserActionType) -> Bool {
        action == .launchApp || action == .openURL || action == .runShellCommand
    }
}

private final class CustomizationViewModel: ObservableObject {
    @Published var selectedSlotID: UUID?
    @Published var gestureName = ""
    @Published var gestureAction: UserActionType = .launchApp
    @Published var gestureTarget = ""
    @Published var recordedPoints: [CGPoint] = []
    @Published var isRecording = false
    @Published var saveMessage: String?
    @Published var saveMessageIsSuccess = false
    @Published var saveMessageGeneration = 0
}
