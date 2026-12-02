import AppKit
import FudehandCore

/// Draws a connector: its line (left out under labels on it), its markers, and its labels.
final class ConnectorLayer: CALayer {
    private let line = CAShapeLayer()
    private let filled = CAShapeLayer()
    private let hollow = CAShapeLayer()
    private var labels: [TextLayer] = []
    /// What the layer holds, below no child layers: a connector has none.
    var parts: [CALayer] { [line, filled, hollow] + labels }

    override init() {
        super.init()
        for shape in [line, filled, hollow] {
            shape.actions = DesignRenderer.noActions
            shape.fillColor = nil
            addSublayer(shape)
        }
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @MainActor func update(_ node: DesignNode, previous: DesignNode?, scale: CGFloat) {
        guard let connector = node.connector else { return }
        // Moving the connector alone leaves its drawing as it is.
        guard connector != previous?.connector || node.stroke != previous?.stroke else { return }
        let width = node.stroke?.width ?? 0
        let color = width > 0 ? DesignRenderer.cgColor(node.stroke?.color) : nil
        let drawing = ConnectorPath.drawing(connector, strokeWidth: width)
        line.path = Self.cgPath(drawing.lines)
        line.strokeColor = color
        line.lineWidth = width
        line.lineDashPattern = connector.dash.isEmpty ? nil : connector.dash.map { NSNumber(value: $0) }
        let covered = zip(connector.labels, connector.geometry.labelFrames).filter { $0.0.placement == .center }.map(\.1)
        line.mask = covered.isEmpty ? nil : mask(leavingOut: covered, of: node)
        for (shape, isFilled) in [(filled, true), (hollow, false)] {
            let path = CGMutablePath()
            for marker in drawing.markers where marker.filled == isFilled { path.addPath(Self.cgPath(marker.elements)) }
            shape.path = path
            shape.strokeColor = color
            shape.fillColor = isFilled ? color : nil
            shape.lineWidth = width
            shape.lineJoin = .miter
        }
        while labels.count > connector.labels.count { labels.removeLast().removeFromSuperlayer() }
        for (number, label) in connector.labels.enumerated() where number < connector.geometry.labelFrames.count {
            if number == labels.count {
                let layer = TextLayer()
                layer.actions = DesignRenderer.noActions
                addSublayer(layer)
                labels.append(layer)
            }
            let frame = connector.geometry.labelFrames[number]
            let layer = labels[number]
            layer.frame = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
            layer.attributed = TextMetrics.attributed(label.designText)
        }
        rasterize(scale)
    }

    /// Labels are rasterized for the zoom like text layers.
    @MainActor func rasterize(_ scale: CGFloat) {
        for label in labels {
            label.contentsScale = DesignRenderer.rasterScale(scale, for: label.bounds.size)
            label.setNeedsDisplay()
        }
    }

    private func mask(leavingOut frames: [Rect], of node: DesignNode) -> CAShapeLayer {
        let mask = CAShapeLayer()
        mask.actions = DesignRenderer.noActions
        let path = CGMutablePath()
        if let area = node.paintBounds { path.addRect(CGRect(x: area.x, y: area.y, width: area.width, height: area.height)) }
        for frame in frames { path.addRect(CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)) }
        mask.path = path
        mask.fillRule = .evenOdd
        return mask
    }

    static func cgPath(_ elements: [PathElement], transform: (Point) -> CGPoint = { CGPoint(x: $0.x, y: $0.y) }) -> CGPath {
        let path = CGMutablePath()
        for element in elements {
            switch element {
            case .move(let p): path.move(to: transform(p))
            case .line(let p): path.addLine(to: transform(p))
            case .cubic(let a, let b, let c): path.addCurve(to: transform(c), control1: transform(a), control2: transform(b))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
