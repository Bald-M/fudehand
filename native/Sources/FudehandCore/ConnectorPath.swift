import Foundation

public enum PathElement: Equatable, Sendable {
    case move(Point)
    case line(Point)
    case cubic(Point, Point, Point)
    case close
}

/// What a connector's line is made of, for drawing, hit testing, and placing things along it. All in the route's coordinates.
public enum ConnectorPath {
    static let curveSteps = 24
    /// Half the width of a jump over another connector.
    static let jumpRadius = 6.0
    /// How close to a label its text's edge comes to the line beside it.
    static let labelGap = 4.0

    /// The line as straight segments, corners not rounded: what positions along it are measured on.
    public static func flattened(_ route: [Point], _ routing: ConnectorRouting) -> [Point] {
        guard routing == .curved, route.count >= 4 else { return route }
        var result = [route[0]]
        for index in stride(from: 0, to: route.count - 3, by: 3) {
            for step in 1...curveSteps {
                result.append(cubic(route[index], route[index + 1], route[index + 2], route[index + 3], Double(step) / Double(curveSteps)))
            }
        }
        return result
    }

    static func cubic(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ t: Double) -> Point {
        let u = 1 - t
        let w = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
        return Point(x: a.x * w.0 + b.x * w.1 + c.x * w.2 + d.x * w.3, y: a.y * w.0 + b.y * w.1 + c.y * w.2 + d.y * w.3)
    }

    static func length(_ points: [Point]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }

    /// The point at a fraction of the length, and the direction the line runs in there (a unit vector; right when it has no length).
    public static func place(at position: Double, on points: [Point]) -> (point: Point, direction: Point) {
        guard points.count > 1 else { return (points.first ?? Point(x: 0, y: 0), Point(x: 1, y: 0)) }
        var left = min(max(position, 0), 1) * length(points)
        var direction = Point(x: 1, y: 0)
        for (a, b) in zip(points, points.dropFirst()) {
            let size = hypot(b.x - a.x, b.y - a.y)
            guard size > 1e-9 else { continue }
            direction = Point(x: (b.x - a.x) / size, y: (b.y - a.y) / size)
            if left <= size { return (Point(x: a.x + direction.x * left, y: a.y + direction.y * left), direction) }
            left -= size
        }
        return (points[points.count - 1], direction)
    }

    /// The nearest place on the line to `point`: its distance, the fraction of the length it is at, and the segment it is on.
    public static func nearest(_ point: Point, on points: [Point]) -> (distance: Double, position: Double, segment: Int) {
        var best = (distance: Double.infinity, position: 0.0, segment: 0)
        let total = length(points)
        var passed = 0.0
        for index in 0..<max(points.count - 1, 0) {
            let a = points[index], d = points[index + 1] - a
            let size = hypot(d.x, d.y)
            let t = size == 0 ? 0 : min(max(((point.x - a.x) * d.x + (point.y - a.y) * d.y) / (size * size), 0), 1)
            let distance = hypot(point.x - a.x - d.x * t, point.y - a.y - d.y * t)
            if distance < best.distance { best = (distance, total == 0 ? 0 : (passed + size * t) / total, index) }
            passed += size
        }
        return best
    }

    /// The place of a label of `size` on the line.
    static func labelFrame(_ label: ConnectorLabel, size: Size, on points: [Point], strokeWidth: Double) -> Rect {
        let (point, d) = place(at: label.position, on: points)
        var center = point
        if label.placement != .center {
            // The left of a line running right is up.
            let sign = label.placement == .left ? 1.0 : -1.0
            let normal = Point(x: d.y * sign, y: -d.x * sign)
            let reach = abs(normal.x) * size.width / 2 + abs(normal.y) * size.height / 2 + labelGap + strokeWidth / 2
            center = Point(x: point.x + normal.x * reach, y: point.y + normal.y * reach)
        }
        return Rect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Drawing

    /// A connector's drawing: the lines to stroke (with the dash pattern), and the markers to fill or stroke solid.
    public struct Drawing: Equatable {
        public var lines: [PathElement]
        public var markers: [(elements: [PathElement], filled: Bool)]
        public static func == (a: Drawing, b: Drawing) -> Bool {
            a.lines == b.lines && a.markers.map(\.elements) == b.markers.map(\.elements) && a.markers.map(\.filled) == b.markers.map(\.filled)
        }
    }

    public static func drawing(_ connector: DesignConnector, strokeWidth: Double) -> Drawing {
        let route = connector.geometry.route
        guard route.count > 1 else { return Drawing(lines: [], markers: []) }
        var points = route
        var markers: [(elements: [PathElement], filled: Bool)] = []
        for endpoint in ConnectorEndpoint.allCases {
            let end = connector.end(endpoint)
            guard end.marker != .none else { continue }
            let ordered = endpoint == .start ? points : points.reversed()
            let tip = ordered[0]
            // The direction the line comes in from, past points that coincide with the tip.
            guard let from = ordered.dropFirst().first(where: { hypot($0.x - tip.x, $0.y - tip.y) > 1e-6 }) else { continue }
            let size = hypot(tip.x - from.x, tip.y - from.y)
            let d = Point(x: (tip.x - from.x) / size, y: (tip.y - from.y) / size)
            markers.append((marker(end.marker, size: end.markerSize, at: tip, direction: d), end.marker != .hollowArrow && !ConnectorMarker.cardinalities.contains(end.marker)))
            // The line stops at the marker's back, so it does not show through a hollow one.
            let trim = connector.routing == .curved ? min(end.markerSize, size) : min(end.markerSize, max(size - 1e-3, 0))
            let base = Point(x: tip.x - d.x * trim, y: tip.y - d.y * trim)
            points[endpoint == .start ? 0 : points.count - 1] = base
        }
        var lines = connector.routing == .curved ? curved(points)
            : segments(points, radius: connector.routing == .orthogonal ? connector.cornerRadius : 0,
                       jumps: connector.geometry.jumps, jump: connector.geometry.jump)
        if connector.isDouble { lines = offset(lines, by: strokeWidth) + offset(lines, by: -strokeWidth) }
        return Drawing(lines: lines, markers: markers)
    }

    private static func marker(_ marker: ConnectorMarker, size: Double, at tip: Point, direction d: Point) -> [PathElement] {
        /// `back` along the line from the tip, `across` to its left.
        func at(_ back: Double, _ across: Double) -> Point { Point(x: tip.x - d.x * back + d.y * across, y: tip.y - d.y * back - d.x * across) }
        func polygon(_ points: [Point]) -> [PathElement] { [.move(points[0])] + points.dropFirst().map { .line($0) } + [.close] }
        /// Parts of the Crow's Foot symbols, placed as fractions of the size back from the tip.
        func stem(from: Double = 1, to: Double) -> [PathElement] { [.move(at(size * from, 0)), .line(at(size * to, 0))] }
        func bar(_ back: Double) -> [PathElement] { [.move(at(size * back, size * 0.4)), .line(at(size * back, -size * 0.4))] }
        func foot(apex: Double) -> [PathElement] {
            [.move(at(0, size * 0.4)), .line(at(size * apex, 0)), .line(at(0, -size * 0.4))] + stem(from: apex, to: 0)
        }
        func ring(_ center: Double) -> [PathElement] {
            let r = size * 0.2, c = size * center, k = r * 0.5522847498
            return [.move(at(c - r, 0)), .cubic(at(c - r, k), at(c - k, r), at(c, r)), .cubic(at(c + k, r), at(c + r, k), at(c + r, 0)),
                    .cubic(at(c + r, -k), at(c + k, -r), at(c, -r)), .cubic(at(c - k, -r), at(c - r, -k), at(c - r, 0)), .close]
        }
        switch marker {
        case .none: return []
        case .one: return stem(to: 0) + bar(0.5)
        case .many: return foot(apex: 1)
        case .onlyOne: return stem(to: 0) + bar(0.4) + bar(0.75)
        case .zeroOrOne: return stem(to: 0.8) + ring(0.8) + stem(from: 0.4, to: 0) + bar(0.2)
        case .oneOrMany: return stem(to: 0.65) + foot(apex: 0.65) + bar(0.85)
        case .zeroOrMany: return foot(apex: 0.6) + ring(0.8)
        case .arrow, .hollowArrow: return polygon([at(0, 0), at(size, size * 0.45), at(size, -size * 0.45)])
        case .square: return polygon([at(0, size / 2), at(0, -size / 2), at(size, -size / 2), at(size, size / 2)])
        case .diamond: return polygon([at(0, 0), at(size / 2, size * 0.35), at(size, 0), at(size / 2, -size * 0.35)])
        case .circle:
            let r = size / 2, k = r * 0.5522847498
            return [.move(at(0, 0)), .cubic(at(0, k), at(r - k, r), at(r, r)), .cubic(at(r + k, r), at(size, k), at(size, 0)),
                    .cubic(at(size, -k), at(r + k, -r), at(r, -r)), .cubic(at(r - k, -r), at(0, -k), at(0, 0)), .close]
        }
    }

    private static func curved(_ points: [Point]) -> [PathElement] {
        var result: [PathElement] = [.move(points[0])]
        guard points.count >= 4 else {
            for point in points.dropFirst() { result.append(.line(point)) }
            return result
        }
        for index in stride(from: 1, to: points.count - 2, by: 3) { result.append(.cubic(points[index], points[index + 1], points[index + 2])) }
        return result
    }

    private static func segments(_ points: [Point], radius: Double, jumps: [Point], jump: ConnectorJump) -> [PathElement] {
        var result: [PathElement] = [.move(points[0])]
        var corner = 0.0
        for index in 1..<points.count {
            let a = points[index - 1], b = points[index]
            let size = hypot(b.x - a.x, b.y - a.y)
            guard size > 1e-9 else { continue }
            let d = Point(x: (b.x - a.x) / size, y: (b.y - a.y) / size)
            func at(_ distance: Double) -> Point { Point(x: a.x + d.x * distance, y: a.y + d.y * distance) }
            // The corner's rounding takes at most half of each segment.
            var next = 0.0
            if index < points.count - 1, radius > 0 { next = min(radius, size / 2, hypot(points[index + 1].x - b.x, points[index + 1].y - b.y) / 2) }
            if jump != .none {
                var clear = corner
                let places = jumps.compactMap { point -> Double? in
                    let along = (point.x - a.x) * d.x + (point.y - a.y) * d.y
                    let across = abs((point.x - a.x) * d.y - (point.y - a.y) * d.x)
                    return across < 1e-3 && along > 0 && along < size ? along : nil
                }.sorted()
                for place in places where place - jumpRadius >= clear && place + jumpRadius <= size - next {
                    result.append(.line(at(place - jumpRadius)))
                    let to = at(place + jumpRadius)
                    if jump == .gap {
                        result.append(.move(to))
                    } else {
                        // Arcs bulge up, or right on a vertical line.
                        let up = d.x > 0 || (d.x == 0 && d.y > 0) ? Point(x: d.y, y: -d.x) : Point(x: -d.y, y: d.x)
                        let k = jumpRadius * 4 / 3
                        let from = at(place - jumpRadius)
                        result.append(.cubic(Point(x: from.x + up.x * k, y: from.y + up.y * k), Point(x: to.x + up.x * k, y: to.y + up.y * k), to))
                    }
                    clear = place + jumpRadius
                }
            }
            if next > 0 {
                let after = points[index + 1], run = hypot(after.x - b.x, after.y - b.y)
                let from = at(size - next), to = Point(x: b.x + (after.x - b.x) / run * next, y: b.y + (after.y - b.y) / run * next)
                let k = 0.5522847498
                result.append(.line(from))
                result.append(.cubic(Point(x: from.x + (b.x - from.x) * k, y: from.y + (b.y - from.y) * k),
                                     Point(x: to.x + (b.x - to.x) * k, y: to.y + (b.y - to.y) * k), to))
            } else {
                result.append(.line(b))
            }
            corner = next
        }
        return result
    }

    /// Each of the path's lines moved sideways, as straight segments.
    private static func offset(_ elements: [PathElement], by distance: Double) -> [PathElement] {
        var lines: [[Point]] = []
        for element in elements {
            switch element {
            case .move(let p): lines.append([p])
            case .line(let p): lines[lines.count - 1].append(p)
            case .cubic(let a, let b, let c):
                let from = lines[lines.count - 1].last!
                for step in 1...curveSteps { lines[lines.count - 1].append(cubic(from, a, b, c, Double(step) / Double(curveSteps))) }
            case .close: break
            }
        }
        return lines.flatMap { line -> [PathElement] in
            let points = ConnectorRouter.tidied(line)
            guard points.count > 1, points.first != points.last || points.count > 2 else { return [] }
            func normal(_ i: Int) -> Point {
                let d = points[i + 1] - points[i], size = max(hypot(d.x, d.y), 1e-9)
                return Point(x: d.y / size, y: -d.x / size)
            }
            let moved = points.indices.map { i -> Point in
                let before = normal(max(i - 1, 0)), after = normal(min(i, points.count - 2))
                // A miter joint, limited where the line nearly turns back.
                let scale = distance / max(1 + before.x * after.x + before.y * after.y, 0.2)
                return Point(x: points[i].x + (before.x + after.x) * scale, y: points[i].y + (before.y + after.y) * scale)
            }
            return [.move(moved[0])] + moved.dropFirst().map { .line($0) }
        }
    }

    /// The area a connector paints beyond its route: half the line, the markers, the jumps, and the labels.
    static func paintBounds(_ connector: DesignConnector, strokeWidth: Double) -> Rect? {
        let points = flattened(connector.geometry.route, connector.routing)
        guard let bounds = Rect.union(points.map { Rect(x: $0.x, y: $0.y, width: 0, height: 0) }) else { return nil }
        var reach = strokeWidth * (connector.isDouble ? 4 : 2)
        for end in [connector.start, connector.end] where end.marker != .none { reach = max(reach, end.markerSize + strokeWidth) }
        if !connector.geometry.jumps.isEmpty { reach = max(reach, jumpRadius * 1.5 + strokeWidth) }
        let line = Rect(x: bounds.x - reach, y: bounds.y - reach, width: bounds.width + 2 * reach, height: bounds.height + 2 * reach)
        return Rect.union([line] + connector.geometry.labelFrames)
    }
}
