import AppKit
import FudehandCore

/// Screen-space decorations drawn above the layers: frame layout guides, hover, selection box, resize handles, top-level frame
/// names, marquee selection, snapping guides, annotation markers, and (Prototype tab) interaction lines. Never receives pointer input (the canvas hit-tests markers
/// with `markerRect`), and layout guides never appear in snapshots or playback.
final class CanvasOverlay: NSView {
    override var isFlipped: Bool { true }
    private let hoverLayer = CAShapeLayer()
    private let selectionLayer = CAShapeLayer()
    /// The chosen field row of an entity table.
    private let fieldRowLayer = CAShapeLayer()
    private let handleLayer = CAShapeLayer()
    private let marqueeLayer = CAShapeLayer()
    private let guideLayer = CAShapeLayer()
    /// The handles of a selected connector: filled circles for its ends and waypoints, smaller hollow ones where bends are pulled from.
    private let connectorHandleLayer = CAShapeLayer()
    private let bendHandleLayer = CAShapeLayer()
    private let connectionPointLayer = CAShapeLayer()
    /// Interaction lines: those standing out and those faded, each with the dots they leave from and the arrows they end in;
    /// the line being dragged; the handle new lines are dragged out of; and the marks of interactions whose frame was deleted.
    private let interactionLineLayer = CAShapeLayer()
    private let interactionTipLayer = CAShapeLayer()
    private let fadedInteractionLineLayer = CAShapeLayer()
    private let fadedInteractionTipLayer = CAShapeLayer()
    private let interactionHandleLayer = CAShapeLayer()
    private let missingInteractionLayer = CAShapeLayer()
    private let labelHost = CALayer()
    private let layoutGuideHost = CALayer()
    /// One shape per drawn layout guide, reused across renders; the first `layoutGuideCount` are in use.
    private var layoutGuideLayers: [CAShapeLayer] = []
    private var layoutGuideCount = 0
    /// A grid whose lines would sit closer than this many screen points is not drawn, so zooming out does not fill the frame.
    static let minimumGridSpacing = 4.0
    private var labels: [String: CATextLayer] = [:]
    private let markerHost = CALayer()
    private var markers: [String: AnnotationMarkerLayer] = [:]
    static let markerSize = 24.0
    /// The id the marker of an annotation being written, not yet added, is drawn under.
    static let draftMarker = "#draft"
    static let handleSize = 7.0
    static let handleHitRadius = 6.0
    static let connectionPointRadius = 4.0
    static let labelHeight = 16.0
    static let labelFont = NSFont.systemFont(ofSize: 11, weight: .medium)
    /// How far the interaction handle's center sits right of the selected layer's right edge, and its radius (screen points);
    /// its click target is 16 × 16 or more.
    static let interactionHandleOffset = 14.0
    static let interactionHandleRadius = 6.0

    /// What the Prototype tab adds to the overlay, in canvas coordinates.
    struct Interactions {
        var lines: [InteractionLine] = []
        var fadedLines: [InteractionLine] = []
        /// The marks of interactions whose destination frame is gone: beside their layers' right edges, the nth mark of a layer
        /// the nth past where its interaction handle goes.
        var missing: [(point: Point, order: Int)] = []
        /// The rectangle of the layer that shows the interaction handle.
        var handle: Rect?
        /// The line being dragged, from its start to the pointer.
        var preview: (start: Point, end: Point)?
    }

    /// The screen rectangle of the interaction handle beside a layer's rectangle.
    static func interactionHandleRect(of rect: Rect, viewport: Viewport) -> NSRect {
        let screen = screenRect(rect, viewport: viewport)
        let size = max(2 * interactionHandleRadius, 16)
        return NSRect(x: screen.maxX + interactionHandleOffset - size / 2, y: screen.midY - size / 2, width: size, height: size)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        hoverLayer.lineWidth = 1
        selectionLayer.lineWidth = 1.5
        handleLayer.lineWidth = 1
        marqueeLayer.lineWidth = 1
        guideLayer.lineWidth = 1
        for shape in [connectorHandleLayer, bendHandleLayer, connectionPointLayer] { shape.lineWidth = 1 }
        for shape in [interactionLineLayer, fadedInteractionLineLayer, missingInteractionLayer] { shape.lineWidth = 1.5 }
        interactionHandleLayer.lineWidth = 1.5
        for shape in [fadedInteractionLineLayer, fadedInteractionTipLayer, interactionLineLayer, interactionTipLayer, missingInteractionLayer,
                      hoverLayer, fieldRowLayer, selectionLayer, connectionPointLayer, handleLayer, bendHandleLayer, connectorHandleLayer,
                      interactionHandleLayer, marqueeLayer, guideLayer] {
            shape.fillColor = nil
            shape.actions = DesignRenderer.noActions
            layer?.addSublayer(shape)
        }
        labelHost.actions = DesignRenderer.noActions
        layer?.insertSublayer(labelHost, at: 0)
        layoutGuideHost.actions = DesignRenderer.noActions
        layer?.insertSublayer(layoutGuideHost, at: 0)
        markerHost.actions = DesignRenderer.noActions
        layer?.addSublayer(markerHost)
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Screen-space bounds of the drawn selection outlines; `.null` when nothing is selected.
    var selectionBounds: CGRect { selectionLayer.path?.boundingBoxOfPath ?? .null }
    /// How many connection points and connector handles are drawn; for tests.
    var connectionPointCount: Int { Self.subpaths(connectionPointLayer.path) }
    var connectorHandleCount: Int { Self.subpaths(connectorHandleLayer.path) + Self.subpaths(bendHandleLayer.path) }
    /// How many interaction lines are drawn standing out and faded (the one being dragged counts as standing out), how many
    /// missing-destination marks, and whether the interaction handle is shown; for tests.
    var interactionLineCount: Int { Self.subpaths(interactionLineLayer.path) }
    var fadedInteractionLineCount: Int { Self.subpaths(fadedInteractionLineLayer.path) }
    var missingInteractionCount: Int { Self.subpaths(missingInteractionLayer.path) / 3 }
    var showsInteractionHandle: Bool { !(interactionHandleLayer.path?.isEmpty ?? true) }

    private static func subpaths(_ path: CGPath?) -> Int {
        var count = 0
        path?.applyWithBlock { if $0.pointee.type == .moveToPoint { count += 1 } }
        return count
    }

    var labelTexts: [String: String] { labels.compactMapValues { $0.string as? String } }
    /// The screen-space paths of the layout guides drawn now, in drawing order.
    var layoutGuidePaths: [CGPath] { layoutGuideLayers.prefix(layoutGuideCount).compactMap(\.path) }
    /// The line widths of the grids drawn now.
    var layoutGuideLineWidths: [CGFloat] { layoutGuideLayers.prefix(layoutGuideCount).filter { $0.strokeColor != nil }.map(\.lineWidth) }
    /// The drawn markers' counts by annotation id, and which one is expanded; for tests.
    var markerCounts: [String: String] { markers.compactMapValues { $0.count.string as? String } }
    var expandedMarker: String? { markers.first { $0.value.expanded }?.key }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for shape in [hoverLayer, fieldRowLayer, selectionLayer, connectionPointLayer, handleLayer, bendHandleLayer, connectorHandleLayer, marqueeLayer, guideLayer, labelHost, layoutGuideHost, markerHost,
                      interactionLineLayer, interactionTipLayer, fadedInteractionLineLayer, fadedInteractionTipLayer, interactionHandleLayer, missingInteractionLayer] { shape.frame = bounds }
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private var accent = NSColor.controlAccentColor.cgColor
    private var secondary = NSColor.secondaryLabelColor.cgColor

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            accent = NSColor.controlAccentColor.cgColor
            secondary = NSColor.secondaryLabelColor.cgColor
            hoverLayer.strokeColor = accent
            selectionLayer.strokeColor = accent
            fieldRowLayer.fillColor = accent.copy(alpha: 0.18)
            handleLayer.strokeColor = accent
            handleLayer.fillColor = NSColor.white.cgColor
            connectorHandleLayer.strokeColor = accent
            connectorHandleLayer.fillColor = NSColor.white.cgColor
            bendHandleLayer.strokeColor = NSColor.white.cgColor
            bendHandleLayer.fillColor = accent
            connectionPointLayer.strokeColor = NSColor.white.cgColor
            connectionPointLayer.fillColor = accent
            marqueeLayer.strokeColor = accent
            marqueeLayer.fillColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
            guideLayer.strokeColor = NSColor.systemRed.cgColor
            interactionLineLayer.strokeColor = accent
            interactionTipLayer.fillColor = accent
            fadedInteractionLineLayer.strokeColor = accent.copy(alpha: 0.3)
            fadedInteractionTipLayer.fillColor = accent.copy(alpha: 0.3)
            interactionHandleLayer.strokeColor = NSColor.white.cgColor
            interactionHandleLayer.fillColor = accent
            missingInteractionLayer.strokeColor = NSColor.systemRed.cgColor
            missingInteractionLayer.fillColor = NSColor.textBackgroundColor.cgColor
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        markers.values.forEach { $0.updateColors(effectiveAppearance) }
        CATransaction.commit()
    }

    static func screenRect(_ rect: Rect, viewport: Viewport) -> NSRect {
        NSRect(x: rect.x * viewport.scale + viewport.x, y: rect.y * viewport.scale + viewport.y,
               width: rect.width * viewport.scale, height: rect.height * viewport.scale)
    }

    static func screenPoint(_ handle: ResizeHandle, of rect: Rect, viewport: Viewport) -> NSPoint {
        let r = screenRect(rect, viewport: viewport)
        return NSPoint(x: r.minX + r.width * handle.anchor.x, y: r.minY + r.height * handle.anchor.y)
    }

    /// The screen rectangle of a top-level frame's name label: above the frame's top-left corner, no wider than the frame.
    static func labelRect(for node: DesignNode, viewport: Viewport) -> NSRect {
        let frame = screenRect(node.frame, viewport: viewport)
        let textWidth = labelWidth(node.name) + 2
        return NSRect(x: frame.minX, y: frame.minY - labelHeight - 4, width: max(16, min(textWidth, frame.width)), height: labelHeight)
    }

    /// The screen rectangle of an annotation marker: a speech bubble whose pointed bottom-left corner is the anchor.
    static func markerRect(_ anchor: Point, viewport: Viewport) -> NSRect {
        NSRect(x: anchor.x * viewport.scale + viewport.x, y: anchor.y * viewport.scale + viewport.y - markerSize,
               width: markerSize, height: markerSize)
    }

    /// Name widths are measured once per name: hit testing and rendering ask for every top-level frame's label on each pointer event.
    private static var labelWidths: [String: CGFloat] = [:]

    private static func labelWidth(_ name: String) -> CGFloat {
        if let width = labelWidths[name] { return width }
        let width = (name as NSString).size(withAttributes: [.font: labelFont]).width
        if labelWidths.count >= 5000 { labelWidths.removeAll(keepingCapacity: true) }
        labelWidths[name] = width
        return width
    }

    func render(viewport: Viewport, index: DesignIndex, selection: Set<String>, hover: String?,
                marquee: Rect?, guides: [Guide], handlesFor handleTarget: String?,
                markers: [(id: String, count: Int, anchor: Point)] = [], expanded: String? = nil,
                connectionPoints: [Point] = [], connectorHandles: [ConnectorHandle] = [], insertTarget: String? = nil, fieldRow: Rect? = nil,
                interactions: Interactions? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        func outline(_ ids: [String]) -> CGPath {
            let path = CGMutablePath()
            for id in ids {
                guard let rect = index.worldRect(id) else { continue }
                if let node = index.node(id), let connector = node.connector {
                    // A connector is outlined along its line.
                    var plain = connector
                    plain.isDouble = false
                    path.addPath(ConnectorLayer.cgPath(ConnectorPath.drawing(plain, strokeWidth: 0).lines) {
                        CGPoint(x: (rect.x + $0.x) * viewport.scale + viewport.x, y: (rect.y + $0.y) * viewport.scale + viewport.y)
                    })
                } else {
                    path.addRect(Self.screenRect(rect, viewport: viewport))
                }
            }
            return path
        }
        hoverLayer.path = outline([hover.flatMap { selection.contains($0) ? nil : $0 }, insertTarget].compactMap { $0 })
        func dots(_ points: [Point], _ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            for point in points {
                path.addEllipse(in: CGRect(x: point.x * viewport.scale + viewport.x - radius, y: point.y * viewport.scale + viewport.y - radius,
                                           width: 2 * radius, height: 2 * radius))
            }
            return path
        }
        connectionPointLayer.path = dots(connectionPoints, Self.connectionPointRadius)
        func isBend(_ handle: ConnectorHandle) -> Bool { if case .segment = handle.kind { return true } else { return false } }
        connectorHandleLayer.path = dots(connectorHandles.filter { !isBend($0) }.map(\.point), 4.5)
        bendHandleLayer.path = dots(connectorHandles.filter(isBend).map(\.point), 3)
        selectionLayer.path = outline(Array(selection))
        fieldRowLayer.path = fieldRow.map { CGPath(rect: Self.screenRect($0, viewport: viewport), transform: nil) }
        let handles = CGMutablePath()
        if let id = handleTarget, let rect = index.worldRect(id) {
            let size = Self.handleSize
            for handle in ResizeHandle.allCases {
                let point = Self.screenPoint(handle, of: rect, viewport: viewport)
                handles.addRect(CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
            }
        }
        handleLayer.path = handles
        marqueeLayer.path = marquee.map { CGPath(rect: NSRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height), transform: nil) }
        let guidePath = CGMutablePath()
        for guide in guides {
            let s = viewport.scale
            switch guide.axis {
            case .vertical:
                let x = guide.position * s + viewport.x
                guidePath.move(to: CGPoint(x: x, y: guide.start * s + viewport.y))
                guidePath.addLine(to: CGPoint(x: x, y: guide.end * s + viewport.y))
            case .horizontal:
                let y = guide.position * s + viewport.y
                guidePath.move(to: CGPoint(x: guide.start * s + viewport.x, y: y))
                guidePath.addLine(to: CGPoint(x: guide.end * s + viewport.x, y: y))
            }
        }
        guideLayer.path = guidePath
        renderInteractions(interactions ?? Interactions(), viewport: viewport)
        renderLayoutGuides(index.guideFrames, viewport: viewport)
        renderLabels(document: index.document, viewport: viewport, selection: selection)
        renderMarkers(markers, expanded: expanded, viewport: viewport)
        CATransaction.commit()
    }

    private func renderInteractions(_ interactions: Interactions, viewport: Viewport) {
        func screen(_ point: Point) -> CGPoint { CGPoint(x: point.x * viewport.scale + viewport.x, y: point.y * viewport.scale + viewport.y) }
        func draw(_ lines: [(start: Point, end: Point, startDirection: Double, endDirection: Double)]) -> (CGPath, CGPath) {
            let strokes = CGMutablePath(), tips = CGMutablePath()
            for line in lines {
                let start = screen(line.start), end = screen(line.end)
                Self.addInteractionLine(from: start, to: end, startDirection: line.startDirection, endDirection: line.endDirection,
                                        strokes: strokes, tips: tips)
            }
            return (strokes, tips)
        }
        func plain(_ line: InteractionLine) -> (Point, Point, Double, Double) { (line.start, line.end, line.startDirection, line.endDirection) }
        var standing = interactions.lines.map(plain)
        if let preview = interactions.preview {
            let direction: Double = preview.end.x >= preview.start.x ? 1 : -1
            standing.append((preview.start, preview.end, direction, direction))
        }
        (interactionLineLayer.path, interactionTipLayer.path) = draw(standing)
        (fadedInteractionLineLayer.path, fadedInteractionTipLayer.path) = draw(interactions.fadedLines.map(plain))
        interactionHandleLayer.path = interactions.handle.map {
            let rect = Self.interactionHandleRect(of: $0, viewport: viewport)
            let radius = Self.interactionHandleRadius
            return CGPath(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        // A missing destination: a small ring with a cross, just right of the layer.
        let missing = CGMutablePath()
        for (point, order) in interactions.missing {
            let center = CGPoint(x: screen(point).x + Self.interactionHandleOffset + 16 * Double(order + 1), y: screen(point).y), radius = 6.0, arm = 2.5
            missing.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
            missing.move(to: CGPoint(x: center.x - arm, y: center.y - arm)); missing.addLine(to: CGPoint(x: center.x + arm, y: center.y + arm))
            missing.move(to: CGPoint(x: center.x - arm, y: center.y + arm)); missing.addLine(to: CGPoint(x: center.x + arm, y: center.y - arm))
        }
        missingInteractionLayer.path = missing
    }

    /// One interaction line in screen space: a curve leaving its start and reaching its end horizontally, the way the directions
    /// say, added to `strokes`; a dot at the start and an arrowhead at the end added to `tips`.
    static func addInteractionLine(from start: CGPoint, to end: CGPoint, startDirection: Double, endDirection: Double,
                                   strokes: CGMutablePath, tips: CGMutablePath) {
        let reach = max(40, abs(end.x - start.x) / 2)
        let arrow = 8.0
        // The curve stops at the arrowhead's base, so its stroke does not blunt the tip.
        let base = CGPoint(x: end.x - endDirection * arrow, y: end.y)
        strokes.move(to: start)
        strokes.addCurve(to: base, control1: CGPoint(x: start.x + startDirection * reach, y: start.y),
                         control2: CGPoint(x: base.x - endDirection * reach, y: base.y))
        tips.addEllipse(in: CGRect(x: start.x - 3, y: start.y - 3, width: 6, height: 6))
        tips.move(to: end)
        tips.addLine(to: CGPoint(x: base.x, y: end.y - arrow / 2))
        tips.addLine(to: CGPoint(x: base.x, y: end.y + arrow / 2))
        tips.closeSubpath()
    }

    private func renderLayoutGuides(_ frames: [DesignIndex.GuideFrame], viewport: Viewport) {
        layoutGuideCount = 0
        // Only the part of each frame on screen is drawn.
        let screen = Rect(x: -viewport.x / viewport.scale, y: -viewport.y / viewport.scale,
                          width: bounds.width / viewport.scale, height: bounds.height / viewport.scale)
        for frame in frames {
            let clip = frame.clip.clamped(screen)
            guard clip.width > 0, clip.height > 0 else { continue }
            for guide in frame.guides {
                let path = CGMutablePath()
                switch guide.type {
                case .grid:
                    guard guide.size * viewport.scale >= Self.minimumGridSpacing else { continue }
                    for offset in guide.gridLines(length: frame.rect.width, in: (clip.minX - frame.rect.x)...(clip.maxX - frame.rect.x)) {
                        let x = (frame.rect.x + offset) * viewport.scale + viewport.x
                        path.move(to: CGPoint(x: x, y: clip.minY * viewport.scale + viewport.y))
                        path.addLine(to: CGPoint(x: x, y: clip.maxY * viewport.scale + viewport.y))
                    }
                    for offset in guide.gridLines(length: frame.rect.height, in: (clip.minY - frame.rect.y)...(clip.maxY - frame.rect.y)) {
                        let y = (frame.rect.y + offset) * viewport.scale + viewport.y
                        path.move(to: CGPoint(x: clip.minX * viewport.scale + viewport.x, y: y))
                        path.addLine(to: CGPoint(x: clip.maxX * viewport.scale + viewport.x, y: y))
                    }
                case .columns, .rows:
                    for band in guide.rects(in: frame.rect) {
                        let visible = band.clamped(clip)
                        if visible.width > 0, visible.height > 0 { path.addRect(Self.screenRect(visible, viewport: viewport)) }
                    }
                }
                guard !path.isEmpty else { continue }
                let shape = nextLayoutGuideLayer()
                let color = CGColor(srgbRed: guide.color.r, green: guide.color.g, blue: guide.color.b, alpha: guide.color.a)
                shape.path = path
                // Grid lines are stroked 1 point wide at every zoom; columns and rows are filled.
                shape.strokeColor = guide.type == .grid ? color : nil
                shape.fillColor = guide.type == .grid ? nil : color
                shape.lineWidth = 1
            }
        }
        for (position, shape) in layoutGuideLayers.enumerated() { shape.isHidden = position >= layoutGuideCount }
    }

    private func nextLayoutGuideLayer() -> CAShapeLayer {
        defer { layoutGuideCount += 1 }
        if layoutGuideCount < layoutGuideLayers.count { return layoutGuideLayers[layoutGuideCount] }
        let shape = CAShapeLayer()
        shape.actions = DesignRenderer.noActions
        shape.frame = layoutGuideHost.bounds
        layoutGuideHost.addSublayer(shape)
        layoutGuideLayers.append(shape)
        return shape
    }

    private func renderMarkers(_ items: [(id: String, count: Int, anchor: Point)], expanded: String?, viewport: Viewport) {
        let scale = window?.backingScaleFactor ?? 2
        var seen = Set<String>()
        for item in items {
            seen.insert(item.id)
            let marker = markers[item.id] ?? {
                let layer = AnnotationMarkerLayer()
                markerHost.addSublayer(layer)
                markers[item.id] = layer
                return layer
            }()
            marker.frame = Self.markerRect(item.anchor, viewport: viewport)
            marker.show(count: item.count, expanded: item.id == expanded, contentsScale: scale, appearance: effectiveAppearance)
            // Later annotations are drawn on top, matching the order the canvas hit-tests them in.
            markerHost.addSublayer(marker)
        }
        for (id, layer) in markers where !seen.contains(id) {
            layer.removeFromSuperlayer()
            markers[id] = nil
        }
    }

    private func renderLabels(document: DesignDocument, viewport: Viewport, selection: Set<String>) {
        let frames = document.nodes.filter { $0.type == .frame && $0.visible }
        var seen = Set<String>()
        let scale = window?.backingScaleFactor ?? 2
        for node in frames {
            seen.insert(node.id)
            let label = labels[node.id] ?? {
                let layer = CATextLayer()
                layer.actions = DesignRenderer.noActions
                layer.font = Self.labelFont
                layer.fontSize = Self.labelFont.pointSize
                layer.truncationMode = .end
                layer.anchorPoint = .zero
                labelHost.addSublayer(layer)
                labels[node.id] = layer
                return layer
            }()
            label.contentsScale = scale
            if label.string as? String != node.name { label.string = node.name }
            label.foregroundColor = selection.contains(node.id) ? accent : secondary
            let rect = Self.labelRect(for: node, viewport: viewport)
            label.position = rect.origin
            label.bounds = CGRect(origin: .zero, size: rect.size)
        }
        for (id, layer) in labels where !seen.contains(id) {
            layer.removeFromSuperlayer()
            labels[id] = nil
        }
    }
}

/// One annotation marker: a round speech bubble pointing at its anchor, showing how many messages its thread holds.
final class AnnotationMarkerLayer: CALayer {
    let count = CATextLayer()
    private(set) var expanded = false

    override init() {
        super.init()
        cornerRadius = CanvasOverlay.markerSize / 2
        // The overlay is flipped, so the layer's maximum-y corner is drawn at the bottom: that one stays sharp.
        maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        borderWidth = 2
        shadowOpacity = 0.25
        shadowRadius = 3
        shadowOffset = CGSize(width: 0, height: 1)
        count.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        count.fontSize = 11
        count.alignmentMode = .center
        addSublayer(count)
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(count value: Int, expanded: Bool, contentsScale scale: CGFloat, appearance: NSAppearance) {
        let text = value > 99 ? "99+" : String(value)
        if count.string as? String != text { count.string = text }
        count.contentsScale = scale
        count.frame = CGRect(x: 0, y: (bounds.height - 14) / 2, width: bounds.width, height: 14)
        if self.expanded != expanded || backgroundColor == nil {
            self.expanded = expanded
            updateColors(appearance)
        }
    }

    /// Callers disable implicit animations: the overlay draws inside a transaction without actions.
    func updateColors(_ appearance: NSAppearance) {
        appearance.performAsCurrentDrawingAppearance {
            backgroundColor = (expanded ? NSColor.controlAccentColor : NSColor.systemYellow).cgColor
            count.foregroundColor = (expanded ? NSColor.white : NSColor.black).cgColor
            borderColor = NSColor.white.cgColor
        }
    }
}
