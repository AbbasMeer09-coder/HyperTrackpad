import CoreGraphics

struct GestureMatch {
    let name: String
    let score: CGFloat
    let customGesture: UserGesture?
}

struct DollarOneRecognizer {
    private struct Template {
        let name: String
        let points: [CGPoint]
        let customGesture: UserGesture?
    }

    private let sampleCount = 64
    private let squareSize: CGFloat = 250
    private let minimumScore: CGFloat = 0.32
    private let templates: [Template]

    init() {
        templates = Self.rawTemplates.flatMap { name, points in
            let bottomUpPoints = points.map { CGPoint(x: $0.x, y: 100 - $0.y) }
            return [bottomUpPoints, Array(bottomUpPoints.reversed())].compactMap {
                Self.normalized($0, sampleCount: 64, squareSize: 250)
                    .map { Template(name: name, points: $0, customGesture: nil) }
            }
        }
    }

    func recognize(_ input: [CGPoint], customGestures: [UserGesture] = []) -> GestureMatch? {
        guard (2...500).contains(input.count) else { return nil }
        let recognitionPoints = input.map {
            CGPoint(x: $0.x, y: TrackpadCoordinateConverter.recognizerY(fromTopLeftY: $0.y))
        }
        guard let candidate = Self.normalized(
            recognitionPoints,
            sampleCount: sampleCount,
            squareSize: squareSize
        ) else {
            return nil
        }

        let customTemplates = customGestures.compactMap { gesture -> Template? in
            guard (2...500).contains(gesture.templatePoints.count) else { return nil }
            guard let points = Self.normalized(
                gesture.templatePoints,
                sampleCount: sampleCount,
                squareSize: squareSize
            ) else { return nil }
            return Template(name: gesture.name, points: points, customGesture: gesture)
        }
        let best = (templates + customTemplates)
            .map { (template: $0, distance: Self.bestAngleDistance(candidate, $0.points)) }
            .min { $0.distance < $1.distance }

        guard let best else { return nil }
        let halfDiagonal = 0.5 * sqrt(squareSize * squareSize * 2)
        let score = max(0, min(1, 1 - best.distance / halfDiagonal))
        guard score >= minimumScore else { return nil }
        return GestureMatch(name: best.template.name, score: score, customGesture: best.template.customGesture)
    }

    static let rawTemplates: [(String, [CGPoint])] = [
        ("S", [
            CGPoint(x: 90, y: 10), CGPoint(x: 45, y: 10), CGPoint(x: 10, y: 28),
            CGPoint(x: 10, y: 43), CGPoint(x: 25, y: 52), CGPoint(x: 75, y: 58),
            CGPoint(x: 90, y: 70), CGPoint(x: 85, y: 88), CGPoint(x: 55, y: 98),
            CGPoint(x: 10, y: 95)
        ]),
        ("M", [
            CGPoint(x: 10, y: 95), CGPoint(x: 10, y: 10), CGPoint(x: 48, y: 55),
            CGPoint(x: 88, y: 10), CGPoint(x: 90, y: 95)
        ]),
        ("W", [
            CGPoint(x: 10, y: 10), CGPoint(x: 28, y: 95), CGPoint(x: 50, y: 48),
            CGPoint(x: 72, y: 95), CGPoint(x: 90, y: 10)
        ]),
        ("C", [
            CGPoint(x: 88, y: 18), CGPoint(x: 66, y: 8), CGPoint(x: 38, y: 10),
            CGPoint(x: 18, y: 28), CGPoint(x: 10, y: 53), CGPoint(x: 18, y: 78),
            CGPoint(x: 40, y: 94), CGPoint(x: 68, y: 92), CGPoint(x: 88, y: 80)
        ]),
        ("O", (0..<33).map { index in
            let angle = CGFloat(index) * 2 * .pi / 32
            return CGPoint(x: 50 + 42 * cos(angle), y: 50 + 42 * sin(angle))
        }),
        ("V", [
            CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 95), CGPoint(x: 90, y: 10)
        ]),
        ("T", [
            CGPoint(x: 10, y: 10), CGPoint(x: 90, y: 10), CGPoint(x: 50, y: 10),
            CGPoint(x: 50, y: 95)
        ])
    ]

    private static func normalized(
        _ input: [CGPoint],
        sampleCount: Int,
        squareSize: CGFloat
    ) -> [CGPoint]? {
        guard input.count >= 2,
              let sampled = resample(input, count: sampleCount),
              let rotated = rotateToIndicativeAngle(sampled),
              let scaled = scalePreservingAspectRatio(rotated, size: squareSize) else {
            return nil
        }
        return translateToOrigin(scaled)
    }

    private static func resample(_ points: [CGPoint], count: Int) -> [CGPoint]? {
        guard count > 1, points.count > 1 else { return nil }
        let interval = pathLength(points) / CGFloat(count - 1)
        guard interval > 0 else { return nil }

        var source = points
        var result = [source[0]]
        var accumulated: CGFloat = 0
        var index = 1

        while index < source.count {
            let distance = source[index - 1].distance(to: source[index])
            if distance == 0 {
                index += 1
                continue
            }
            if accumulated + distance >= interval {
                let ratio = (interval - accumulated) / distance
                let point = CGPoint(
                    x: source[index - 1].x + ratio * (source[index].x - source[index - 1].x),
                    y: source[index - 1].y + ratio * (source[index].y - source[index - 1].y)
                )
                result.append(point)
                source.insert(point, at: index)
                accumulated = 0
                index += 1
            } else {
                accumulated += distance
                index += 1
            }
        }
        if result.count == count - 1, let last = source.last {
            result.append(last)
        }
        guard result.count >= count else { return nil }
        return Array(result.prefix(count))
    }

    private static func rotateToIndicativeAngle(_ points: [CGPoint]) -> [CGPoint]? {
        guard let first = points.first else { return nil }
        let center = centroid(points)
        let angle = atan2(center.y - first.y, center.x - first.x)
        return points.map { rotate($0, around: center, by: -angle) }
    }

    private static func scalePreservingAspectRatio(_ points: [CGPoint], size: CGFloat) -> [CGPoint]? {
        guard let first = points.first else { return nil }
        let minX = points.map(\.x).min() ?? first.x
        let maxX = points.map(\.x).max() ?? first.x
        let minY = points.map(\.y).min() ?? first.y
        let maxY = points.map(\.y).max() ?? first.y
        let longestSide = max(maxX - minX, maxY - minY)
        guard longestSide > 0 else { return nil }
        let scale = size / longestSide
        return points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) }
    }

    private static func translateToOrigin(_ points: [CGPoint]) -> [CGPoint] {
        let center = centroid(points)
        return points.map { CGPoint(x: $0.x - center.x, y: $0.y - center.y) }
    }

    private static func bestAngleDistance(_ candidate: [CGPoint], _ template: [CGPoint]) -> CGFloat {
        let range: CGFloat = .pi / 4
        let threshold: CGFloat = .pi / 90
        let phi = 0.5 * (-1 + sqrt(5))
        var lower = -range
        var upper = range
        var x1 = phi * lower + (1 - phi) * upper
        var x2 = (1 - phi) * lower + phi * upper
        var f1 = distanceAtAngle(candidate, template, x1)
        var f2 = distanceAtAngle(candidate, template, x2)

        while abs(upper - lower) > threshold {
            if f1 < f2 {
                upper = x2
                x2 = x1
                f2 = f1
                x1 = phi * lower + (1 - phi) * upper
                f1 = distanceAtAngle(candidate, template, x1)
            } else {
                lower = x1
                x1 = x2
                f1 = f2
                x2 = (1 - phi) * lower + phi * upper
                f2 = distanceAtAngle(candidate, template, x2)
            }
        }
        return min(f1, f2)
    }

    private static func distanceAtAngle(_ candidate: [CGPoint], _ template: [CGPoint], _ angle: CGFloat) -> CGFloat {
        let center = centroid(candidate)
        let rotated = candidate.map { rotate($0, around: center, by: angle) }
        return pathDistance(rotated, template)
    }

    private static func pathDistance(_ lhs: [CGPoint], _ rhs: [CGPoint]) -> CGFloat {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return .greatestFiniteMagnitude }
        return zip(lhs, rhs).reduce(CGFloat.zero) { $0 + $1.0.distance(to: $1.1) } / CGFloat(lhs.count)
    }

    private static func pathLength(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(CGFloat.zero) { $0 + $1.0.distance(to: $1.1) }
    }

    private static func centroid(_ points: [CGPoint]) -> CGPoint {
        let total = points.reduce(CGPoint.zero) { $0 + $1 }
        return CGPoint(x: total.x / CGFloat(points.count), y: total.y / CGFloat(points.count))
    }

    private static func rotate(_ point: CGPoint, around center: CGPoint, by angle: CGFloat) -> CGPoint {
        let x = point.x - center.x
        let y = point.y - center.y
        return CGPoint(
            x: x * cos(angle) - y * sin(angle) + center.x,
            y: x * sin(angle) + y * cos(angle) + center.y
        )
    }
}

private extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }

    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y)
    }
}
