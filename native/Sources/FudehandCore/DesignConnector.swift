import Foundation

public enum ConnectorRouting: String, Sendable, CaseIterable { case straight, orthogonal, curved }
public enum ConnectorMarker: String, Sendable, CaseIterable { case none, arrow, hollowArrow = "hollow-arrow", circle, square, diamond
    /// Crow's Foot cardinalities.
    case one = "er-one", many = "er-many", onlyOne = "er-only-one", zeroOrOne = "er-zero-or-one", oneOrMany = "er-one-or-many",
         zeroOrMany = "er-zero-or-many"
    /// The six cardinalities, in menu order.
    public static let cardinalities: [ConnectorMarker] = [.one, .many, .onlyOne, .zeroOrOne, .oneOrMany, .zeroOrMany]
}
/// How a connector crosses one drawn below it.
public enum ConnectorJump: String, Sendable, CaseIterable { case none, arc, gap }
/// Where a label sits: on the line, or to one side of it as seen along the line from start to end.
public enum ConnectorLabelPlacement: String, Sendable, CaseIterable { case center, left, right }

public enum ConnectorSide: String, Sendable, CaseIterable {
    case top, right, bottom, left

    /// The direction a line leaves this side in.
    var direction: Point {
        switch self {
        case .top: return Point(x: 0, y: -1)
        case .right: return Point(x: 1, y: 0)
        case .bottom: return Point(x: 0, y: 1)
        case .left: return Point(x: -1, y: 0)
        }
    }
    var isHorizontal: Bool { self == .left || self == .right }

    /// The side a direction points to; horizontal on ties.
    static func facing(_ d: Point) -> ConnectorSide { abs(d.x) >= abs(d.y) ? (d.x >= 0 ? .right : .left) : (d.y >= 0 ? .bottom : .top) }
}

/// What a connector end is attached to.
public enum ConnectorAttachment: Equatable, Sendable {
    /// A layer; the side the line leaves from follows where the other end is.
    case smart(String)
    /// A place in a layer, as fractions of its width and height.
    case fixed(String, Point)
    /// A place along another connector, as a fraction of its length.
    case line(String, Double)
    /// A field row of an entity table, by the row's id, at its left or right side; nil takes the side facing the other end.
    case field(String, String, ConnectorSide?)

    public var node: String {
        switch self {
        case .smart(let id), .fixed(let id, _), .line(let id, _), .field(let id, _, _): return id
        }
    }

    public func pointed(at id: String) -> ConnectorAttachment {
        switch self {
        case .smart: return .smart(id)
        case .fixed(_, let anchor): return .fixed(id, anchor)
        case .line(_, let position): return .line(id, position)
        case .field(_, let field, let side): return .field(id, field, side)
        }
    }
}

public struct ConnectorEnd: Equatable, Sendable {
    /// Relative to the connector's own top-left corner; written by `ConnectorSync` while attached.
    public var point: Point
    /// Nil for a free end.
    public var attachment: ConnectorAttachment?
    /// Free ends only: the direction the line leaves in; nil follows the other end.
    public var side: ConnectorSide?
    public var marker: ConnectorMarker
    /// The marker's length along the line in points.
    public var markerSize: Double

    public init(point: Point = Point(x: 0, y: 0), attachment: ConnectorAttachment? = nil, side: ConnectorSide? = nil,
                marker: ConnectorMarker = .none, markerSize: Double = 10) {
        self.point = point; self.attachment = attachment; self.side = side; self.marker = marker; self.markerSize = markerSize
    }

    public static let markerSizes = 1.0...100.0
}

public struct ConnectorLabel: Equatable, Sendable {
    public var text: String
    /// Where along the line, as a fraction of its length.
    public var position: Double
    public var placement: ConnectorLabelPlacement
    public var fontSize: Double
    public var color: DesignColor

    public init(text: String, position: Double = 0.5, placement: ConnectorLabelPlacement = .center, fontSize: Double = 12, color: DesignColor = .black) {
        self.text = text; self.position = position; self.placement = placement; self.fontSize = fontSize; self.color = color
    }

    /// The label as the text it is measured and drawn as.
    public var designText: DesignText { DesignText(content: text, fontSize: fontSize, color: color, align: .center) }
}

/// What `ConnectorSync` works out for a connector, in the connector's own coordinates.
public struct ConnectorGeometry: Equatable, Sendable {
    /// Points of the line; for a curved connector, the first point followed by three points per cubic Bézier segment.
    public var route: [Point] = []
    /// One rectangle per label.
    public var labelFrames: [Rect] = []
    /// Where the line jumps over connectors below it, and how.
    public var jumps: [Point] = []
    public var jump = ConnectorJump.none
    public init() {}
}

/// A connector layer's content. The line's color and width are the layer's `stroke`.
public struct DesignConnector: Equatable, Sendable {
    public var start: ConnectorEnd
    public var end: ConnectorEnd
    public var routing: ConnectorRouting
    /// Orthogonal only.
    public var cornerRadius: Double
    /// Points the line passes through, in order, relative to the connector's own top-left corner.
    public var waypoints: [Point]
    /// Alternating dash and gap lengths; empty for a solid line.
    public var dash: [Double]
    public var isDouble: Bool
    public var labels: [ConnectorLabel]
    /// Nil follows the document's setting.
    public var jump: ConnectorJump?
    public var geometry = ConnectorGeometry()

    /// With `style`, everything it says, the markers included; without, the ends' own markers and a plain orthogonal line.
    public init(start: ConnectorEnd, end: ConnectorEnd, style: ConnectorStyle? = nil) {
        self.start = start; self.end = end
        routing = .orthogonal; cornerRadius = 0; dash = []; isDouble = false
        waypoints = []; labels = []; jump = nil
        if let style { apply(style) }
    }

    public mutating func apply(_ style: ConnectorStyle) {
        routing = style.routing; cornerRadius = style.cornerRadius; dash = style.dash; isDouble = style.isDouble
        start.marker = style.startMarker; start.markerSize = style.startMarkerSize
        end.marker = style.endMarker; end.markerSize = style.endMarkerSize
    }

    public static let maximumDashes = 16

    /// The connector without what `ConnectorSync` derives, to compare settings. Attachments are renamed by `ids`.
    func settings(renaming ids: [String: String] = [:]) -> DesignConnector {
        var copy = self
        copy.geometry = ConnectorGeometry()
        copy.renameAttachments(ids)
        for keyPath in [\DesignConnector.start, \DesignConnector.end] where copy[keyPath: keyPath].attachment != nil {
            copy[keyPath: keyPath].point = Point(x: 0, y: 0)
        }
        return copy
    }

    /// Whether this connector, with its points placed at `origin`, is set up as `other` is with its points at `otherOrigin` and
    /// its attachments renamed by `ids`. What `ConnectorSync` derives is left out, and points within 1e-6 are the same, since
    /// rerouting moves a corner and the points the other way.
    func sameLine(at origin: Point, as other: DesignConnector, at otherOrigin: Point, renaming ids: [String: String] = [:]) -> Bool {
        func placed(_ connector: DesignConnector, _ origin: Point, _ ids: [String: String]) -> DesignConnector {
            var copy = connector.settings(renaming: ids)
            for keyPath in [\DesignConnector.start, \DesignConnector.end] where copy[keyPath: keyPath].attachment == nil {
                copy[keyPath: keyPath].point = copy[keyPath: keyPath].point + origin
            }
            copy.waypoints = copy.waypoints.map { $0 + origin }
            return copy
        }
        var a = placed(self, origin, [:])
        let b = placed(other, otherOrigin, ids)
        let mine = [a.start.point, a.end.point] + a.waypoints, theirs = [b.start.point, b.end.point] + b.waypoints
        guard mine.count == theirs.count, zip(mine, theirs).allSatisfy({ abs($0.x - $1.x) <= 1e-6 && abs($0.y - $1.y) <= 1e-6 }) else { return false }
        a.start.point = b.start.point
        a.end.point = b.end.point
        a.waypoints = b.waypoints
        return a == b
    }

    mutating func renameAttachments(_ ids: [String: String]) {
        for keyPath in [\DesignConnector.start, \DesignConnector.end] {
            if let attachment = self[keyPath: keyPath].attachment, let id = ids[attachment.node] {
                self[keyPath: keyPath].attachment = attachment.pointed(at: id)
            }
        }
    }

    /// Frees an end where it is, leaving in the direction it left in.
    mutating func free(_ end: WritableKeyPath<DesignConnector, ConnectorEnd>) {
        guard self[keyPath: end].attachment != nil else { return }
        self[keyPath: end].attachment = nil
        let route = geometry.route
        guard route.count > 1 else { return }
        let d = end == \DesignConnector.start ? route[1] - route[0] : route[route.count - 2] - route[route.count - 1]
        self[keyPath: end].side = d == Point(x: 0, y: 0) ? nil : .facing(d)
    }

    /// Keeps the path as it is now: an orthogonal line's bends become waypoints, or its middle when it has none.
    mutating func bakeBends() {
        let route = geometry.route
        guard routing == .orthogonal, waypoints.isEmpty, route.count > 1 else { return }
        waypoints = route.count > 2 ? Array(route.dropFirst().dropLast()) : [Point(x: (route[0].x + route[1].x) / 2, y: (route[0].y + route[1].y) / 2)]
    }

    public func end(_ which: ConnectorEndpoint) -> ConnectorEnd { which == .start ? start : end }
}

public enum ConnectorEndpoint: String, Sendable, CaseIterable {
    case start, end
    public var other: ConnectorEndpoint { self == .start ? .end : .start }
    public var keyPath: WritableKeyPath<DesignConnector, ConnectorEnd> { self == .start ? \.start : \.end }
}

/// What a new connector starts with; saved in the document.
public struct ConnectorStyle: Equatable, Sendable {
    public var stroke = DesignStroke(color: .black, width: 1.5)
    public var routing = ConnectorRouting.orthogonal
    public var cornerRadius = 0.0
    public var dash: [Double] = []
    public var isDouble = false
    public var startMarker = ConnectorMarker.none
    public var startMarkerSize = 10.0
    public var endMarker = ConnectorMarker.arrow
    public var endMarkerSize = 10.0
    public init() {}

    /// What a connector between two entity tables starts with: this style when it has cardinalities, otherwise one to many, in
    /// Crow's Foot notation.
    public var entityRelation: ConnectorStyle {
        if ConnectorMarker.cardinalities.contains(startMarker) || ConnectorMarker.cardinalities.contains(endMarker) { return self }
        var style = self
        style.routing = .orthogonal
        style.startMarker = .one; style.startMarkerSize = 14
        style.endMarker = .many; style.endMarkerSize = 14
        return style
    }

    /// The style of an existing connector layer; nil when it is not one.
    public init?(of node: DesignNode) {
        guard let connector = node.connector else { return nil }
        if let stroke = node.stroke { self.stroke = stroke }
        routing = connector.routing; cornerRadius = connector.cornerRadius; dash = connector.dash; isDouble = connector.isDouble
        startMarker = connector.start.marker; startMarkerSize = connector.start.markerSize
        endMarker = connector.end.marker; endMarkerSize = connector.end.markerSize
    }
}
