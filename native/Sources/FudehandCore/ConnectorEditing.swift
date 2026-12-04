import Foundation

/// A connector drag on the canvas.
public enum ConnectorDrag: Equatable, Sendable {
    /// The connector tool, pressed at a point in canvas coordinates.
    case draw(at: Point)
    /// From a layer's connection point.
    case connect(String, anchor: Point)
    case end(String, ConnectorEndpoint)
    case waypoint(String, Int)
    /// A segment's middle or quarter point.
    case segment(String, Int, Double)
    case label(String, Int)

    public var isNew: Bool {
        switch self {
        case .draw, .connect: return true
        default: return false
        }
    }

    /// The connector changed; nil when it is a new one.
    public var connector: String? {
        switch self {
        case .draw, .connect: return nil
        case .end(let id, _), .waypoint(let id, _), .segment(let id, _, _), .label(let id, _): return id
        }
    }

    public var stepName: String {
        switch self {
        case .draw, .connect: return "Create Connector"
        case .end: return "Reconnect"
        case .waypoint, .segment: return "Bend Connector"
        case .label: return "Move Connector Label"
        }
    }
}

/// A place on a selected connector that can be dragged.
public struct ConnectorHandle: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case end(ConnectorEndpoint)
        case waypoint(Int)
        /// A place along a segment: 0.5 its middle, 0.25 and 0.75 its quarter points.
        case segment(Int, Double)
    }
    public var kind: Kind
    /// In canvas coordinates.
    public var point: Point
}

/// What people do to connectors on the canvas, as functions of the document a gesture started from.
public enum ConnectorEditing {
    /// How close, in screen points, an end must be to a side to be fixed there.
    public static let snapDistance = 10.0
    /// Handles closer together than this, in screen points, would overlap.
    public static let handleSpacing = 16.0
    /// How close, in screen points, a layer's center must be to a line to be inserted into it.
    public static let insertDistance = 8.0
    /// How far outside a layer's sides its connection points are, in screen points.
    public static let connectionPointOffset = 12.0
    /// Layers smaller than this on screen, in points, show no connection points.
    public static let minimumConnectionSize = 24.0
    /// Field rows lower than this on screen, in points, show no connection points.
    public static let minimumRowSize = 14.0

    /// Where a layer's connection points are in canvas coordinates, with their anchors; none on connectors and small layers.
    public static func connectionPoints(of id: String, in index: DesignIndex, scale: Double) -> [(anchor: Point, point: Point)] {
        guard let node = index.node(id), node.type != .connector, let rect = index.worldRect(id),
              min(rect.width, rect.height) * scale >= minimumConnectionSize else { return [] }
        let sides: [(ConnectorSide, Rect)]
        if let table = node.table, !table.visibleFields.isEmpty {
            // An entity table has one on each side of every field row, for a connector that joins that field.
            sides = [(.top, rect), (.bottom, rect)] + (table.rowHeight * scale < minimumRowSize ? [] : table.visibleFields.flatMap { field in
                let row = table.rowRect(field.id, width: rect.width)!.offsetBy(Point(x: rect.x, y: rect.y))
                return [(ConnectorSide.left, row), (.right, row)]
            })
        } else {
            sides = ConnectorSide.allCases.map { ($0, rect) }
        }
        return sides.map { side, part in
            let middle = ConnectorRouter.middle(of: side, of: part), reach = connectionPointOffset / scale
            let edge = part == rect ? node.outlinePoint(side) : middle - Point(x: rect.x, y: rect.y)
            // A rotated shape can reach past its rectangle: its anchor then lies outside 0–1, and the point sits beyond the outline.
            let anchor = Point(x: fraction(edge.x / node.width), y: fraction(edge.y / node.height))
            let past = max(0, (edge.x + rect.x - middle.x) * side.direction.x + (edge.y + rect.y - middle.y) * side.direction.y)
            return (anchor, Point(x: middle.x + side.direction.x * (reach + past), y: middle.y + side.direction.y * (reach + past)))
        }
    }

    /// `value` without the rounding noise of turning an outline, so a side's anchor is exactly 0 or 1.
    public static func fraction(_ value: Double) -> Double { (value * 1e9).rounded() / 1e9 }

    /// A connector's handles: its ends, its waypoints, and the places bends are pulled from, leaving out those that would overlap.
    public static func handles(of id: String, in index: DesignIndex, scale: Double) -> [ConnectorHandle] {
        guard let connector = index.node(id)?.connector, let rect = index.worldRect(id), connector.geometry.route.count > 1 else { return [] }
        let origin = Point(x: rect.x, y: rect.y)
        let route = connector.geometry.route
        var wanted: [ConnectorHandle] = []
        for (number, point) in connector.waypoints.enumerated() { wanted.append(ConnectorHandle(kind: .waypoint(number), point: point + origin)) }
        func place(_ segment: Int, _ t: Double) -> Point {
            if connector.routing == .curved, route.count > 3 * segment + 3 {
                return ConnectorPath.cubic(route[3 * segment], route[3 * segment + 1], route[3 * segment + 2], route[3 * segment + 3], t)
            }
            let points = connector.routing == .orthogonal ? route : [route[0]] + connector.waypoints + [route[route.count - 1]]
            let a = points[segment], b = points[segment + 1]
            return Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        let segments = connector.routing == .orthogonal ? route.count - 1 : connector.waypoints.count + 1
        for t in connector.routing == .orthogonal ? [0.5] : [0.5, 0.25, 0.75] {
            for segment in 0..<segments { wanted.append(ConnectorHandle(kind: .segment(segment, t), point: place(segment, t) + origin)) }
        }
        var shown = [ConnectorHandle(kind: .end(.start), point: route[0] + origin),
                     ConnectorHandle(kind: .end(.end), point: route[route.count - 1] + origin)]
        for handle in wanted where !shown.contains(where: { hypot($0.point.x - handle.point.x, $0.point.y - handle.point.y) * scale < handleSpacing }) {
            shown.append(handle)
        }
        return shown
    }

    /// What an end dropped at `point` attaches to. `ignoring` is the connector being changed, and a layer that holds `other` (where
    /// its other end is) takes no end in its middle: a line drawn between two layers of a frame does not attach to the frame.
    public static func drop(at point: Point, in index: DesignIndex, scale: Double, ignoring: String?, other: Point?) -> ConnectorAttachment? {
        let tolerance = snapDistance / scale
        let path = DesignHitTest.path(at: point, in: index.document, tolerance: 4 / scale, ignoring: ignoring)
        // A field row takes the end wherever its table is, also in a group or a nested frame.
        if let id = path.last, let node = index.node(id), let rect = index.worldRect(id),
           let field = field(at: point, of: node, in: rect, tolerance: tolerance) { return field }
        guard let hit = DesignHitTest.selectable(path: path, selection: [], index: index, deep: false) else { return nil }
        let id = target(hit, in: path, index: index)
        guard let node = index.node(id), let rect = index.worldRect(id) else { return nil }
        if let connector = node.connector {
            if let ignoring, reaches(id, ignoring, index) { return nil }
            let local = Point(x: point.x - rect.x, y: point.y - rect.y)
            return .line(id, ConnectorPath.nearest(local, on: ConnectorPath.flattened(connector.geometry.route, connector.routing)).position)
        }
        if min(rect.width, rect.height) > 3 * tolerance {
            for side in ConnectorSide.allCases {
                let middle = ConnectorRouter.middle(of: side, of: rect)
                if hypot(middle.x - point.x, middle.y - point.y) <= tolerance {
                    return .fixed(id, Point(x: side.direction.x / 2 + 0.5, y: side.direction.y / 2 + 0.5))
                }
            }
            let gaps: [(ConnectorSide, Double)] = [(.left, point.x - rect.minX), (.right, rect.maxX - point.x), (.top, point.y - rect.minY), (.bottom, rect.maxY - point.y)]
            let nearest = gaps.min { $0.1 < $1.1 }!
            if nearest.1 <= tolerance * 0.6 {
                var anchor = Point(x: min(max((point.x - rect.x) / rect.width, 0), 1), y: min(max((point.y - rect.y) / rect.height, 0), 1))
                switch nearest.0 {
                case .left: anchor.x = 0
                case .right: anchor.x = 1
                case .top: anchor.y = 0
                case .bottom: anchor.y = 1
                }
                return .fixed(id, anchor)
            }
        }
        if let other, node.type.hasChildren, rect.contains(other) { return nil }
        return .smart(id)
    }

    /// The layer of hit path `path` that takes a connector end when a click there selects `hit`: a container shape, such as a
    /// swimlane, passes it on to the layer in it under the point, so a line between the steps of lanes in a frame joins the steps.
    public static func target(_ hit: String, in path: [String], index: DesignIndex) -> String {
        guard var depth = path.firstIndex(of: hit) else { return hit }
        while depth + 1 < path.count, index.node(path[depth])?.shape?.kind.isContainer == true { depth += 1 }
        return path[depth]
    }

    /// The field row of an entity table an end at `point` joins: at a side when it is within `tolerance` of it, otherwise smart.
    private static func field(at point: Point, of node: DesignNode, in rect: Rect, tolerance: Double) -> ConnectorAttachment? {
        guard let table = node.table else { return nil }
        let local = Point(x: min(max(point.x - rect.x, 0), rect.width), y: min(max(point.y - rect.y, 0), rect.height))
        guard case .field(let id, _)? = table.cell(at: local, width: rect.width) else { return nil }
        let side: ConnectorSide? = tolerance > 0 && rect.width <= 3 * tolerance ? nil : local.x <= tolerance ? .left : rect.width - local.x <= tolerance ? .right : nil
        return .field(node.id, id, side)
    }

    /// What a connector dragged from a connection point starts at: a field row of an entity table, or a fixed place.
    private static func attachment(to node: DesignNode, anchor: Point, in rect: Rect) -> ConnectorAttachment {
        if anchor.x == 0 || anchor.x == 1,
           let field = field(at: Point(x: rect.x + rect.width * anchor.x, y: rect.y + rect.height * anchor.y), of: node, in: rect, tolerance: 0) { return field }
        return .fixed(node.id, anchor)
    }

    /// Whether connector `id` is attached to `target`, directly or through other connectors.
    private static func reaches(_ id: String, _ target: String, _ index: DesignIndex) -> Bool {
        var seen: Set<String> = []
        var stack = [id]
        while let next = stack.popLast() {
            if next == target { return true }
            guard seen.insert(next).inserted, let connector = index.node(next)?.connector else { continue }
            for end in [connector.start, connector.end] { if case .line(let node, _) = end.attachment { stack.append(node) } }
        }
        return false
    }

    /// `point` moved so that it lies at a multiple of 45° from `origin`.
    static func constrained(_ point: Point, from origin: Point) -> Point {
        let d = point - origin
        let angle = (atan2(d.y, d.x) / (.pi / 4)).rounded() * (.pi / 4)
        let length = d.x * cos(angle) + d.y * sin(angle)
        return Point(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
    }

    /// The document with the drag applied, worked out from where it started (`start`), so nothing piles up over a drag. `newID` is
    /// the id of the connector being drawn.
    public static func applying(_ drag: ConnectorDrag, at point: Point, to start: DesignIndex, scale: Double, constrained: Bool, freely: Bool,
                                newID: String) -> DesignDocument {
        var document = start.document
        switch drag {
        case .draw(let from): create(newID, from: freely ? nil : drop(at: from, in: start, scale: scale, ignoring: nil, other: nil), at: from)
        case .connect(let node, let anchor):
            guard let rect = start.worldRect(node), let layer = start.node(node) else { return document }
            create(newID, from: attachment(to: layer, anchor: anchor, in: rect), at: Point(x: rect.x + rect.width * anchor.x, y: rect.y + rect.height * anchor.y))
        case .end(let id, let which):
            change(id) { connector, origin in
                let other = connector.end(which.other).point + origin
                let place = constrained ? Self.constrained(point, from: other) : point
                var end = connector.end(which)
                end.attachment = constrained || freely ? nil : drop(at: place, in: start, scale: scale, ignoring: id, other: other)
                end.point = place - origin
                end.side = nil
                connector[keyPath: which.keyPath] = end
            }
        case .waypoint(let id, let number):
            change(id) { connector, origin in
                guard connector.waypoints.indices.contains(number) else { return }
                connector.waypoints[number] = bend(point, connector, number, origin)
            }
        case .segment(let id, let segment, _):
            change(id) { connector, origin in
                if connector.routing == .orthogonal {
                    move(segment, of: &connector, to: point - origin)
                } else if segment <= connector.waypoints.count {
                    connector.waypoints.insert(bend(point, connector, segment, origin), at: segment)
                }
            }
        case .label(let id, let number):
            change(id) { connector, origin in
                guard connector.labels.indices.contains(number) else { return }
                let path = ConnectorPath.flattened(connector.geometry.route, connector.routing)
                connector.labels[number].position = ConnectorPath.nearest(point - origin, on: path).position
            }
        }
        return document

        func change(_ id: String, _ body: (inout DesignConnector, Point) -> Void) {
            guard let path = start.indexPath(of: id), let rect = start.worldRect(id) else { return }
            document.update(at: path) { node in
                guard var connector = node.connector else { return }
                body(&connector, Point(x: rect.x, y: rect.y))
                node.connector = connector
            }
        }

        /// A bend at `point`, held to 45° from the one before it.
        func bend(_ point: Point, _ connector: DesignConnector, _ number: Int, _ origin: Point) -> Point {
            let before = (number == 0 ? connector.start.point : connector.waypoints[number - 1]) + origin
            return (constrained ? Self.constrained(point, from: before) : point) - origin
        }

        func create(_ id: String, from: ConnectorAttachment?, at origin: Point) {
            let place = constrained ? Self.constrained(point, from: origin) : point
            let to = constrained || freely ? nil : drop(at: place, in: start, scale: scale, ignoring: nil, other: origin)
            let joined = [from, to].compactMap { $0.flatMap { start.node($0.node) } }
            let relation = joined.count == 2 && joined.allSatisfy { $0.type == .entityTable }
            let style = relation ? start.document.connectorStyle.entityRelation : start.document.connectorStyle
            var node = DesignNode(id: id, type: .connector, width: 0, height: 0)
            node.stroke = style.stroke
            node.connector = DesignConnector(start: ConnectorEnd(point: origin, attachment: from), end: ConnectorEnd(point: place, attachment: to), style: style)
            let parent = container(of: [(from, origin), (to, place)], in: start)
            if let parent, let rect = start.worldRect(parent) { node.x = -rect.x; node.y = -rect.y }
            if document.node(id) != nil { try? document.delete([id]) }
            try? document.insert(node, parent: parent, index: nil)
        }
    }

    /// Moves a segment of an orthogonal line sideways: its bends become waypoints. At an end, the line first runs straight out.
    private static func move(_ segment: Int, of connector: inout DesignConnector, to point: Point) {
        let route = connector.geometry.route
        guard segment + 1 < route.count else { return }
        let a = route[segment], b = route[segment + 1]
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return }
        let d = Point(x: (b.x - a.x) / length, y: (b.y - a.y) / length)
        let out = min(ConnectorRouter.stub, length / 4)
        let horizontal = abs(d.x) > abs(d.y)
        func moved(_ p: Point) -> Point { horizontal ? Point(x: p.x, y: point.y) : Point(x: point.x, y: p.y) }
        var waypoints = Array(route[1..<(route.count - 1)])
        if segment == 0 { waypoints.insert(Point(x: a.x + d.x * out, y: a.y + d.y * out), at: 0) }
        if segment == route.count - 2 { waypoints.append(Point(x: b.x - d.x * out, y: b.y - d.y * out)) }
        let first = max(segment - 1, 0)
        for number in first...min(first + 1, waypoints.count - 1) { waypoints[number] = moved(waypoints[number]) }
        connector.waypoints = waypoints
    }

    /// The innermost frame that holds both ends and takes new layers; nil for the canvas.
    static func container(of ends: [(attachment: ConnectorAttachment?, point: Point)], in index: DesignIndex) -> String? {
        let chains = ends.map { end -> [String] in
            if let attachment = end.attachment { return Array(index.ancestry(of: attachment.node).dropLast()) }
            let frame = index.document.nodes.last { $0.type == .frame && $0.visible && !$0.locked && $0.frame.contains(end.point) }
            return frame.map { [$0.id] } ?? []
        }
        var common = Array(zip(chains[0], chains[1]).prefix { $0 == $1 }.map(\.0))
        while let last = common.last, !index.document.acceptsInsertedLayers(last) { common.removeLast() }
        return common.last
    }

    /// Drops the waypoints of connector `id` that do not change its route: on a straight line those within `tolerance` of it.
    public static func tidy(_ id: String, in document: inout DesignDocument, tolerance: Double) {
        guard let connector = document.node(id)?.connector else { return }
        var number = 0
        var waypoints = connector.waypoints
        func route(_ waypoints: [Point]) -> [Point] {
            var copy = document
            try? copy.update(id) { $0.connector?.waypoints = waypoints }
            var sync = ConnectorSync()
            sync.resolve(&copy, restructured: true) { _, _ in Size(width: 0, height: 0) }
            let rect = copy.worldRect(id)!
            return copy.node(id)!.connector!.geometry.route.map { Point(x: $0.x + rect.x, y: $0.y + rect.y) }
        }
        while number < waypoints.count {
            var fewer = waypoints
            fewer.remove(at: number)
            let before = number == 0 ? connector.start.point : waypoints[number - 1]
            let after = number == waypoints.count - 1 ? connector.end.point : waypoints[number + 1]
            let point = waypoints[number]
            let redundant: Bool
            switch connector.routing {
            case .straight: redundant = ConnectorPath.nearest(point, on: [before, after]).distance <= tolerance
            case .curved: redundant = point == before || point == after
            case .orthogonal:
                let a = route(waypoints), b = route(fewer)
                redundant = a.count == b.count && zip(a, b).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1e-6 }
            }
            if redundant { waypoints = fewer } else { number += 1 }
        }
        if waypoints != connector.waypoints { try? document.update(id) { $0.connector?.waypoints = waypoints } }
    }

    // MARK: Inserting a layer into a line

    /// The topmost connector whose line the center of layer `id` is on; nil when there is none it can be inserted into.
    /// `index` is the document the move began with and `rect` where the layer is now: a line goes around a layer that is put on it.
    public static func insertTarget(for id: String, at rect: Rect, in index: DesignIndex, scale: Double) -> String? {
        guard !index.connectors.isEmpty, let node = index.node(id), node.type != .connector else { return nil }
        let center = Point(x: rect.midX, y: rect.midY)
        return index.connectors.last { line in
            guard let connector = index.node(line)?.connector, let box = index.worldRect(line) else { return false }
            let reach = insertDistance / scale
            guard center.x >= box.minX - reach, center.x <= box.maxX + reach, center.y >= box.minY - reach, center.y <= box.maxY + reach,
                  !index.ancestry(of: line).contains(where: { $0 == id || index.node($0)?.instance != nil }) else { return false }
            let related = [connector.start, connector.end].compactMap { $0.attachment?.node }
            let family = Set(index.ancestry(of: id))
            guard !related.contains(where: { family.contains($0) || index.ancestry(of: $0).contains(id) }) else { return false }
            let path = ConnectorPath.flattened(connector.geometry.route, connector.routing)
            return ConnectorPath.nearest(Point(x: center.x - box.x, y: center.y - box.y), on: path).distance <= reach
        }
    }

    /// Inserts layer `id` into connector `line`: the connector ends at the layer, and a second one, whose id is returned, goes on
    /// from it to the old end.
    @discardableResult
    public static func insert(_ id: String, into line: String, of document: inout DesignDocument) throws -> String {
        guard let path = document.indexPath(of: line), let box = document.worldRect(line) else { throw DesignError("Layer not found: \(line)") }
        guard let rect = document.worldRect(id), let inserted = document.node(id) else { throw DesignError("Layer not found: \(id)") }
        let node = document[path]
        guard var first = node.connector else { throw DesignError("Layer \(line) is a \(node.type.rawValue), not a connector") }
        guard inserted.type != .connector else { throw DesignError("Layer \(id) is a connector; only other layers can be inserted into a connector") }
        guard !first.attached(to: id) else { throw DesignError("Layer \(line) is already attached to layer \(id)") }
        let points = ConnectorPath.flattened(first.geometry.route, first.routing)
        let split = min(max(ConnectorPath.nearest(Point(x: rect.midX - box.x, y: rect.midY - box.y), on: points).position, 0.001), 0.999)
        var second = first
        first.end.attachment = .smart(id)
        first.end.side = nil
        second.start.attachment = .smart(id)
        second.start.side = nil
        first.waypoints = first.waypoints.filter { ConnectorPath.nearest($0, on: points).position < split }
        second.waypoints = second.waypoints.filter { ConnectorPath.nearest($0, on: points).position >= split }
        first.labels = first.labels.filter { $0.position < split }.map { var label = $0; label.position /= split; return label }
        second.labels = second.labels.filter { $0.position >= split }.map { var label = $0; label.position = (label.position - split) / (1 - split); return label }
        var copy = node
        copy.id = DesignDocument.newID(existing: document.allIDs())
        copy.connector = second
        copy.component = false
        try document.insert(copy, parent: document.parentID(of: line) ?? nil, index: path.last! + 1)
        document.update(at: path) { $0.connector = first }
        // Connectors that end on the line stay where they are on it.
        func follow(_ nodes: inout [DesignNode]) {
            for index in nodes.indices {
                if var connector = nodes[index].connector {
                    var changed = false
                    for end in ConnectorEndpoint.allCases {
                        guard case .line(line, let position) = connector.end(end).attachment else { continue }
                        connector[keyPath: end.keyPath].attachment = position < split ? .line(line, position / split)
                            : .line(copy.id, (position - split) / (1 - split))
                        changed = true
                    }
                    if changed { nodes[index].connector = connector }
                }
                if !nodes[index].children.isEmpty { follow(&nodes[index].children) }
            }
        }
        follow(&document.nodes)
        return copy.id
    }
}

extension DesignConnector {
    /// Whether an end is attached to layer `id`.
    public func attached(to id: String) -> Bool { start.attachment?.node == id || end.attachment?.node == id }

    /// Swaps the two ends' markers.
    public mutating func swapEnds() {
        swap(&start.marker, &end.marker)
        swap(&start.markerSize, &end.markerSize)
    }
}
