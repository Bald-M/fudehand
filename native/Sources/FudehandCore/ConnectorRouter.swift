import Foundation

/// Connector routes as pure geometry: the same input always gives the same points.
public enum ConnectorRouter {
    /// One end as the router sees it.
    struct End: Equatable {
        var point: Point
        var side: ConnectorSide
        /// The layer attached to, which the line leaves and does not cross; nil for a free end or an end on a connector.
        var rect: Rect?
    }

    /// How far an orthogonal line runs straight out of its ends.
    static let stub = 20.0
    /// How far an orthogonal line stays from the layers it goes around.
    static let clearance = 10.0
    /// What a bend costs, in points of length, when orthogonal paths are compared.
    static let bendCost = 40.0
    /// What crossing one of the two targets costs.
    private static let crossingCost = 1e7
    /// The most layers one search goes around; past this the plain elbow is used.
    static let maximumBlockers = 40

    /// The side of `rect` facing `other`: along the axis where the gap between them is larger, horizontal on ties.
    static func side(of rect: Rect, facing other: Rect) -> ConnectorSide {
        let gapX = max(other.minX - rect.maxX, rect.minX - other.maxX), gapY = max(other.minY - rect.maxY, rect.minY - other.maxY)
        return gapX >= gapY ? (other.midX >= rect.midX ? .right : .left) : (other.midY >= rect.midY ? .bottom : .top)
    }

    static func middle(of side: ConnectorSide, of rect: Rect) -> Point {
        switch side {
        case .top: return Point(x: rect.midX, y: rect.minY)
        case .right: return Point(x: rect.maxX, y: rect.midY)
        case .bottom: return Point(x: rect.midX, y: rect.maxY)
        case .left: return Point(x: rect.minX, y: rect.midY)
        }
    }

    /// The side of a layer nearest to a place in it given as fractions; right and bottom only when nearer than left and top.
    static func side(nearest anchor: Point, in rect: Rect) -> ConnectorSide {
        let distances: [(ConnectorSide, Double)] = [(.right, (1 - anchor.x) * rect.width), (.left, anchor.x * rect.width),
                                                    (.bottom, (1 - anchor.y) * rect.height), (.top, anchor.y * rect.height)]
        return distances.min { $0.1 < $1.1 }!.0
    }

    static func route(_ routing: ConnectorRouting, from start: End, to end: End, waypoints: [Point], obstacles: [Rect]) -> [Point] {
        switch routing {
        case .straight: return tidied([start.point] + waypoints + [end.point])
        case .curved: return curve(from: start, to: end, waypoints: waypoints)
        case .orthogonal:
            return waypoints.isEmpty ? orthogonal(from: start, to: end, obstacles: obstacles).points : orthogonal(from: start, to: end, through: waypoints)
        }
    }

    /// Without duplicate points, zero-length segments, and middle points on a straight line; always at least two points.
    static func tidied(_ points: [Point], tolerance: Double = 1e-6) -> [Point] {
        var result: [Point] = []
        for point in points {
            if let last = result.last, abs(last.x - point.x) <= tolerance, abs(last.y - point.y) <= tolerance { continue }
            while result.count > 1, isCollinear(result[result.count - 2], result[result.count - 1], point, tolerance) { result.removeLast() }
            if let last = result.last, abs(last.x - point.x) <= tolerance, abs(last.y - point.y) <= tolerance { continue }
            result.append(point)
        }
        if result.count == 1, let first = points.first, let last = points.last { return [first, last] }
        return result
    }

    /// Whether `b` is within `tolerance` of the line through `a` and `c`.
    static func isCollinear(_ a: Point, _ b: Point, _ c: Point, _ tolerance: Double) -> Bool {
        let length = hypot(c.x - a.x, c.y - a.y)
        // A line that turns straight back.
        guard length > tolerance else { return true }
        return abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / length <= tolerance
    }

    // MARK: Curved

    private static func curve(from start: End, to end: End, waypoints: [Point]) -> [Point] {
        var points = [start.point]
        for point in waypoints + [end.point] where hypot(point.x - points[points.count - 1].x, point.y - points[points.count - 1].y) > 1e-6 { points.append(point) }
        if points.count == 1 { points.append(end.point) }
        var result = [start.point]
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1]
            let length = hypot(b.x - a.x, b.y - a.y)
            func tangent(_ i: Int) -> Point {
                let d = points[i + 1] - points[i - 1], size = hypot(d.x, d.y)
                return size == 0 ? Point(x: 0, y: 0) : Point(x: d.x / size * length / 3, y: d.y / size * length / 3)
            }
            func leaving(_ side: ConnectorSide) -> Point {
                let reach = points.count == 2 ? min(max(length / 2, 30), length) : length / 3
                return Point(x: side.direction.x * reach, y: side.direction.y * reach)
            }
            result.append(a + (index == 0 ? leaving(start.side) : tangent(index)))
            result.append(index == points.count - 2 ? b + leaving(end.side) : b - tangent(index + 1))
            result.append(b)
        }
        return result
    }

    // MARK: Orthogonal, with waypoints

    private static func orthogonal(from start: End, to end: End, through waypoints: [Point]) -> [Point] {
        /// From an end to the waypoint next to it, the end's side first.
        func leg(_ from: End, to point: Point) -> [Point] {
            let d = from.side.direction, along = (point.x - from.point.x) * d.x + (point.y - from.point.y) * d.y
            var origin = from.point
            if along < 0 { origin = Point(x: origin.x + d.x * stub, y: origin.y + d.y * stub) }
            // Straight out and over; a waypoint behind the end is reached sideways from the stub.
            let sideways = along < 0 ? !from.side.isHorizontal : from.side.isHorizontal
            let corner = sideways ? Point(x: point.x, y: origin.y) : Point(x: origin.x, y: point.y)
            return [from.point, origin, corner, point]
        }
        var points = leg(start, to: waypoints[0])
        for waypoint in waypoints.dropFirst() {
            let last = points[points.count - 1]
            // Continues the way it came before turning.
            let path = tidied(points)
            let horizontal = path.count > 1 ? abs(path[path.count - 1].y - path[path.count - 2].y) < 1e-6 : true
            points.append(horizontal ? Point(x: waypoint.x, y: last.y) : Point(x: last.x, y: waypoint.y))
            points.append(waypoint)
        }
        points += leg(end, to: waypoints[waypoints.count - 1]).reversed()
        return tidied(points)
    }

    // MARK: Orthogonal, around layers

    /// `seen` is the area of every path tried: layers that do not reach into it cannot change the result.
    static func orthogonal(from start: End, to end: End, obstacles: [Rect]) -> (points: [Point], seen: Rect) {
        var seen = Rect.spanning(start.point, end.point)
        func look(_ points: [Point]) { seen = Rect.union([seen] + points.map { Rect(x: $0.x, y: $0.y, width: 0, height: 0) })! }
        var reach = stub
        // Between two sides that face each other closely, the stubs meet in the middle.
        let gap = facingGap(start, end)
        if let gap, gap < 2 * stub { reach = gap / 2 }
        func out(_ end: End) -> Point { Point(x: end.point.x + end.side.direction.x * reach, y: end.point.y + end.side.direction.y * reach) }
        let s = out(start), e = out(end)
        let targets = [start.rect, end.rect].compactMap { $0 }
        // Layers so close to an end that the clearance would shut it in are kept clear of only as they are.
        let around = obstacles.map { rect -> Rect in
            let grown = Rect(x: rect.x - clearance, y: rect.y - clearance, width: rect.width + 2 * clearance, height: rect.height + 2 * clearance)
            return [s, e, start.point, end.point].contains { strictlyInside($0, grown) } ? rect : grown
        }
        func full(_ middle: [Point]) -> [Point] { [start.point, s] + middle + [e, end.point] }

        var best: (points: [Point], cost: Double)?
        var plain: (points: [Point], cost: Double)?
        func consider(_ middles: [[Point]]) {
            for middle in middles {
                let points = full(middle)
                look(points)
                guard hasNoReversal(points) else { continue }
                let cost = self.cost(points) + (hits(points, targets) ? Self.crossingCost : 0)
                if plain == nil || cost < plain!.cost - 1e-6 { plain = (points, cost) }
                if cost < Self.crossingCost, best == nil || cost < best!.cost - 1e-6, !hits(points, around) { best = (points, cost) }
            }
        }
        consider(candidates(s, e, targets: targets, detours: false))
        // Paths around both targets, only when nothing simpler stays clear of them.
        if plain == nil || plain!.cost >= Self.crossingCost { consider(candidates(s, e, targets: targets, detours: true)) }
        let simplest = plain ?? (full([Point(x: e.x, y: s.y)]), Self.crossingCost)
        let elbow = tidied(simplest.points)
        // A blocked elbow, or only a long way around: search among the layers in the way.
        if let best, best.cost <= simplest.cost + 1e-6 { return (tidied(best.points), seen) }
        var blockers: [Rect] = []
        var path = simplest.points
        while true {
            let added = around.filter { rect in !blockers.contains(rect) && hits(path, [rect]) }
            if added.isEmpty {
                return (best.map { $0.cost <= cost(path) + 1e-6 ? tidied($0.points) : tidied(path) } ?? tidied(path), seen)
            }
            guard blockers.count + added.count <= maximumBlockers else { break }
            blockers += added
            guard let found = search(s, e, leaving: start.side, arriving: end.side, around: blockers + targets, margins: blockers, targets: targets, reach: reach) else { break }
            path = full(found)
            look(path)
        }
        return (best.map { tidied($0.points) } ?? elbow, seen)
    }

    /// The distance between two ends whose sides face each other; nil when they do not.
    private static func facingGap(_ a: End, _ b: End) -> Double? {
        let d = a.side.direction
        guard d.x == -b.side.direction.x, d.y == -b.side.direction.y else { return nil }
        let gap = (b.point.x - a.point.x) * d.x + (b.point.y - a.point.y) * d.y
        return gap >= 0 ? gap : nil
    }

    /// The corners between two stubs for the simple paths, through the middle and around the targets; with `detours`, for those
    /// with one bend more.
    private static func candidates(_ s: Point, _ e: Point, targets: [Rect], detours: Bool) -> [[Point]] {
        // Of equally good paths the first is taken: one that turns in the middle.
        var result: [[Point]] = []
        var xs = [(s.x + e.x) / 2], ys = [(s.y + e.y) / 2]
        let bounds = Rect.union(targets + [Rect.spanning(s, e)])!
        xs += [bounds.minX - stub, bounds.maxX + stub]
        ys += [bounds.minY - stub, bounds.maxY + stub]
        for rect in targets { xs += [rect.minX - stub, rect.maxX + stub]; ys += [rect.minY - stub, rect.maxY + stub] }
        if detours {
            for x in xs { for y in ys {
                result.append([Point(x: x, y: s.y), Point(x: x, y: y), Point(x: e.x, y: y)])
                result.append([Point(x: s.x, y: y), Point(x: x, y: y), Point(x: x, y: e.y)])
            } }
            return result
        }
        result.append([Point(x: xs[0], y: s.y), Point(x: xs[0], y: e.y)])
        result.append([Point(x: s.x, y: ys[0]), Point(x: e.x, y: ys[0])])
        result.append([Point(x: e.x, y: s.y)])
        result.append([Point(x: s.x, y: e.y)])
        result += xs.map { [Point(x: $0, y: s.y), Point(x: $0, y: e.y)] }
        result += ys.map { [Point(x: s.x, y: $0), Point(x: e.x, y: $0)] }
        return result
    }

    private static func cost(_ points: [Point]) -> Double {
        let path = tidied(points)
        var length = 0.0
        for index in 1..<path.count { length += abs(path[index].x - path[index - 1].x) + abs(path[index].y - path[index - 1].y) }
        return length + bendCost * Double(path.count - 2)
    }

    private static func hasNoReversal(_ points: [Point]) -> Bool {
        var directions: [Point] = []
        for index in 1..<points.count {
            let d = points[index] - points[index - 1]
            guard abs(d.x) > 1e-6 || abs(d.y) > 1e-6 else { continue }
            let next = Point(x: abs(d.x) <= 1e-6 ? 0 : d.x > 0 ? 1 : -1, y: abs(d.y) <= 1e-6 ? 0 : d.y > 0 ? 1 : -1)
            if let last = directions.last, next.x == -last.x, next.y == -last.y { return false }
            directions.append(next)
        }
        return true
    }

    private static func strictlyInside(_ p: Point, _ rect: Rect) -> Bool {
        p.x > rect.minX + 1e-6 && p.x < rect.maxX - 1e-6 && p.y > rect.minY + 1e-6 && p.y < rect.maxY - 1e-6
    }

    /// Whether an orthogonal path passes through the inside of any rectangle.
    static func hits(_ points: [Point], _ rects: [Rect]) -> Bool {
        for index in 1..<points.count where hits(points[index - 1], points[index], rects) { return true }
        return false
    }

    private static func hits(_ a: Point, _ b: Point, _ rects: [Rect]) -> Bool {
        let left = min(a.x, b.x), right = max(a.x, b.x), top = min(a.y, b.y), bottom = max(a.y, b.y)
        for rect in rects where right > rect.minX + 1e-6 && left < rect.maxX - 1e-6 && bottom > rect.minY + 1e-6 && top < rect.maxY - 1e-6 { return true }
        return false
    }

    /// A* over the grid of lines along the rectangles in the way; nil when there is no way through.
    private static func search(_ s: Point, _ e: Point, leaving: ConnectorSide, arriving: ConnectorSide, around: [Rect], margins: [Rect],
                               targets: [Rect], reach: Double) -> [Point]? {
        func sorted(_ values: [Double]) -> [Double] {
            var result: [Double] = []
            for value in values.sorted() where result.isEmpty || value - result[result.count - 1] > 1e-6 { result.append(value) }
            return result
        }
        let xs = sorted([s.x, e.x, (s.x + e.x) / 2] + margins.flatMap { [$0.minX, $0.maxX] } + targets.flatMap { [$0.minX - stub, $0.maxX + stub] })
        let ys = sorted([s.y, e.y, (s.y + e.y) / 2] + margins.flatMap { [$0.minY, $0.maxY] } + targets.flatMap { [$0.minY - stub, $0.maxY + stub] })
        guard let sx = xs.firstIndex(where: { abs($0 - s.x) <= 1e-6 }), let sy = ys.firstIndex(where: { abs($0 - s.y) <= 1e-6 }),
              let ex = xs.firstIndex(where: { abs($0 - e.x) <= 1e-6 }), let ey = ys.firstIndex(where: { abs($0 - e.y) <= 1e-6 }) else { return nil }
        // Directions 0 right, 1 down, 2 left, 3 up.
        let steps = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        func direction(_ side: ConnectorSide) -> Int { [.right: 0, .bottom: 1, .left: 2, .top: 3][side]! }
        let first = direction(leaving)
        // The line reaches the end's stub and runs back along it.
        let last = (direction(arriving) + 2) % 4
        let columns = xs.count
        func state(_ x: Int, _ y: Int, _ d: Int) -> Int { (y * columns + x) * 4 + d }
        var costs = [Double](repeating: .infinity, count: xs.count * ys.count * 4)
        var previous = [Int](repeating: -1, count: costs.count)
        var open = Heap()
        func estimate(_ x: Int, _ y: Int) -> Double { abs(xs[x] - e.x) + abs(ys[y] - e.y) }
        costs[state(sx, sy, first)] = 0
        open.push(estimate(sx, sy), state(sx, sy, first))
        var goal: (cost: Double, state: Int)?
        while let (priority, current) = open.pop() {
            if let goal, priority >= goal.cost - 1e-9 { break }
            let d = current % 4, x = current / 4 % columns, y = current / 4 / columns
            let spent = costs[current]
            if priority > spent + estimate(x, y) + 1e-6 { continue }
            if x == ex, y == ey, (d + 2) % 4 != last {
                let total = spent + (d == last ? 0 : bendCost)
                if goal == nil || total < goal!.cost - 1e-9 { goal = (total, current) }
            }
            for next in 0..<4 where (next + 2) % 4 != d {
                let nx = x + steps[next].0, ny = y + steps[next].1
                guard nx >= 0, ny >= 0, nx < columns, ny < ys.count else { continue }
                let a = Point(x: xs[x], y: ys[y]), b = Point(x: xs[nx], y: ys[ny])
                if hits(a, b, around) { continue }
                let total = spent + abs(b.x - a.x) + abs(b.y - a.y) + (next == d ? 0 : bendCost)
                let key = state(nx, ny, next)
                if total < costs[key] - 1e-9 {
                    costs[key] = total
                    previous[key] = current
                    open.push(total + estimate(nx, ny), key)
                }
            }
        }
        guard let goal else { return nil }
        var points: [Point] = []
        var current = goal.state
        while current >= 0 {
            points.append(Point(x: xs[current / 4 % columns], y: ys[current / 4 / columns]))
            current = previous[current]
        }
        return points.reversed()
    }

    /// A binary heap; equal priorities come out in the order they went in, so a search always takes the same path.
    private struct Heap {
        private var items: [(priority: Double, order: Int, state: Int)] = []
        private var count = 0

        private func before(_ a: Int, _ b: Int) -> Bool {
            items[a].priority != items[b].priority ? items[a].priority < items[b].priority : items[a].order < items[b].order
        }

        mutating func push(_ priority: Double, _ state: Int) {
            items.append((priority, count, state))
            count += 1
            var child = items.count - 1
            while child > 0, before(child, (child - 1) / 2) { items.swapAt(child, (child - 1) / 2); child = (child - 1) / 2 }
        }

        mutating func pop() -> (Double, Int)? {
            guard let top = items.first else { return nil }
            items[0] = items[items.count - 1]
            items.removeLast()
            var parent = 0
            while true {
                var least = parent
                for child in [2 * parent + 1, 2 * parent + 2] where child < items.count && before(child, least) { least = child }
                if least == parent { break }
                items.swapAt(least, parent)
                parent = least
            }
            return (top.priority, top.state)
        }
    }
}
