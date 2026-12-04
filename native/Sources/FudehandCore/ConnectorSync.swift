import Foundation

/// Keeps connectors in step with the document: resolves their ends, routes them, and writes their geometry and bounding boxes. Runs
/// after layout on every edit. The result depends on the document alone, never on an earlier route (ADR 0017).
struct ConnectorSync {
    /// The index paths of the document's connectors, in document order; nil until looked up. They hold until layers are added,
    /// removed, or reordered.
    private var found: [[Int]]?
    /// The index paths of the layers connectors are attached to.
    private var places: [String: [Int]] = [:]

    /// The last orthogonal route of each connector, with everything it was worked out from, so that only connectors whose ends or
    /// surroundings changed are routed again.
    private var routes: [String: (start: ConnectorRouter.End, end: ConnectorRouter.End, seen: Rect, near: [Rect], points: [Point])] = [:]

    /// Forgets what is known of the document's structure.
    mutating func reset() {
        found = nil
        places = [:]
        routes = [:]
    }

    private struct Item {
        let path: [Int]
        /// The canvas position of the layer holding the connector.
        let origin: Point
        var node: DesignNode
        var connector: DesignConnector
        /// Whether it and every layer it is in are visible.
        let shown: Bool
        /// The route on the canvas, once worked out.
        var route: [Point] = []
    }

    /// Values that differ by less are the same, so resolving a resolved document changes nothing.
    private static let epsilon = 1e-6

    mutating func resolve(_ document: inout DesignDocument, restructured: Bool, measure: TextMeasure) {
        // A group takes the size of the connectors in it, which other connectors may be attached to.
        var first = restructured
        for _ in 0..<4 {
            guard resolveOnce(&document, restructured: first, measure: measure) else { return }
            first = false
        }
    }

    /// Returns whether layers other than connectors changed, so that connectors may have to be resolved again.
    private mutating func resolveOnce(_ document: inout DesignDocument, restructured: Bool, measure: TextMeasure) -> Bool {
        if restructured { reset() }
        let paths = found ?? Self.connectorPaths(document.nodes)
        found = paths
        guard !paths.isEmpty else { return false }
        var items: [String: Item] = [:]
        var order: [String] = []
        for path in paths {
            let node = document[path]
            guard let connector = node.connector else { continue }
            let world = Self.worldRect(path, in: document)
            items[node.id] = Item(path: path, origin: Point(x: world.x - node.x, y: world.y - node.y), node: node, connector: connector,
                                  shown: (1...path.count).allSatisfy { document[Array(path.prefix($0))].visible })
            order.append(node.id)
        }
        locate(Set(items.values.flatMap { [$0.connector.start, $0.connector.end].compactMap { $0.attachment?.node } }), in: document)

        var obstacles: [[Int]: [Rect]] = [:]
        var routing: Set<String> = []
        func route(_ id: String) {
            guard var item = items[id], item.route.isEmpty, routing.insert(id).inserted else { return }
            var connector = item.connector
            for end in ConnectorEndpoint.allCases {
                guard let attachment = connector.end(end).attachment else { continue }
                let target = places[attachment.node]
                // A group it is in would grow with it.
                var valid = target != nil && attachment.node != id && !(item.path.starts(with: target!) && document[target!].type == .group)
                if case .line = attachment {
                    route(attachment.node)
                    // On a cycle the connector's target has no route yet.
                    valid = valid && items[attachment.node]?.route.isEmpty == false
                } else if items[attachment.node] != nil {
                    valid = false
                }
                if case .field(_, let field, _) = attachment { valid = valid && document[target!].table?.fields.contains { $0.id == field } == true }
                if !valid { connector.free(end.keyPath) }
            }
            let base = Point(x: item.origin.x + item.node.x, y: item.origin.y + item.node.y)
            let waypoints = connector.waypoints.map { $0 + base }
            /// The rectangle of the layer an end is attached to; nil for free ends and ends on connectors.
            func rect(_ end: ConnectorEndpoint) -> Rect? {
                switch connector.end(end).attachment {
                case .smart(let node), .fixed(let node, _), .field(let node, _, _): return places[node].map { Self.worldRect($0, in: document) }
                case .line, nil: return nil
                }
            }
            /// The rectangle of the field row an end is attached to.
            func row(_ node: String, _ field: String) -> Rect {
                let table = places[node]!, rect = Self.worldRect(table, in: document)
                let row = document[table].table!.connectionRect(field, width: rect.width)!
                return Rect(x: rect.x + row.x, y: rect.y + row.y, width: row.width, height: row.height)
            }
            func spot(_ point: Point) -> Rect { Rect(x: point.x, y: point.y, width: 0, height: 0) }
            /// What the other end faces: the nearest waypoint, else this end.
            func extent(_ end: ConnectorEndpoint) -> Rect {
                switch connector.end(end).attachment {
                case .smart: return rect(end)!
                case .fixed(_, let anchor): let r = rect(end)!; return spot(Point(x: r.x + r.width * anchor.x, y: r.y + r.height * anchor.y))
                case .line(let node, let position): return spot(place(node, position).point)
                case .field(let node, let field, let side):
                    let row = row(node, field)
                    return side.map { spot(ConnectorRouter.middle(of: $0, of: row)) } ?? row
                case nil: return spot(connector.end(end).point + base)
                }
            }
            func place(_ node: String, _ position: Double) -> (point: Point, direction: Point) {
                let target = items[node]!
                return ConnectorPath.place(at: position, on: ConnectorPath.flattened(target.route, target.connector.routing))
            }
            func resolved(_ end: ConnectorEndpoint) -> ConnectorRouter.End {
                let next = end == .start ? waypoints.first : waypoints.last
                let facing = next.map(spot) ?? extent(end.other)
                switch connector.end(end).attachment {
                case .smart(let node):
                    let place = rect(end)!, layer = document[places[node]!]
                    let bounds = layer.outlineBounds
                    var target = Rect(x: place.x + bounds.x, y: place.y + bounds.y, width: bounds.width, height: bounds.height)
                    var side = ConnectorRouter.side(of: target, facing: facing)
                    // A connector from a layer to itself leaves one side and comes back to another.
                    if next == nil, connector.end(end.other).attachment == .smart(node) { side = end == .start ? .right : .bottom }
                    let point = layer.outlinePoint(side) + Point(x: place.x, y: place.y)
                    // A line out of a shape's slanted side starts inside its box, so the box to leave ends where the line starts.
                    switch side {
                    case .left: target = Rect(x: point.x, y: target.y, width: target.maxX - point.x, height: target.height)
                    case .right: target.width = point.x - target.x
                    case .top: target = Rect(x: target.x, y: point.y, width: target.width, height: target.maxY - point.y)
                    case .bottom: target.height = point.y - target.y
                    }
                    return ConnectorRouter.End(point: point, side: side, rect: target)
                case .fixed(_, let anchor):
                    let target = rect(end)!
                    let inside = min(anchor.x, 1 - anchor.x) * target.width > 1 && min(anchor.y, 1 - anchor.y) * target.height > 1
                    return ConnectorRouter.End(point: Point(x: target.x + target.width * anchor.x, y: target.y + target.height * anchor.y),
                                               side: ConnectorRouter.side(nearest: anchor, in: target), rect: inside ? nil : target)
                case .field(let node, let field, let side):
                    let row = row(node, field)
                    // Both ends leave on the right while neither table is beside the other, so stacked tables keep one route.
                    let side = side ?? (facing.maxX < row.minX ? .left : .right)
                    return ConnectorRouter.End(point: ConnectorRouter.middle(of: side, of: row), side: side, rect: rect(end))
                case .line(let node, let position):
                    let (point, along) = place(node, position)
                    // Across the line it ends on, toward the other end.
                    let side: ConnectorSide = abs(along.x) >= abs(along.y) ? (facing.midY >= point.y ? .bottom : .top)
                        : (facing.midX >= point.x ? .right : .left)
                    return ConnectorRouter.End(point: point, side: side, rect: nil)
                case nil:
                    let point = connector.end(end).point + base
                    return ConnectorRouter.End(point: point, side: connector.end(end).side ?? .facing(Point(x: facing.midX, y: facing.midY) - point), rect: nil)
                }
            }
            let start = resolved(.start), end = resolved(.end)
            var around: [Rect] = []
            if connector.routing == .orthogonal, waypoints.isEmpty {
                let container = Self.frame(of: item.path, in: document)
                if obstacles[container] == nil { obstacles[container] = Self.obstacles(in: container, of: document) }
                let targets = [rect(.start) ?? spot(start.point), rect(.end) ?? spot(end.point)]
                around = obstacles[container]!.filter { obstacle in
                    !targets.contains { $0.width == 0 && $0.height == 0 ? obstacle.contains(Point(x: $0.x, y: $0.y)) : obstacle.intersects($0) }
                }
            }
            item.connector = connector
            if connector.routing == .orthogonal, waypoints.isEmpty {
                func near(_ seen: Rect) -> [Rect] {
                    let reach = ConnectorRouter.clearance + 1
                    let area = Rect(x: seen.x - reach, y: seen.y - reach, width: seen.width + 2 * reach, height: seen.height + 2 * reach)
                    return around.filter(area.intersects)
                }
                if let known = routes[id], known.start == start, known.end == end, near(known.seen) == known.near {
                    item.route = known.points
                } else {
                    let result = ConnectorRouter.orthogonal(from: start, to: end, obstacles: around)
                    routes[id] = (start, end, result.seen, near(result.seen), result.points)
                    item.route = result.points
                }
            } else {
                item.route = ConnectorRouter.route(connector.routing, from: start, to: end, waypoints: waypoints, obstacles: around)
            }
            items[id] = item
        }
        order.forEach(route)

        var results: [(path: [Int], node: DesignNode)] = []
        let jumps = self.jumps(order.compactMap { items[$0] }, document.connectorJumps)
        for id in order {
            guard let item = items[id], !item.route.isEmpty else { continue }
            let points = ConnectorPath.flattened(item.route, item.connector.routing)
            let box = Rect.union(points.map { Rect(x: $0.x, y: $0.y, width: 0, height: 0) })!
            let corner = Point(x: box.x, y: box.y)
            let moved = corner - Point(x: item.origin.x + item.node.x, y: item.origin.y + item.node.y)
            var node = item.node, connector = item.connector
            node.x = corner.x - item.origin.x
            node.y = corner.y - item.origin.y
            // Within what reading a file accepts, as `DesignLayout.clamp` keeps the other layers.
            let limit = DesignJSON.maximumMagnitude
            func clamped(_ value: Double) -> Double { min(max(value, -limit), limit) }
            node.x = clamped(node.x)
            node.y = clamped(node.y)
            node.width = min(box.width, limit)
            node.height = min(box.height, limit)
            connector.geometry.route = item.route.map { Point(x: clamped($0.x - corner.x), y: clamped($0.y - corner.y)) }
            connector.start.point = connector.geometry.route[0]
            connector.end.point = connector.geometry.route[connector.geometry.route.count - 1]
            connector.waypoints = connector.waypoints.map { Point(x: clamped($0.x - moved.x), y: clamped($0.y - moved.y)) }
            let local = points.map { $0 - corner }
            connector.geometry.labelFrames = connector.labels.map { label in
                let size = measure(label.designText, nil)
                // A little room around the text, where the line is left out under it.
                return ConnectorPath.labelFrame(label, size: Size(width: size.width + 8, height: size.height), on: local,
                                                strokeWidth: node.stroke?.width ?? 0)
            }
            connector.geometry.jumps = (jumps[id] ?? []).map { $0 - corner }
            connector.geometry.jump = connector.geometry.jumps.isEmpty ? .none : connector.jump ?? document.connectorJumps
            if connector.end(.start).attachment != nil { connector.start.side = nil }
            if connector.end(.end).attachment != nil { connector.end.side = nil }
            node.connector = connector
            if !Self.same(node, item.node) { results.append((item.path, node)) }
        }
        guard !results.isEmpty else { return false }
        let before = document.nodes
        for result in results { document.update(at: result.path) { $0 = result.node } }
        // A group is the size of its child layers, connectors included.
        if results.contains(where: { result in (1..<result.path.count).contains { document[Array(result.path.prefix($0))].type == .group } }) {
            DesignLayout.apply(to: &document.nodes, measure: measure, unchangedFrom: before)
            return true
        }
        return false
    }

    /// Pasted copies keep their paths: a copied orthogonal line that the layers around it now would reroute gets its bends as waypoints.
    static func keepPaths(of copies: [DesignNode], in document: inout DesignDocument) {
        var lines: [DesignNode] = []
        DesignDocument(nodes: copies).forEach { if let connector = $0.connector, connector.routing == .orthogonal, connector.waypoints.isEmpty { lines.append($0) } }
        guard !lines.isEmpty else { return }
        var resolved = document
        var sync = ConnectorSync()
        sync.resolve(&resolved, restructured: true) { _, _ in Size(width: 0, height: 0) }
        for line in lines {
            guard let now = resolved.node(line.id)?.connector?.geometry.route, let old = line.connector?.geometry.route, let first = old.first else { continue }
            // The same ends, another way between them.
            let a = now.map { $0 - now[0] }, b = old.map { $0 - first }
            guard !same(a, b), same([a[a.count - 1]], [b[b.count - 1]]) else { continue }
            try? document.update(line.id) { $0.connector?.bakeBends() }
        }
    }

    // MARK: Looking layers up

    private static func connectorPaths(_ nodes: [DesignNode]) -> [[Int]] {
        var result: [[Int]] = []
        func visit(_ nodes: [DesignNode], _ path: [Int]) {
            for index in nodes.indices {
                if nodes[index].type == .connector { result.append(path + [index]) }
                if !nodes[index].children.isEmpty { visit(nodes[index].children, path + [index]) }
            }
        }
        visit(nodes, [])
        return result
    }

    /// Finds the index paths of `ids` not known yet; a layer the document lacks has none.
    private mutating func locate(_ ids: Set<String>, in document: DesignDocument) {
        var missing = ids.filter { places[$0] == nil }
        func visit(_ nodes: [DesignNode], _ path: [Int]) {
            for index in nodes.indices where !missing.isEmpty {
                if missing.remove(nodes[index].id) != nil { places[nodes[index].id] = path + [index] }
                visit(nodes[index].children, path + [index])
            }
        }
        if !missing.isEmpty { visit(document.nodes, []) }
    }

    static func worldRect(_ path: [Int], in document: DesignDocument) -> Rect {
        var rect = Rect(x: 0, y: 0, width: 0, height: 0)
        func visit(_ nodes: [DesignNode], _ depth: Int) {
            let node = nodes[path[depth]]
            rect = Rect(x: rect.x + node.x, y: rect.y + node.y, width: node.width, height: node.height)
            if depth + 1 < path.count { visit(node.children, depth + 1) }
        }
        visit(document.nodes, 0)
        return rect
    }

    /// The index path of the frame a layer is in, past groups; empty for the canvas.
    private static func frame(of path: [Int], in document: DesignDocument) -> [Int] {
        var container = Array(path.dropLast())
        while !container.isEmpty, document[container].type != .frame { container.removeLast() }
        return container
    }

    /// The layers a line in this frame goes around, on the canvas: its visible children, groups and container shapes as their own children.
    private static func obstacles(in container: [Int], of document: DesignDocument) -> [Rect] {
        var result: [Rect] = []
        func add(_ nodes: [DesignNode], _ origin: Point) {
            for node in nodes where node.visible && node.type != .connector {
                if node.type == .group || node.shape?.kind.isContainer == true { add(node.children, Point(x: origin.x + node.x, y: origin.y + node.y)); continue }
                result.append(Rect(x: origin.x + node.x, y: origin.y + node.y, width: node.width, height: node.height))
            }
        }
        if container.isEmpty {
            add(document.nodes, Point(x: 0, y: 0))
        } else {
            let rect = worldRect(container, in: document)
            add(document[container].children, Point(x: rect.x, y: rect.y))
        }
        return result
    }

    // MARK: Jumps

    /// Where each connector that jumps crosses the ones before it, on the canvas.
    private func jumps(_ items: [Item], _ setting: ConnectorJump) -> [String: [Point]] {
        var result: [String: [Point]] = [:]
        let lines = items.map { item -> (item: Item, box: Rect, shown: Bool) in
            (item, Rect.union(item.route.map { Rect(x: $0.x, y: $0.y, width: 0, height: 0) }) ?? Rect(x: 0, y: 0, width: 0, height: 0),
             item.shown && item.connector.routing != .curved)
        }
        for (index, line) in lines.enumerated() where line.shown && (line.item.connector.jump ?? setting) != .none {
            var points: [Point] = []
            for below in lines[..<index] where below.shown {
                guard line.box.minX <= below.box.maxX, below.box.minX <= line.box.maxX,
                      line.box.minY <= below.box.maxY, below.box.minY <= line.box.maxY else { continue }
                for (a, b) in zip(line.item.route, line.item.route.dropFirst()) {
                    for (c, d) in zip(below.item.route, below.item.route.dropFirst()) {
                        if let point = Self.crossing(a, b, c, d) { points.append(point) }
                    }
                }
            }
            if !points.isEmpty { result[line.item.node.id] = points }
        }
        return result
    }

    /// Where two segments cross away from their ends.
    private static func crossing(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> Point? {
        let r = b - a, s = d - c
        let cross = r.x * s.y - r.y * s.x
        guard abs(cross) > 1e-9 else { return nil }
        let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / cross, u = ((c.x - a.x) * r.y - (c.y - a.y) * r.x) / cross
        guard t > 1e-6, t < 1 - 1e-6, u > 1e-6, u < 1 - 1e-6 else { return nil }
        return Point(x: a.x + r.x * t, y: a.y + r.y * t)
    }

    // MARK: Comparing

    private static func same(_ a: DesignNode, _ b: DesignNode) -> Bool {
        guard let p = a.connector, let q = b.connector, same([a.x, a.y, a.width, a.height], [b.x, b.y, b.width, b.height]),
              same(p.geometry.route, q.geometry.route), same(p.waypoints, q.waypoints), same(p.geometry.jumps, q.geometry.jumps),
              p.geometry.jump == q.geometry.jump, same([p.start.point, p.end.point], [q.start.point, q.end.point]),
              p.geometry.labelFrames.count == q.geometry.labelFrames.count,
              zip(p.geometry.labelFrames, q.geometry.labelFrames).allSatisfy({ same([$0.x, $0.y, $0.width, $0.height], [$1.x, $1.y, $1.width, $1.height]) })
        else { return false }
        return p.start.attachment == q.start.attachment && p.end.attachment == q.end.attachment && p.start.side == q.start.side && p.end.side == q.end.side
    }

    private static func same(_ a: [Double], _ b: [Double]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= epsilon } }
    private static func same(_ a: [Point], _ b: [Point]) -> Bool {
        a.count == b.count && zip(a, b).allSatisfy { abs($0.x - $1.x) <= epsilon && abs($0.y - $1.y) <= epsilon }
    }
}

extension DesignDocument {
    /// Checks the ends of the connectors among `ids` for an Agent's edit; a file or a paste with such ends opens with them free.
    public func checkConnectors(_ ids: Set<String>) throws {
        var byID: [String: DesignNode] = [:]
        forEach { byID[$0.id] = $0 }
        for id in ids.sorted() {
            guard let connector = byID[id]?.connector else { continue }
            for end in ConnectorEndpoint.allCases {
                guard let attachment = connector.end(end).attachment else { continue }
                func fail(_ text: String) -> DesignError { DesignError("Layer \(id): connector.\(end.rawValue) \(text)") }
                guard let target = byID[attachment.node] else { throw fail("is attached to a layer that does not exist: \(attachment.node)") }
                if attachment.node == id { throw fail("cannot be attached to the connector itself") }
                if target.type == .group, DesignDocument(nodes: [target]).allIDs().contains(id) {
                    throw fail("cannot be attached to a group the connector is in: \(attachment.node)")
                }
                if case .field(_, let field, _) = attachment {
                    guard let table = target.table else { throw fail("takes field only when node is an entity table; \(attachment.node) is a \(target.type.rawValue)") }
                    guard table.fields.contains(where: { $0.id == field }) else { throw fail("is attached to a field that does not exist: \(field)") }
                } else if case .line = attachment {
                    guard target.type == .connector else { throw fail("takes position only when node is a connector; \(attachment.node) is a \(target.type.rawValue)") }
                } else if target.type == .connector {
                    throw fail("needs position, because \(attachment.node) is a connector")
                }
            }
            var seen: Set<String> = []
            func follow(_ next: String) throws {
                guard seen.insert(next).inserted, let connector = byID[next]?.connector else { return }
                for end in ConnectorEndpoint.allCases {
                    guard case .line(let target, _) = connector.end(end).attachment else { continue }
                    if target == id { throw DesignError("Layer \(id): connectors cannot be attached to each other in a cycle") }
                    try follow(target)
                }
            }
            try follow(id)
        }
    }
}
