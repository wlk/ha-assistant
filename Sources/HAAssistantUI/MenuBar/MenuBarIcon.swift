import AppKit

/// The logo as a menu bar glyph: a chevron for the roof, a keycap for the house. The symbol on the
/// key tells how the last action went.
enum MenuBarIcon: CaseIterable {
    case idle
    case done
    /// No answer came back. The action may have run.
    case unsure
    case attention

    private static let size = NSSize(width: 18, height: 18)

    /// Drawn in code, so it is sharp at every scale. As a template image it follows the menu bar's color.
    var image: NSImage {
        let image = NSImage(size: Self.size, flipped: true) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            Self.roof.stroke()
            Self.key.fill()

            NSGraphicsContext.current?.compositingOperation = .destinationOut
            cutOutSymbol()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = accessibilityDescription
        return image
    }

    private var accessibilityDescription: String {
        switch self {
        case .idle: "HA assistant"
        case .done: "HA assistant: done"
        case .unsure: "HA assistant: no answer"
        case .attention: "HA assistant: problem"
        }
    }

    private static var roof: NSBezierPath {
        let path = polyline([(2.1, 8.4), (9, 2.1), (15.9, 8.4)])
        path.lineWidth = 2
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    private static var key: NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: 4, y: 7.9, width: 10, height: 8.6), xRadius: 2.2, yRadius: 2.2)
    }

    private func cutOutSymbol() {
        switch self {
        case .idle:
            Self.polyline([(9.7, 9.1), (7.2, 12.6), (8.8, 12.6), (8.4, 15.3), (10.9, 11.8), (9.3, 11.8)]).fill()
        case .done:
            Self.strokeLine([(6.8, 12.3), (8.3, 13.8), (11.2, 10.6)])
        case .unsure:
            for x in [6.6, 9, 11.4] { Self.fillDot(x: x, y: 12.2) }
        case .attention:
            Self.strokeLine([(9, 9.9), (9, 12.3)])
            Self.fillDot(x: 9, y: 14.6)
        }
    }

    private static func strokeLine(_ points: [(x: CGFloat, y: CGFloat)]) {
        let line = polyline(points)
        line.lineWidth = 1.5
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        line.stroke()
    }

    private static func fillDot(x: CGFloat, y: CGFloat) {
        let radius: CGFloat = 0.8
        NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)).fill()
    }

    private static func polyline(_ points: [(x: CGFloat, y: CGFloat)]) -> NSBezierPath {
        let path = NSBezierPath()
        for (index, point) in points.enumerated() {
            let point = NSPoint(x: point.x, y: point.y)
            if index == 0 { path.move(to: point) } else { path.line(to: point) }
        }
        return path
    }
}
