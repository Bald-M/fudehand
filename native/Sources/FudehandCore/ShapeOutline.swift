import CoreGraphics
import Foundation

/// The paths that draw a shape, computed from its size. Filled area and drawn lines differ where a shape has inner lines (a
/// database's lid) or open sides (an annotation's bracket).
public struct ShapeOutline {
    /// The area the fill covers and effects follow.
    public var fill: CGPath
    /// The lines the stroke draws.
    public var stroke: CGPath
    /// Where the text is centered, in the layer's coordinates before any rotation.
    public var textArea: Rect
    /// Degrees clockwise the text is turned about the middle of `textArea` (about the layer's center for the shape's own rotation).
    public var textAngle: Double
    /// Whether the text runs along the height of `textArea` (a horizontal swimlane's title).
    public var textSideways = false
}

extension DesignShape {
    /// The outline in a layer of this size, shrunk by `inset` on every side (grown when negative) and turned by `rotation`
    /// about the layer's center. `textArea` is not turned: the text is laid out in it and then turned about the layer's center.
    public func outline(width: Double, height: Double, inset: Double = 0) -> ShapeOutline {
        var outline = kind.outline(in: Rect(x: inset, y: inset, width: width - 2 * inset, height: height - 2 * inset))
        guard rotation != 0 else { return outline }
        var turn = CGAffineTransform(translationX: width / 2, y: height / 2).rotated(by: rotation * .pi / 180)
            .translatedBy(x: -width / 2, y: -height / 2)
        outline.fill = outline.fill.copy(using: &turn) ?? outline.fill
        outline.stroke = outline.stroke.copy(using: &turn) ?? outline.stroke
        outline.textAngle += rotation
        return outline
    }
}

extension DesignNode {
    /// Where the line from the middle of the layer's rectangle toward a side last crosses the shape drawn in it, in the layer's
    /// own coordinates: where a connector meets that side. The middle of the side for layers that are not shapes.
    func outlinePoint(_ side: ConnectorSide) -> Point {
        let rect = Rect(x: 0, y: 0, width: width, height: height)
        guard let shape else { return ConnectorRouter.middle(of: side, of: rect) }
        let outline = shape.outline(width: width, height: height).fill.flattened(threshold: 0.1)
        let d = side.direction
        /// How far a point is toward the side, and how far off the line.
        func along(_ p: CGPoint) -> Double { (p.x - rect.midX) * d.x + (p.y - rect.midY) * d.y }
        func across(_ p: CGPoint) -> Double { (p.y - rect.midY) * d.x - (p.x - rect.midX) * d.y }
        var reach: Double?
        func cross(_ a: CGPoint, _ b: CGPoint) {
            let s = across(a), t = across(b)
            guard s * t <= 0 else { return }
            let hit = s == t ? max(along(a), along(b)) : along(a) + (along(b) - along(a)) * s / (s - t)
            reach = max(reach ?? hit, hit)
        }
        var start = CGPoint.zero, last = CGPoint.zero
        outline.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint: start = element.points[0]; last = start
            case .closeSubpath: cross(last, start); last = start
            default: cross(last, element.points[0]); last = element.points[0]
            }
        }
        guard let reach else { return ConnectorRouter.middle(of: side, of: rect) }
        return Point(x: rect.midX + d.x * reach, y: rect.midY + d.y * reach)
    }

    /// The rectangle, in the layer's own coordinates, that its drawing fills: its box, or for a rotated shape the box around it.
    var outlineBounds: Rect {
        guard let shape, shape.rotation != 0 else { return Rect(x: 0, y: 0, width: width, height: height) }
        let box = shape.outline(width: width, height: height).fill.boundingBoxOfPath
        return box.isNull ? Rect(x: 0, y: 0, width: width, height: height) : Rect(x: box.minX, y: box.minY, width: box.width, height: box.height)
    }

    /// Whether a point in the layer's own coordinates is inside its rectangle, turned with the shape for a rotated shape layer.
    func covers(_ point: Point) -> Bool {
        var point = point
        if let rotation = shape?.rotation, rotation != 0 {
            let angle = -rotation * .pi / 180, dx = point.x - width / 2, dy = point.y - height / 2
            point = Point(x: width / 2 + dx * cos(angle) - dy * sin(angle), y: height / 2 + dx * sin(angle) + dy * cos(angle))
        }
        return Rect(x: 0, y: 0, width: width, height: height).contains(point)
    }
}

extension ShapeKind {
    /// The outline that fills `rect`; empty when it has no area.
    public func outline(in rect: Rect) -> ShapeOutline {
        let w = rect.width, h = rect.height
        guard w > 0, h > 0 else {
            return ShapeOutline(fill: CGMutablePath(), stroke: CGMutablePath(), textArea: Rect(x: rect.x, y: rect.y, width: 0, height: 0), textAngle: 0)
        }
        var pen = ShapePen(width: w, height: h)
        pen.draw(self)
        var shift = CGAffineTransform(translationX: rect.x, y: rect.y)
        let fill = pen.fill.copy(using: &shift) ?? pen.fill
        let stroke = pen.stroke.copy(using: &shift) ?? pen.stroke
        let text = pen.text
        return ShapeOutline(fill: fill, stroke: stroke, textArea: Rect(x: rect.x + text.x, y: rect.y + text.y, width: text.width, height: text.height),
                            textAngle: self == .swimlaneHorizontal ? -90 : 0, textSideways: self == .swimlaneHorizontal)
    }
}

/// Draws a shape into a box whose top-left corner is the origin.
private struct ShapePen {
    let w: Double, h: Double
    var fill: CGPath = CGMutablePath()
    var stroke: CGPath = CGMutablePath()
    var text: Rect

    init(width: Double, height: Double) {
        w = width; h = height
        text = Rect(x: 0, y: 0, width: width, height: height)
    }

    private var box: CGRect { CGRect(x: 0, y: 0, width: w, height: h) }
    private var short: Double { min(w, h) }
    /// How long a Bézier handle approximates a quarter of an ellipse of radius 1.
    private static let round = 0.5522847498

    mutating func draw(_ kind: ShapeKind) {
        pad(min(8, short * 0.1))
        switch kind {
        case .process, .rectangleContainer:
            closed(CGPath(rect: box, transform: nil))
        case .decision, .diamond:
            polygon([(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)])
            area(0.2, 0.25, 0.8, 0.75)
        case .terminator, .pillContainer:
            rounded(short / 2)
            pad(min(short / 4, 16))
        case .predefinedProcess:
            let bar = min(w * 0.1, 16)
            closed(CGPath(rect: box, transform: nil))
            lines([[(bar, 0), (bar, h)], [(w - bar, 0), (w - bar, h)]])
            text = Rect(x: bar, y: text.y, width: w - 2 * bar, height: text.height)
        case .document:
            closed(page(box))
            text.height = max(0, h * 0.75 - text.y)
        case .multiDocument:
            let step = short * 0.08
            let front = page(CGRect(x: 0, y: 2 * step, width: w - 2 * step, height: h - 2 * step))
            let middle = page(CGRect(x: step, y: step, width: w - 2 * step, height: h - 2 * step))
            let back = page(CGRect(x: 2 * step, y: 0, width: w - 2 * step, height: h - 2 * step))
            fill = back.union(middle).union(front)
            let drawn = CGMutablePath()
            drawn.addPath(back.lineSubtracting(middle.union(front)))
            drawn.addPath(middle.lineSubtracting(front))
            drawn.addPath(front)
            stroke = drawn
            text = Rect(x: text.x, y: 2 * step + text.y, width: max(0, w - 2 * step - 2 * text.x), height: max(0, (h - 2 * step) * 0.75 - text.y))
        case .manualInput:
            polygon([(0, 0.25), (1, 0), (1, 1), (0, 1)])
            area(0.05, 0.25, 0.95, 1)
        case .preparation, .hexagon:
            let side = kind == .hexagon ? w * 0.25 : min(w * 0.2, h / 2)
            polygon([(side / w, 0), (1 - side / w, 0), (1, 0.5), (1 - side / w, 1), (side / w, 1), (0, 0.5)])
            area(side / w, 0.1, 1 - side / w, 0.9)
        case .data:
            let side = min(0.2, h * 0.5 / w)
            polygon([(side, 0), (1, 0), (1 - side, 1), (0, 1)])
            area(side, 0.05, 1 - side, 0.95)
        case .database:
            let lid = min(h * 0.12, w * 0.25)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: lid))
            arcOver(path, from: 0, to: w, y: lid, by: -lid)
            path.addLine(to: CGPoint(x: w, y: h - lid))
            arcOver(path, from: w, to: 0, y: h - lid, by: lid)
            path.closeSubpath()
            closed(path)
            let front = CGMutablePath()
            front.move(to: CGPoint(x: 0, y: lid))
            arcOver(front, from: 0, to: w, y: lid, by: lid)
            extra(front)
            text = Rect(x: text.x, y: 2 * lid, width: text.width, height: max(0, h - 3 * lid))
        case .storedData:
            let side = min(w * 0.15, h * 0.3)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: side, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
            arcBeside(path, from: 0, to: h, x: w, by: -side)
            path.addLine(to: CGPoint(x: side, y: h))
            arcBeside(path, from: h, to: 0, x: side, by: -side)
            path.closeSubpath()
            closed(path)
            text = Rect(x: side, y: text.y, width: max(0, w - 2 * side), height: text.height)
        case .internalStorage:
            let bar = min(short * 0.15, 16)
            closed(CGPath(rect: box, transform: nil))
            lines([[(bar, 0), (bar, h)], [(0, bar), (w, bar)]])
            text = Rect(x: bar, y: bar, width: w - bar, height: h - bar)
        case .delay:
            let side = min(w / 2, h / 2)
            let path = CGMutablePath()
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: w - side, y: 0))
            arcBeside(path, from: 0, to: h, x: w - side, by: side)
            path.addLine(to: CGPoint(x: 0, y: h))
            path.closeSubpath()
            closed(path)
            text.width = max(0, w - side * 0.4 - text.x)
        case .display:
            let side = min(w * 0.2, h / 2)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: h / 2))
            path.addLine(to: CGPoint(x: side, y: 0))
            path.addLine(to: CGPoint(x: w - side, y: 0))
            arcBeside(path, from: 0, to: h, x: w - side, by: side)
            path.addLine(to: CGPoint(x: side, y: h))
            path.closeSubpath()
            closed(path)
            text = Rect(x: side, y: text.y, width: max(0, w - side * 1.5), height: text.height)
        case .manualOperation:
            let side = min(0.2, h * 0.5 / w)
            polygon([(0, 0), (1, 0), (1 - side, 1), (side, 1)])
            area(side, 0.05, 1 - side, 0.95)
        case .merge:
            polygon([(0, 0), (1, 0), (0.5, 1)])
            area(0.25, 0.05, 0.75, 0.5)
        case .connector, .ellipseContainer:
            closed(CGPath(ellipseIn: box, transform: nil))
            area(0.15, 0.15, 0.85, 0.85)
        case .summingJunction:
            closed(CGPath(ellipseIn: box, transform: nil))
            let a = (1 - 0.5.squareRoot()) / 2
            lines([[(a * w, a * h), (w - a * w, h - a * h)], [(w - a * w, a * h), (a * w, h - a * h)]])
            area(0.15, 0.15, 0.85, 0.85)
        case .or:
            closed(CGPath(ellipseIn: box, transform: nil))
            lines([[(0, h / 2), (w, h / 2)], [(w / 2, 0), (w / 2, h)]])
            area(0.15, 0.15, 0.85, 0.85)
        case .offPageConnector:
            let tip = 1 - min(0.4, w * 0.5 / h)
            polygon([(0, 0), (1, 0), (1, tip), (0.5, 1), (0, tip)])
            area(0.05, 0.05, 0.95, tip)
        case .annotationLeft, .annotationRight:
            let arm = min(w * 0.2, 16)
            let (far, near) = kind == .annotationLeft ? (0, arm) : (w, w - arm)
            open([[(near, 0), (far, 0), (far, h), (near, h)]])
            text = Rect(x: text.x + (kind == .annotationLeft ? arm / 4 : 0), y: text.y, width: max(0, text.width - arm / 4), height: text.height)
        case .swimlaneHorizontal:
            closed(CGPath(rect: box, transform: nil))
            let header = headerSize(w)
            lines([[(header, 0), (header, h)]])
            text = Rect(x: 0, y: 0, width: header, height: h)
        case .swimlaneVertical:
            closed(CGPath(rect: box, transform: nil))
            lines([[(0, headerSize(h)), (w, headerSize(h))]])
        case .titledContainer:
            rounded(min(8, short / 4))
            lines([[(0, headerSize(h)), (w, headerSize(h))]])
        case .roundedContainer:
            rounded(min(16, short / 4))
        case .braces:
            let arm = min(w * 0.1, h * 0.25, 20)
            let drawn = CGMutablePath()
            for (edge, sign) in [(0.0, 1.0), (w, -1.0)] {
                // From the top, along the side, out to the point in the middle, and back; mirrored on the right.
                let end = edge + sign * arm, side = edge + sign * arm / 2, bend = min(arm / 2, h / 4)
                drawn.move(to: CGPoint(x: end, y: 0))
                drawn.addQuadCurve(to: CGPoint(x: side, y: bend), control: CGPoint(x: side, y: 0))
                drawn.addLine(to: CGPoint(x: side, y: h / 2 - bend))
                drawn.addQuadCurve(to: CGPoint(x: edge, y: h / 2), control: CGPoint(x: side, y: h / 2))
                drawn.addQuadCurve(to: CGPoint(x: side, y: h / 2 + bend), control: CGPoint(x: side, y: h / 2))
                drawn.addLine(to: CGPoint(x: side, y: h - bend))
                drawn.addQuadCurve(to: CGPoint(x: end, y: h), control: CGPoint(x: side, y: h))
            }
            fill = CGPath(rect: box, transform: nil)
            stroke = drawn
        case .brackets:
            let arm = min(w * 0.1, 16)
            open([[(arm, 0), (0, 0), (0, h), (arm, h)], [(w - arm, 0), (w, 0), (w, h), (w - arm, h)]])
        case .openContainer:
            open([[(0, 0), (0, h), (w, h), (w, 0)]])
        case .triangle:
            polygon([(0.5, 0), (1, 1), (0, 1)])
            area(0.25, 0.5, 0.75, 0.95)
        case .rightTriangle:
            polygon([(0, 0), (1, 1), (0, 1)])
            area(0.05, 0.5, 0.5, 0.95)
        case .pentagon:
            regular(5)
            area(0.2, 0.25, 0.8, 0.95)
        case .octagon:
            let a = 1 - 0.5.squareRoot()
            polygon([(a, 0), (1 - a, 0), (1, a), (1, 1 - a), (1 - a, 1), (a, 1), (0, 1 - a), (0, a)])
        case .cross:
            let a = 1.0 / 3, b = 2.0 / 3
            polygon([(a, 0), (b, 0), (b, a), (1, a), (1, b), (b, b), (b, 1), (a, 1), (a, b), (0, b), (0, a), (a, a)])
            area(0.05, a, 0.95, b)
        case .cloud:
            cloud()
            area(0.15, 0.2, 0.85, 0.8)
        case .star:
            regular(5, innerRadius: 0.382)
            area(0.3, 0.38, 0.7, 0.72)
        case .arrowRight: arrow(vertical: false, flipped: false)
        case .arrowLeft: arrow(vertical: false, flipped: true)
        case .arrowDown: arrow(vertical: true, flipped: false)
        case .arrowUp: arrow(vertical: true, flipped: true)
        case .arrowLeftRight: doubleArrow(vertical: false)
        case .arrowUpDown: doubleArrow(vertical: true)
        case .chevron:
            let notch = min(w / 3, h / 2)
            polygon([(0, 0), (1 - notch / w, 0), (1, 0.5), (1 - notch / w, 1), (0, 1), (notch / w, 0.5)])
            area(notch / w, 0.05, 1 - notch / w, 0.95)
        }
        if kind.isContainer, kind != .swimlaneHorizontal {
            let top = kind == .ellipseContainer ? h * 0.06 : 0
            let side = kind == .ellipseContainer ? w * 0.25 : text.x
            text = Rect(x: side, y: top, width: max(0, w - 2 * side), height: headerSize(h))
        }
    }

    /// How deep a container's header is along a side of this length.
    private func headerSize(_ length: Double) -> Double { min(32, length / 4) }

    private mutating func pad(_ inset: Double) {
        text = Rect(x: inset, y: min(inset, 4), width: max(0, w - 2 * inset), height: max(0, h - 2 * min(inset, 4)))
    }

    /// The text area from fractions of the box.
    private mutating func area(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) {
        text = Rect(x: x0 * w, y: y0 * h, width: max(0, x1 - x0) * w, height: max(0, y1 - y0) * h)
    }

    /// An area stroked along its whole edge.
    private mutating func closed(_ path: CGPath) { fill = path; stroke = path }

    /// The whole box filled, and only these lines drawn.
    private mutating func open(_ paths: [[(Double, Double)]]) {
        fill = CGPath(rect: box, transform: nil)
        lines(paths)
    }

    /// Lines drawn on top of the stroke.
    private mutating func lines(_ paths: [[(Double, Double)]]) {
        let path = CGMutablePath()
        for points in paths { path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }) }
        extra(path)
    }

    private mutating func extra(_ path: CGPath) {
        let all = CGMutablePath()
        all.addPath(stroke)
        all.addPath(path)
        stroke = all
    }

    private mutating func rounded(_ radius: Double) {
        closed(CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil))
    }

    /// A polygon from fractions of the box.
    private mutating func polygon(_ points: [(Double, Double)]) {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0 * w, y: $0.1 * h) })
        path.closeSubpath()
        closed(path)
    }

    /// A regular polygon pointing up, or a star when `innerRadius` is given, stretched to fill the box.
    private mutating func regular(_ count: Int, innerRadius: Double? = nil) {
        let path = CGMutablePath()
        let steps = innerRadius == nil ? count : count * 2
        path.addLines(between: (0..<steps).map { step in
            let radius = step % 2 == 1 ? innerRadius ?? 1 : 1
            let angle = Double(step) / Double(steps) * 2 * .pi - .pi / 2
            return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
        })
        path.closeSubpath()
        stretched(path)
    }

    /// Eight bumps around an ellipse, stretched to fill the box.
    private mutating func cloud() {
        let path = CGMutablePath()
        let count = 8
        func point(_ step: Double, _ radius: Double) -> CGPoint {
            let angle = step / Double(count) * 2 * .pi
            return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
        }
        path.move(to: point(0, 1))
        for step in 0..<count {
            path.addCurve(to: point(Double(step + 1), 1), control1: point(Double(step) + 0.1, 1.5), control2: point(Double(step) + 0.9, 1.5))
        }
        path.closeSubpath()
        stretched(path)
    }

    private mutating func stretched(_ path: CGPath) {
        let bounds = path.boundingBoxOfPath
        var transform = CGAffineTransform(scaleX: w / bounds.width, y: h / bounds.height).translatedBy(x: -bounds.minX, y: -bounds.minY)
        closed(path.copy(using: &transform) ?? path)
    }

    /// A page with a wavy bottom edge.
    private func page(_ r: CGRect) -> CGPath {
        let wave = r.height * 0.1
        let path = CGMutablePath()
        path.move(to: CGPoint(x: r.minX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - wave))
        path.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY - wave), control: CGPoint(x: r.minX + r.width * 0.75, y: r.maxY - 3 * wave))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - wave), control: CGPoint(x: r.minX + r.width * 0.25, y: r.maxY + wave))
        path.closeSubpath()
        return path
    }

    private mutating func arrow(vertical: Bool, flipped: Bool) {
        let length = vertical ? h : w, thick = vertical ? w : h
        let neck = 1 - min(length * 0.5, thick * 0.6) / length
        place([(0, 0.25), (neck, 0.25), (neck, 0), (1, 0.5), (neck, 1), (neck, 0.75), (0, 0.75)], vertical: vertical, flipped: flipped)
        if vertical { area(0.25, 0.05, 0.75, 0.95) } else { area(0.05, 0.25, 0.95, 0.75) }
    }

    private mutating func doubleArrow(vertical: Bool) {
        let length = vertical ? h : w, thick = vertical ? w : h
        let neck = min(length * 0.35, thick * 0.6) / length
        place([(0, 0.5), (neck, 0), (neck, 0.25), (1 - neck, 0.25), (1 - neck, 0), (1, 0.5), (1 - neck, 1), (1 - neck, 0.75), (neck, 0.75), (neck, 1)],
              vertical: vertical, flipped: false)
        if vertical { area(0.25, 0.1, 0.75, 0.9) } else { area(0.1, 0.25, 0.9, 0.75) }
    }

    /// A polygon given along an axis: (how far along, how far across), pointing right, or down when vertical.
    private mutating func place(_ points: [(Double, Double)], vertical: Bool, flipped: Bool) {
        polygon(points.map { along, across in
            let along = flipped ? 1 - along : along
            return vertical ? (across, along) : (along, across)
        })
    }

    /// Half an ellipse from `x0` to `x1` at height `y`, reaching `by` past it vertically.
    private func arcOver(_ path: CGMutablePath, from x0: Double, to x1: Double, y: Double, by: Double) {
        let mid = (x0 + x1) / 2, k = Self.round, half = (x1 - x0) / 2
        path.addCurve(to: CGPoint(x: mid, y: y + by), control1: CGPoint(x: x0, y: y + by * k), control2: CGPoint(x: mid - half * k, y: y + by))
        path.addCurve(to: CGPoint(x: x1, y: y), control1: CGPoint(x: mid + half * k, y: y + by), control2: CGPoint(x: x1, y: y + by * k))
    }

    /// Half an ellipse from `y0` to `y1` at `x`, reaching `by` past it horizontally.
    private func arcBeside(_ path: CGMutablePath, from y0: Double, to y1: Double, x: Double, by: Double) {
        let mid = (y0 + y1) / 2, k = Self.round, half = (y1 - y0) / 2
        path.addCurve(to: CGPoint(x: x + by, y: mid), control1: CGPoint(x: x + by * k, y: y0), control2: CGPoint(x: x + by, y: mid - half * k))
        path.addCurve(to: CGPoint(x: x, y: y1), control1: CGPoint(x: x + by, y: mid + half * k), control2: CGPoint(x: x + by * k, y: y1))
    }
}
