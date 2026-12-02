import AppKit
import FudehandCore

/// The layer of an entity table node: the title bar, the stripes, the dividers (in the stroke's color and width), and the cell text.
/// The fill and the outline are the layer's own background and border, as for a rectangle.
final class EntityTableLayer: CALayer {
    private struct Content: Equatable { var table: EntityTable; var title: String; var stroke: DesignStroke? }
    private var content: Content?

    override init() {
        super.init()
        needsDisplayOnBoundsChange = true
    }

    override init(layer: Any) {
        content = (layer as? EntityTableLayer)?.content
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ node: DesignNode) {
        let next = node.table.map { Content(table: $0, title: node.name, stroke: node.stroke) }
        guard next != content else { return }
        content = next
        setNeedsDisplay()
    }

    static let textInset = 8.0

    static func font(_ table: EntityTable, title: Bool) -> NSFont {
        .systemFont(ofSize: table.fontSize, weight: title ? .semibold : .regular)
    }

    override func draw(in context: CGContext) {
        guard let content else { return }
        let table = content.table, width = Double(bounds.width)
        context.saveGState()
        // Drawn with y pointing down; a context pointing up is flipped first.
        if context.ctm.d > 0 {
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
        }
        func fill(_ color: DesignColor?, _ rect: CGRect) {
            guard let color else { return }
            context.setFillColor(CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: color.a))
            context.fill(rect)
        }
        fill(table.headerFill, CGRect(x: 0, y: 0, width: width, height: table.rowHeight))
        let rows = table.visibleFields, columns = table.columns(width: width)
        for index in rows.indices where index % 2 == 1 {
            fill(table.stripeFill, CGRect(x: 0, y: table.rowHeight * Double(index + 1), width: width, height: table.rowHeight))
        }
        if let stroke = content.stroke, stroke.width > 0 {
            for index in rows.indices {
                fill(stroke.color, CGRect(x: 0, y: table.rowHeight * Double(index + 1) - stroke.width / 2, width: width, height: stroke.width))
            }
            if !rows.isEmpty {
                for column in columns.dropFirst() {
                    fill(stroke.color, CGRect(x: column.x - stroke.width / 2, y: table.rowHeight, width: stroke.width, height: table.height - table.rowHeight))
                }
            }
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw(content.title, EntityTable.Cell.title, table, width, alignment: .center)
        for field in rows {
            for column in columns {
                draw(table.text(field.id, column.column) ?? "", .field(field.id, column.column), table, width,
                     alignment: column.column == .key ? .center : .left)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    private func draw(_ text: String, _ cell: EntityTable.Cell, _ table: EntityTable, _ width: Double, alignment: NSTextAlignment) {
        guard !text.isEmpty, let rect = table.rect(cell, width: width) else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let font = Self.font(table, title: cell == .title)
        let color = NSColor(srgbRed: table.color.r, green: table.color.g, blue: table.color.b, alpha: table.color.a)
        let string = NSAttributedString(string: text.split(separator: "\n").first.map(String.init) ?? "",
                                        attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
        let inset = alignment == .center ? 2 : Self.textInset
        let line = Double(string.size().height)
        string.draw(with: CGRect(x: rect.x + inset, y: rect.y + (rect.height - line) / 2, width: max(0, rect.width - inset * 2), height: line),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
