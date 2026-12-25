import SwiftUI

struct InteractivePlaygroundView: View {
    @ObservedObject var multitouchManager: MultitouchManager
    @ObservedObject var actionCoordinator: SystemActionCoordinator
    @AppStorage("invertDrawingY") private var invertDrawingY = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Live Playground")
                .font(.title2.weight(.semibold))
            Text("Hold the trigger key and move on the trackpad. Your live stroke and active zone appear here.")
                .foregroundStyle(.secondary)

            GeometryReader { geometry in
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(.quaternary)

                    Path { path in
                        path.move(to: CGPoint(x: geometry.size.width / 2, y: 0))
                        path.addLine(to: CGPoint(x: geometry.size.width / 2, y: geometry.size.height))
                        path.move(to: CGPoint(x: 0, y: geometry.size.height / 2))
                        path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height / 2))
                    }
                    .stroke(.white.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))

                    VStack {
                        Text("TOP · \(actionCoordinator.activeQuickAction.uppercased())")
                        Spacer()
                        HStack {
                            Text("LEFT\nBRIGHTNESS")
                            Spacer()
                            Text("RIGHT\nVOLUME")
                        }
                        Spacer()
                        Text("BOTTOM · MEDIA")
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(14)

                    Path { path in
                        for (index, point) in actionCoordinator.stroke.enumerated() {
                            let position = CGPoint(
                                x: point.x * geometry.size.width,
                                y: TrackpadCoordinateConverter.drawingY(
                                    fromTopLeftY: point.y,
                                    inverted: invertDrawingY
                                ) * geometry.size.height
                            )
                            if index == 0 {
                                path.move(to: position)
                            } else {
                                path.addLine(to: position)
                            }
                        }
                    }
                    .stroke(.cyan, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .shadow(color: .cyan.opacity(0.8), radius: 8)

                    ForEach(multitouchManager.currentFrame.touches, id: \.id) { touch in
                        Circle()
                            .fill(touch.state == .lifted ? .gray : .white)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().stroke(.cyan, lineWidth: 2))
                            .shadow(color: .cyan.opacity(0.8), radius: 10)
                            .position(
                                x: touch.x * geometry.size.width,
                                y: TrackpadCoordinateConverter.drawingY(
                                    fromTopLeftY: touch.y,
                                    inverted: invertDrawingY
                                ) * geometry.size.height
                            )
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .overlay {
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(.primary.opacity(0.12), lineWidth: 1)
                }
            }
            .frame(minHeight: 250)

            Label(
                actionCoordinator.statusMessage,
                systemImage: multitouchManager.isTriggerPressed ? "hand.point.up.left.fill" : "hand.point.up.left"
            )
            .font(.subheadline)
            .foregroundStyle(multitouchManager.isTriggerPressed ? .mint : .secondary)
        }
        .padding(28)
    }
}
