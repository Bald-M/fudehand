import Foundation

/// Measures text: returns the natural single-line width when `maxWidth` is nil, otherwise wraps at that width. The App implements it with CoreText; tests use a fixed rule.
public typealias TextMeasure = (DesignText, _ maxWidth: Double?) -> Size

/// Auto layout, text auto-sizing, and group shrinking. Results are written straight back to the nodes' x/y/width/height, and rendering only reads those values.
public enum DesignLayout {
    /// Lays out every top-level node with its subtree.
    ///
    /// `unchangedFrom` holds the laid-out top-level nodes an edit started from; the top-level nodes the edit left equal to
    /// one of them are skipped. A top-level node is laid out from its own subtree alone, and laying out a laid-out subtree
    /// again changes nothing, so an edit lays out only the top-level nodes it touched. Skipped subtrees also keep sharing
    /// storage with the document the edit started from, so comparing the two afterwards stays cheap (#228).
    public static func apply(to nodes: inout [DesignNode], measure: TextMeasure, unchangedFrom previous: [DesignNode] = []) {
        let laidOut = Dictionary(previous.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = nodes.indices.filter { laidOut[nodes[$0].id] != nodes[$0] }
        // Widths are settled only in the top-down phase and affect the height of wrapped text and hug parents, so run two passes.
        for _ in 0..<2 {
            for index in changed {
                measureUp(&nodes[index], parentLayout: nil, measure: measure)
                layoutDown(&nodes[index])
            }
        }
        // Moves, hug sizes, and group shrinking derive geometry that file reading would reject (#56); every edit ends here.
        for index in changed { clamp(&nodes[index]) }
    }

    /// Keeps position and size within the range `DesignJSON` accepts when reading.
    static func clamp(_ node: inout DesignNode) {
        let limit = DesignJSON.maximumMagnitude
        node.x = min(max(node.x, -limit), limit)
        node.y = min(max(node.y, -limit), limit)
        node.width = min(max(node.width, 0), limit)
        node.height = min(max(node.height, 0), limit)
        for index in node.children.indices { clamp(&node.children[index]) }
    }

    /// Whether a text node's width and height follow its content.
    private static func hugs(_ text: DesignText, _ node: DesignNode, parentLayout: AutoLayout?) -> (width: Bool, height: Bool) {
        // When the width is decided by the auto layout parent (fill, or cross-axis stretch in a vertical layout), do not shrink the width to the content.
        let fillsWidth = parentLayout.map { $0.direction == .vertical && $0.crossAlign == .stretch || node.sizing.horizontal == .fill } ?? false
        return (!fillsWidth && (text.autoResize == .widthAndHeight || node.sizing.horizontal == .hug),
                text.autoResize != .none || node.sizing.vertical == .hug)
    }

    /// A measurement the first layout pass asks for: a text's natural width when it hugs it (`width` nil), then its
    /// height at that width, or at `width`, when it hugs its height.
    public struct TextRequest: Hashable, Sendable {
        public let text: DesignText
        public let width: Double?
        public let height: Bool
    }

    /// The text measurements laying out `nodes` starts with, each once, so they can be made ahead of the layout (#248). Widths
    /// the layout settles later (fill, stretch, a hug parent) are measured during the layout.
    public static func textRequests(_ nodes: [DesignNode]) -> [TextRequest] {
        var requests = Set<TextRequest>()
        func visit(_ node: DesignNode, parentLayout: AutoLayout?) {
            for child in node.children { visit(child, parentLayout: node.layout) }
            guard node.type == .text, let text = node.text else { return }
            let (hugWidth, hugHeight) = hugs(text, node, parentLayout: parentLayout)
            guard hugWidth || hugHeight else { return }
            requests.insert(TextRequest(text: text, width: hugWidth ? nil : node.width, height: hugHeight))
        }
        for node in nodes { visit(node, parentLayout: nil) }
        return Array(requests)
    }

    /// Bottom-up: text sizes, group unions, hug frame sizes.
    static func measureUp(_ node: inout DesignNode, parentLayout: AutoLayout?, measure: TextMeasure) {
        for index in node.children.indices {
            measureUp(&node.children[index], parentLayout: node.layout, measure: measure)
        }
        switch node.type {
        case .text:
            guard let text = node.text else { return }
            let (hugWidth, hugHeight) = hugs(text, node, parentLayout: parentLayout)
            if hugWidth { node.width = measure(text, nil).width }
            if hugHeight { node.height = measure(text, node.width).height }
        case .group:
            guard let union = Rect.union(node.children.map(\.frame)) else { return }
            for index in node.children.indices {
                node.children[index].x -= union.x
                node.children[index].y -= union.y
            }
            node.x += union.x
            node.y += union.y
            node.width = union.width
            node.height = union.height
        case .entityTable:
            if let table = node.table { node.height = table.height }
        case .frame:
            guard let layout = node.layout else { return }
            let visible = node.children.filter { $0.visible && $0.type != .connector }
            let horizontal = layout.direction == .horizontal
            let primary = visible.map { horizontal ? $0.width : $0.height }
            let cross = visible.map { horizontal ? $0.height : $0.width }
            let gaps = layout.spacing * Double(max(visible.count - 1, 0))
            let padding = layout.padding
            if node.sizing.horizontal == .hug {
                node.width = padding.left + padding.right + (horizontal ? primary.reduce(0, +) + gaps : cross.max() ?? 0)
            }
            if node.sizing.vertical == .hug {
                node.height = padding.top + padding.bottom + (horizontal ? cross.max() ?? 0 : primary.reduce(0, +) + gaps)
            }
        default:
            break
        }
    }

    /// Top-down: an auto layout frame distributes fill sizes, stretches the cross axis, places its children, then recurses.
    static func layoutDown(_ node: inout DesignNode) {
        if let layout = node.layout {
            let horizontal = layout.direction == .horizontal
            let padding = layout.padding
            let innerPrimary = horizontal ? node.width - padding.left - padding.right : node.height - padding.top - padding.bottom
            let innerCross = horizontal ? node.height - padding.top - padding.bottom : node.width - padding.left - padding.right
            // Connectors stay where their ends are.
            let indices = node.children.indices.filter { node.children[$0].visible && node.children[$0].type != .connector }
            // A group's size always equals the union of its child layers, so it ignores fill and stretch (#60). So does the height
            // of an entity table, which follows its rows.
            func sized(_ child: DesignNode, vertically: Bool) -> Bool { child.type != .group && !(vertically && child.type == .entityTable) }
            func fillsPrimary(_ child: DesignNode) -> Bool {
                sized(child, vertically: !horizontal) && (horizontal ? child.sizing.horizontal : child.sizing.vertical) == .fill
            }
            func fillsCross(_ child: DesignNode) -> Bool {
                sized(child, vertically: horizontal) && (layout.crossAlign == .stretch || (horizontal ? child.sizing.vertical : child.sizing.horizontal) == .fill)
            }
            let gaps = layout.spacing * Double(max(indices.count - 1, 0))
            let fixedTotal = indices.filter { !fillsPrimary(node.children[$0]) }
                .reduce(0.0) { $0 + (horizontal ? node.children[$1].width : node.children[$1].height) }
            let fillCount = indices.filter { fillsPrimary(node.children[$0]) }.count
            let fillSize = fillCount == 0 ? 0 : max(0, (innerPrimary - fixedTotal - gaps) / Double(fillCount))
            for index in indices {
                let child = node.children[index]
                if fillsPrimary(child) {
                    if horizontal { node.children[index].width = fillSize } else { node.children[index].height = fillSize }
                }
                if fillsCross(child) {
                    if horizontal { node.children[index].height = max(0, innerCross) } else { node.children[index].width = max(0, innerCross) }
                }
            }
            let sizes = indices.map { horizontal ? node.children[$0].width : node.children[$0].height }
            let total = sizes.reduce(0, +) + gaps
            var cursor: Double
            var spacing = layout.spacing
            switch layout.align {
            case .start: cursor = 0
            case .center: cursor = (innerPrimary - total) / 2
            case .end: cursor = innerPrimary - total
            case .spaceBetween:
                cursor = 0
                if indices.count > 1 { spacing = (innerPrimary - sizes.reduce(0, +)) / Double(indices.count - 1) }
            }
            for (offset, index) in indices.enumerated() {
                let crossSize = horizontal ? node.children[index].height : node.children[index].width
                let crossOffset: Double
                switch layout.crossAlign {
                case .start, .stretch: crossOffset = 0
                case .center: crossOffset = (innerCross - crossSize) / 2
                case .end: crossOffset = innerCross - crossSize
                }
                if horizontal {
                    node.children[index].x = padding.left + cursor
                    node.children[index].y = padding.top + crossOffset
                } else {
                    node.children[index].x = padding.left + crossOffset
                    node.children[index].y = padding.top + cursor
                }
                cursor += sizes[offset] + spacing
            }
        }
        for index in node.children.indices { layoutDown(&node.children[index]) }
    }
}
