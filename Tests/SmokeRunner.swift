import CoreGraphics
import Foundation

@main
struct SmokeRunner {
    static func main() throws {
        try verifyNativeGestures()
        try verifyGesturePointLimit()
        try verifyCoordinateConversion()
        try verifyMissingDisplayServices()
        print("HyperTrack smoke checks passed.")
    }

    private static func verifyGesturePointLimit() throws {
        let points = (0...500).map { index in
            CGPoint(x: CGFloat(index), y: CGFloat(index % 17))
        }
        guard DollarOneRecognizer().recognize(points) == nil else {
            throw SmokeTestError("Recognizer accepted a gesture above the 500-point limit.")
        }
    }

    private static func verifyNativeGestures() throws {
        let expected = Set(["S", "M", "W", "C", "O"])
        let recognizer = DollarOneRecognizer()
        let templates = DollarOneRecognizer.rawTemplates.filter { expected.contains($0.0) }
        guard templates.count == expected.count else {
            throw SmokeTestError("Expected five native gesture templates.")
        }

        for (name, points) in templates {
            guard let match = recognizer.recognize(points),
                  match.name == name,
                  match.score > 0.85 else {
                throw SmokeTestError("Native gesture \(name) failed the 85% confidence check.")
            }
        }
    }

    private static func verifyCoordinateConversion() throws {
        let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let screenY = TrackpadCoordinateConverter.pointerY(pointY: 640, screenFrame: frame)
        guard abs(screenY - 0.2) < 0.0001,
              abs(TrackpadCoordinateConverter.drawingY(fromTopLeftY: screenY, inverted: false) - 0.2) < 0.0001,
              abs(TrackpadCoordinateConverter.recognizerY(fromTopLeftY: screenY) - 0.8) < 0.0001 else {
            throw SmokeTestError("Coordinate conversion did not preserve upright screen orientation.")
        }
    }

    private static func verifyMissingDisplayServices() throws {
        let controller = SystemController(displayServicesPath: "/nonexistent/DisplayServices")
        guard controller.brightnessPercent() == nil else {
            throw SmokeTestError("Missing DisplayServices did not return nil brightness.")
        }
    }
}

private struct SmokeTestError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}
