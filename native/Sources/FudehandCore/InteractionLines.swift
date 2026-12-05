import Foundation

/// One interaction line: how the editing canvas draws, while the inspector shows its Prototype tab, an interaction that goes to a
/// top-level frame (*Navigate to* or *Open Overlay*), from its layer to that frame. Canvas coordinates.
public struct InteractionLine: Equatable, Sendable {
    public var source: String
    /// The interaction's position in its layer's list.
    public var index: Int
    public var destination: String
    public var isOverlay: Bool
    public var start: Point
    public var end: Point
    /// Which way the line leaves its layer (1 rightward, -1 leftward) and which way it is heading as it reaches the frame's edge.
    public var startDirection: Double
    public var endDirection: Double
}

/// What dragging on the canvas does to a layer's interactions: a new one from its interaction handle, or an existing line's end.
public enum InteractionLink: Equatable, Sendable {
    case new(source: String)
    case retarget(source: String, index: Int)

    public var source: String {
        switch self {
        case .new(let source), .retarget(let source, _): return source
        }
    }
}

/// The rules of interaction lines, independent of drawing: which interactions get a line, where it starts and ends, which frame
/// a dragged end lands on, and the edit that dropping it makes.
public enum InteractionLines {
    /// An interaction whose destination frame was deleted: marked beside its layer instead of drawing a line.
    public struct Missing: Equatable, Sendable {
        public var source: String
        public var index: Int
        public var point: Point
        /// How many missing marks of the same layer come before this one; the overlay draws them side by side.
        public var order: Int
    }

    public struct Layout: Equatable, Sendable {
        public var lines: [InteractionLine] = []
        public var missing: [Missing] = []
    }

    /// How far inside the destination's top and bottom edges a line may end, in canvas units.
    static let endInset = 24.0

    /// The lines of every shown layer (with every ancestor shown) in depth-first order. A destination frame that is hidden gets no
    /// line, as there is nothing on the canvas to point at; one that was deleted or is no longer a top-level frame is marked as missing.
    public static func layout(in index: DesignIndex) -> Layout {
        let document = index.document
        var frames: [String: DesignNode] = [:]
        for node in document.nodes where node.type == .frame { frames[node.id] = node }
        var layout = Layout()
        for id in index.interactive {
            guard let node = index.node(id), let rect = index.worldRect(id) else { continue }
            for (position, interaction) in node.interactions.enumerated() {
                let destination: String, isOverlay: Bool
                switch interaction.action {
                case .navigate(let id, _): (destination, isOverlay) = (id, false)
                case .openOverlay(let id, _, _): (destination, isOverlay) = (id, true)
                default: continue
                }
                guard let frame = frames[destination] else {
                    let order = layout.missing.filter { $0.source == node.id }.count
                    layout.missing.append(Missing(source: node.id, index: position, point: Point(x: rect.maxX, y: rect.midY), order: order))
                    continue
                }
                guard frame.visible else { continue }
                let anchors = anchors(from: rect, to: frame.frame)
                layout.lines.append(InteractionLine(source: node.id, index: position, destination: destination, isOverlay: isOverlay,
                                                    start: anchors.start, end: anchors.end,
                                                    startDirection: anchors.startDirection, endDirection: anchors.endDirection))
            }
        }
        return layout
    }

    /// Where a line from a layer's rectangle to a frame's starts and ends: from the side of the layer facing the frame to the
    /// frame's facing edge, at the layer's height held inside the frame. A frame that spans the layer's middle (the frame holding
    /// it, say) is reached from the right: the line leaves rightward and turns back into the frame's right edge.
    static func anchors(from source: Rect, to frame: Rect) -> (start: Point, end: Point, startDirection: Double, endDirection: Double) {
        let inset = min(endInset, frame.height / 2)
        let y = min(max(source.midY, frame.minY + inset), frame.maxY - inset)
        let right = Point(x: source.maxX, y: source.midY), left = Point(x: source.minX, y: source.midY)
        if frame.minX >= source.midX { return (right, Point(x: frame.minX, y: y), 1, 1) }
        if frame.maxX <= source.midX { return (left, Point(x: frame.maxX, y: y), -1, -1) }
        return (right, Point(x: frame.maxX, y: y), 1, -1)
    }

    /// The topmost shown top-level frame under a point in canvas coordinates: where a dragged line end lands.
    public static func destination(at point: Point, in document: DesignDocument) -> String? {
        document.nodes.last { $0.type == .frame && $0.visible && $0.frame.contains(point) }?.id
    }

    /// Drops a link on a destination frame (nil: on no frame). A new link adds *On click → Navigate to* that frame with the
    /// default transition; dropped on no frame, or on the frame holding its layer (where a short drag from the handle lands), it
    /// does nothing. A retargeted one keeps its action and settings and changes only
    /// the frame, except that an overlay cannot open over the frame holding its layer; dropped on no frame it removes the
    /// interaction. Returns whether the layer changed.
    public static func link(_ link: InteractionLink, to destination: String?, in node: inout DesignNode, holdingFrame: String?) -> Bool {
        switch link {
        case .new:
            guard let destination, destination != holdingFrame else { return false }
            node.interactions.append(DesignInteraction(.navigate(destination: destination, transition: PrototypeTransition())))
            return true
        case .retarget(_, let index):
            guard node.interactions.indices.contains(index) else { return false }
            guard let destination else {
                node.interactions.remove(at: index)
                return true
            }
            switch node.interactions[index].action {
            case .navigate(let current, let transition):
                guard current != destination else { return false }
                node.interactions[index].action = .navigate(destination: destination, transition: transition)
            case .openOverlay(let current, let overlay, let transition):
                guard current != destination, destination != holdingFrame else { return false }
                node.interactions[index].action = .openOverlay(destination: destination, overlay: overlay, transition: transition)
            default:
                return false
            }
            return true
        }
    }
}
