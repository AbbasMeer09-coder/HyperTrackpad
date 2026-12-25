import SwiftUI

struct HUDOverlayView: View {
    @ObservedObject var multitouchManager: MultitouchManager
    @ObservedObject var actionCoordinator: SystemActionCoordinator
    @AppStorage("invertDrawingY") private var invertDrawingY = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.clear

                if !actionCoordinator.stroke.isEmpty {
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
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .shadow(color: .cyan.opacity(0.95), radius: 11)
                    .shadow(color: .cyan.opacity(0.65), radius: 24)
                    .drawingGroup()
                }

                if multitouchManager.isTriggerPressed {
                    if actionCoordinator.activeZone == .left {
                        sliderPill(
                            icon: "sun.max.fill",
                            value: actionCoordinator.brightnessPercent,
                            color: .orange
                        )
                        .position(x: 86, y: geometry.size.height / 2)
                    } else if actionCoordinator.activeZone == .right {
                        sliderPill(
                            icon: "speaker.wave.2.fill",
                            value: actionCoordinator.volumePercent,
                            color: .cyan
                        )
                        .position(x: geometry.size.width - 86, y: geometry.size.height / 2)
                    }

                }

                if actionCoordinator.isTopBarExpanded || actionCoordinator.activeZone == .top {
                    HStack(spacing: 8) {
                        ForEach(Array(actionCoordinator.topBarSlots.enumerated()), id: \.element.id) { index, slot in
                            let selected = actionCoordinator.activeZone == .top
                                ? index == actionCoordinator.activeTopBarSlotIndex
                                : index == actionCoordinator.releasedTopBarSlotIndex
                            let highlight = actionCoordinator.releasedTopBarSlotIndex == index
                                ? Color.green
                                : Color.accentColor
                            VStack(spacing: 5) {
                                Image(systemName: slot.icon)
                                    .font(.system(size: selected ? 18 : 15, weight: .semibold))
                                Text(slot.title)
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(selected ? highlight : Color.primary.opacity(0.78))
                            .frame(minWidth: 58, minHeight: 52)
                            .padding(.horizontal, 6)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .fill(highlight.opacity(0.2))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                .stroke(highlight.opacity(0.8), lineWidth: 1.2)
                                        }
                                        .shadow(color: highlight.opacity(0.55), radius: 14)
                                }
                            }
                            .scaleEffect(selected ? 1.12 : 1)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(.white.opacity(0.24), lineWidth: 1))
                    .shadow(color: .black.opacity(0.24), radius: 22, y: 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)))
                }

                if let message = actionCoordinator.notificationMessage {
                    HStack(spacing: 9) {
                        Image(systemName: actionCoordinator.notificationIcon)
                            .foregroundStyle(actionCoordinator.notificationIsSuccess ? Color.green : Color.orange)
                        Text(message)
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay {
                        Capsule().stroke(
                            (actionCoordinator.notificationIsSuccess ? Color.green : Color.orange).opacity(0.5),
                            lineWidth: 1
                        )
                    }
                    .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
                    .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: actionCoordinator.activeTopBarSlotIndex)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: actionCoordinator.isTopBarExpanded)
            .animation(.easeInOut(duration: 0.18), value: actionCoordinator.activeZone)
            .animation(.easeInOut(duration: 0.18), value: actionCoordinator.notificationMessage)
        }
        .allowsHitTesting(false)
        .background(Color.clear)
    }

    private func sliderPill(icon: String, value: Int?, color: Color) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(color)
            RoundedRectangle(cornerRadius: 3)
                .fill(color.opacity(0.85))
                .frame(width: 6, height: 54)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(0.95))
                        .frame(height: CGFloat(value ?? 0) * 0.54)
                        .frame(maxHeight: 54, alignment: .bottom)
                }
                .clipShape(Capsule())
            Text("\(value.map(String.init) ?? "--")%")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(color.opacity(0.5), lineWidth: 1)
        }
        .shadow(color: color.opacity(0.35), radius: 18)
    }
}
