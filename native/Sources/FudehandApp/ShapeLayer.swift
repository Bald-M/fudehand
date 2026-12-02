import AppKit
import FudehandCore

/// The layer of a shape node: itself the fill, with the stroke's lines and the text in layers of their own above the fill. The
/// renderer keeps those two among the sublayers, under the node's child layers.
final class ShapeLayer: CAShapeLayer {
    let lines = CAShapeLayer()
    let label = TextLayer()

    override init() {
        super.init()
        lines.fillColor = nil
        lines.lineJoin = .round
        for layer in [lines, label] as [CALayer] { layer.actions = DesignRenderer.noActions }
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Draws the shape again when something it is drawn from changed since `previous`: moving the layer changes none of it.
    @MainActor func update(_ node: DesignNode, previous: DesignNode?, scale: CGFloat) {
        guard let shape = node.shape else { return }
        if let previous, previous.shape == shape, previous.width == node.width, previous.height == node.height, previous.fill == node.fill,
           previous.stroke == node.stroke, previous.text == node.text { return }
        let stroke = node.stroke.flatMap { $0.width > 0 ? $0 : nil }
        // The stroke is drawn on the inside, as on other layers; the lines are as wide as it, so they are drawn half of it in.
        let outline = shape.outline(width: node.width, height: node.height, inset: (stroke?.width ?? 0) / 2)
        path = outline.fill
        fillColor = DesignRenderer.cgColor(node.fill)
        lines.path = outline.stroke
        lines.strokeColor = DesignRenderer.cgColor(stroke?.color)
        lines.lineWidth = stroke?.width ?? 0
        lines.lineDashPattern = stroke.flatMap { $0.dash.isEmpty ? nil : $0.dash.map { NSNumber(value: $0) } }

        guard let text = node.text, !text.content.isEmpty else { label.isHidden = true; return }
        label.isHidden = false
        let area = outline.textArea
        let width = max(1, outline.textSideways ? area.height : area.width)
        let height = TextMetrics.measure(text, width).height
        label.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let turn = CGAffineTransform(rotationAngle: shape.rotation * .pi / 180)
        let offset = CGPoint(x: area.midX - node.width / 2, y: area.midY - node.height / 2).applying(turn)
        label.position = CGPoint(x: node.width / 2 + offset.x, y: node.height / 2 + offset.y)
        label.transform = CATransform3DMakeRotation(outline.textAngle * .pi / 180, 0, 0, 1)
        label.contentsScale = DesignRenderer.rasterScale(scale, for: label.bounds.size)
        label.attributed = TextMetrics.attributed(text)
    }
}
