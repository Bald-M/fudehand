import Foundation

public struct Point: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public static func + (a: Point, b: Point) -> Point { Point(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: Point, b: Point) -> Point { Point(x: a.x - b.x, y: a.y - b.y) }
}

public struct Viewport: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var scale: Double
    public init(x: Double = 0, y: Double = 0, scale: Double = 1) {
        self.x = x; self.y = y; self.scale = scale
    }
}

public struct Size: Equatable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
}

public struct Rect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var midX: Double { x + width / 2 }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midY: Double { y + height / 2 }

    /// Strict overlap: rectangles that only touch along an edge do not intersect.
    public func intersects(_ other: Rect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    /// Inclusive of the boundary.
    public func contains(_ point: Point) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func offsetBy(_ d: Point) -> Rect {
        Rect(x: x + d.x, y: y + d.y, width: width, height: height)
    }

    /// The overlap of two rectangles; an empty rectangle (zero width or height) at the nearest point when they do not overlap.
    public func clamped(_ other: Rect) -> Rect {
        let left = max(minX, other.minX), top = max(minY, other.minY)
        return Rect(x: left, y: top, width: max(0, min(maxX, other.maxX) - left), height: max(0, min(maxY, other.maxY) - top))
    }

    public static func union(_ rects: [Rect]) -> Rect? {
        guard let first = rects.first else { return nil }
        let left = rects.reduce(first.minX) { min($0, $1.minX) }
        let top = rects.reduce(first.minY) { min($0, $1.minY) }
        let right = rects.reduce(first.maxX) { max($0, $1.maxX) }
        let bottom = rects.reduce(first.maxY) { max($0, $1.maxY) }
        return Rect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Normalized rectangle spanned by two corner points.
    public static func spanning(_ a: Point, _ b: Point) -> Rect {
        Rect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

public enum CanvasGeometry {
    public static let minScale = 0.05
    public static let maxScale: Double = 4
    public static let headerHeight = 44.0
    /// Points per notch for a line-based mouse wheel (one CSS line, as browsers scroll).
    public static let wheelLineHeight = 16.0

    public static func wheelDelta(_ delta: Point, precise: Bool) -> Point {
        precise ? delta : Point(x: delta.x * wheelLineHeight, y: delta.y * wheelLineHeight)
    }

    /// ⌘ / ⌃ + wheel: a positive `scrollingDeltaY` (a mouse wheel rolled up) zooms in, a negative one zooms out.
    /// `isDirectionInvertedFromDevice` is deliberately ignored: it reports true for mouse wheels whose
    /// deltas are not inverted, which flipped the direction (#30).
    public static func wheelZoomScale(_ scale: Double, deltaY: Double) -> Double {
        scale * exp(deltaY * 0.01)
    }

    public static func screenToWorld(_ point: Point, viewport: Viewport) -> Point {
        Point(x: (point.x - viewport.x) / viewport.scale, y: (point.y - viewport.y) / viewport.scale)
    }

    public static func zoomAt(_ viewport: Viewport, point: Point, scale: Double) -> Viewport {
        let next = min(maxScale, max(minScale, scale))
        let world = screenToWorld(point, viewport: viewport)
        return Viewport(x: point.x - world.x * next, y: point.y - world.y * next, scale: next)
    }

    public static func moveFrame(_ start: Point, screenDelta: Point, scale: Double) -> Point {
        Point(x: start.x + screenDelta.x / scale, y: start.y + screenDelta.y / scale)
    }

    public static func fitRects(_ rects: [Rect], size: Size, padding: Double = 64) -> Viewport {
        guard !rects.isEmpty, size.width > 0, size.height > 0 else { return Viewport() }
        let left = rects.map(\.x).min()!
        let top = rects.map(\.y).min()!
        let right = rects.map { $0.x + $0.width }.max()!
        let bottom = rects.map { $0.y + $0.height }.max()!
        let requested = min(max(1, size.width - padding * 2) / max(1, right - left),
                            max(1, size.height - padding * 2) / max(1, bottom - top))
        let scale = min(1, max(minScale, min(maxScale, requested)))
        return Viewport(x: (size.width - (right - left) * scale) / 2 - left * scale,
                        y: (size.height - (bottom - top) * scale) / 2 - top * scale, scale: scale)
    }
}
