import CoreGraphics

enum TrackpadCoordinateConverter {
    static func topLeftY(fromBottomLeftY y: CGFloat) -> CGFloat {
        1 - y
    }

    static func pointerY(pointY: CGFloat, screenFrame: CGRect) -> CGFloat {
        guard screenFrame.height > 0 else { return 0 }
        let bottomLeftY = (pointY - screenFrame.minY) / screenFrame.height
        return topLeftY(fromBottomLeftY: bottomLeftY)
    }

    static func drawingY(fromTopLeftY y: CGFloat, inverted: Bool) -> CGFloat {
        inverted ? topLeftY(fromBottomLeftY: y) : y
    }

    static func recognizerY(fromTopLeftY y: CGFloat) -> CGFloat {
        topLeftY(fromBottomLeftY: y)
    }
}
