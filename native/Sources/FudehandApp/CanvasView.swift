import AppKit
import FudehandCore

/// The edits and state the canvas reports to the owner of the document (`FudehandStore`); the canvas itself does not modify the document.
@MainActor
protocol CanvasHost: AnyObject {
    func canvasSelect(_ ids: Set<String>)
    func canvasBeginGesture(_ name: String)
    /// The new top-left corners of the layers being dragged (absolute canvas coordinates).
    func canvasMove(_ origins: [String: Point])
    /// The new rectangle of the layer being resized (absolute canvas coordinates).
    func canvasResize(_ id: String, to rect: Rect)
    func canvasEndGesture()
    /// Drawing or changing a connector; the store works out each state from the document the drag began with.
    func canvasBeginConnector(_ drag: ConnectorDrag)
    func canvasDragConnector(_ drag: ConnectorDrag, to point: Point, scale: Double, constrained: Bool, freely: Bool)
    func canvasEndConnector(_ drag: ConnectorDrag, scale: Double)
    func canvasCancelConnector()
    /// An interaction line was dropped on a top-level frame (nil: on no frame).
    func canvasLink(_ link: InteractionLink, to destination: String?)
    /// Inserts the layer being moved into a connector, as part of the move.
    func canvasInsert(_ id: String, into connector: String)
    /// Double-clicking a connector adds a label there (canvas coordinates).
    func canvasAddLabel(_ connector: String, at point: Point)
    /// The right-click menu of a connector, or of one of its waypoints.
    func canvasConnectorMenu(_ id: String, waypoint: Int?, at point: Point) -> NSMenu
    func canvasCreate(_ type: NodeType, in rect: Rect, clicked: Bool)
    func canvasNudge(_ ids: Set<String>, by delta: Point)
    func canvasDelete(_ ids: Set<String>)
    /// A field row of a selected entity table was pressed (nil: its title bar).
    func canvasSelectField(_ table: String, _ field: String?)
    /// The field row to highlight.
    var canvasSelectedField: (table: String, field: String)? { get }
    /// A cell of an entity table was edited on the canvas.
    func canvasEditCell(_ table: String, _ cell: EntityTable.Cell, _ text: String)
    func canvasToolChanged(_ tool: CanvasTool)
    func canvasCommand(_ command: CanvasCommand)
    func canvasFocus(_ id: String)
    func canvasViewportSettled(_ viewport: Viewport)
    func canvasSizeChanged(_ size: CGSize)
    /// The layer under the pointer changed (nil when none).
    func canvasHover(_ id: String?)
    /// An annotation marker was pressed.
    func canvasToggleAnnotation(_ id: String)
    /// The Annotate tool was clicked on a layer, at a point in canvas coordinates.
    func canvasAnnotate(_ node: String, at point: Point)
    /// A press elsewhere on the canvas collapses the expanded annotation.
    func canvasCollapseAnnotation()
    /// A shape from the shape library was dropped at a point in canvas coordinates.
    func canvasDropShape(_ kind: ShapeKind, at point: Point)
    /// Edit › Copy or Cut with the canvas focused.
    func canvasCopy(_ ids: Set<String>, cut: Bool)
    /// Edit › Paste with the canvas focused.
    func canvasPaste()
    /// Whether the pasteboard holds layers to paste.
    var canvasCanPaste: Bool { get }
    /// Whether layers can be removed from where they are (Cut, Delete): not when one is inside an instance.
    func canvasCanRestructure(_ ids: Set<String>) -> Bool
}

/// The annotation whose thread is expanded on the canvas: an existing one, or a new one being written that is not added until
/// its text is submitted (`x` and `y` relative to the layer).
enum AnnotationTarget: Equatable {
    case thread(String)
    case draft(node: String, x: Double, y: Double)
}

final class FudehandCanvasView: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    weak var host: CanvasHost?
    var zoomIndicator: ZoomIndicator?
    /// Holds `world`; a pending zoom is shown as its layer's sublayer transform.
    let zoomHost = CanvasFlippedView()
    let world = CanvasFlippedView()
    let gridLayer = CanvasGrid()
    let overlay = CanvasOverlay()
    let renderer = DesignRenderer()
    let bitmaps = CanvasBitmaps()
    /// The document on screen with its lookup index; the store builds it once per document change.
    private(set) var index = DesignIndex()
    var document: DesignDocument { index.document }
    private(set) var selection: Set<String> = []
    private var requestToken: Int?
    /// Where the toolbar floating above the canvas sits, in canvas coordinates. SwiftUI still routes the pointer events it
    /// does not handle there to the canvas underneath, so the canvas ignores them itself.
    var floatingFrame = CGRect.zero {
        didSet { if floatingFrame != oldValue { window?.invalidateCursorRects(for: self) } }
    }

    private func isOverFloatingView(_ event: NSEvent) -> Bool { floatingFrame.contains(convert(event.locationInWindow, from: nil)) }
    private(set) var tool = CanvasTool.move {
        didSet { if tool != oldValue { window?.invalidateCursorRects(for: self) } }
    }
    /// What is on screen right now; overlay, hit testing and interaction use it.
    var liveViewport = Viewport()
    /// What `world.bounds` reflects; differs from `liveViewport` only while a zoom is pending.
    var committedViewport = Viewport()
    var animation: ViewportAnimationRun?
    /// Whether viewport changes skip their animation; follows the system "Reduce motion" setting (#174).
    var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The layers listed for VoiceOver, kept by id so an element stays the same object while it is focused.
    private var accessibilityElements: [String: CanvasLayerElement] = [:]
    private var annotationElements: [String: CanvasAnnotationElement] = [:]
    var lastIndicatorUpdate: CFTimeInterval = 0
    private var interaction = CanvasInteraction()
    private(set) var hover: String?
    private var marquee: Rect?
    private var guides: [Guide] = []
    /// The layer whose connection points stay shown while the pointer is on its way to them.
    private(set) var connecting: String?
    /// Whether the inspector shows its Prototype tab: the canvas then draws interaction lines and lets them be dragged.
    var showsInteractions = false {
        didSet {
            guard showsInteractions != oldValue else { return }
            // Leaving the Prototype tab mid-drag abandons the line, which is no longer shown.
            if !showsInteractions, interaction.pendingLink != nil { apply(interaction.cancel()) }
            refreshOverlay()
        }
    }
    /// The interaction lines of the document shown, worked out when first needed after each change.
    private var interactionLayout: InteractionLines.Layout?
    /// The interaction line being dragged and where its end is now (canvas coordinates).
    private(set) var linkDrag: (link: InteractionLink, point: Point)?
    /// The document when the gesture in progress began.
    private var gestureIndex = DesignIndex()
    /// The connector the layer being moved would be inserted into.
    private(set) var insertTarget: (layer: String, connector: String)?
    /// Set when the current gesture panned, so its end reports the settled viewport.
    private var gesturePanned = false
    var settleWork: DispatchWorkItem?
    /// Set from the first viewport change of a pan or zoom until it settles; any bitmap of a top-level layer then stands in for
    /// it, even one from another zoom (see `updateStandIns`).
    var viewMoving = false
    /// The next bitmap to draw, queued on the main thread.
    var bitmapWork: DispatchWorkItem?
    /// When the last scroll, click, drag, or key press reached the canvas; bitmaps wait for input to pause (#243).
    var lastInput: CFTimeInterval = 0
    /// Bitmaps wait until this long has passed since the last input.
    var inputPause: TimeInterval = 0.25
    private var eventMonitor: Any?
    private var focusObservers: [NSObjectProtocol] = []
    /// Holding Space shows the hand right away, before any drag starts.
    var spaceHeld = false {
        didSet {
            guard spaceHeld != oldValue else { return }
            window?.invalidateCursorRects(for: self)
            if !gesturePanned { restingCursor.set() }
        }
    }
    private var lastReportedSize = CGSize.zero
    private(set) var annotation: AnnotationTarget?
    private var annotationPopover: NSPopover?
    private(set) var cellEditor: EntityTableEditor?
    var activeDisplayLink: CADisplayLink?
    var frameLog = FrameIntervalLog()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.insertSublayer(gridLayer, at: 0)
        zoomHost.wantsLayer = true
        world.wantsLayer = true
        // Layer blurs and background blurs are Core Image filters on the design's layers.
        zoomHost.layerUsesCoreImageFilters = true
        world.layerUsesCoreImageFilters = true
        zoomHost.addSubview(world)
        world.layer?.addSublayer(renderer.root)
        OffscreenImage.warmUp()
        addSubview(zoomHost)
        addSubview(overlay)
        registerForDraggedTypes([ShapeLibraryPanel.pasteboardType])
        updateColors()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    // Read on demand so they follow the UI language.
    override func accessibilityLabel() -> String? { L("Design canvas") }
    override func accessibilityHelp() -> String? {
        L("Click to select a layer, drag to move it, and drag a handle to resize it; drag empty space to select with a marquee; scroll or hold Space and drag to pan; hold Command and scroll to zoom.")
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .layoutArea }
    override func accessibilityChildren() -> [Any]? { accessibilityLayers() + accessibilityAnnotations() }
    override func accessibilitySelectedChildren() -> [Any]? { accessibilityLayers().filter { $0.isAccessibilitySelected() } }

    /// Pointing at a layer (VoiceOver cursor tracking, Accessibility Inspector) finds its element: the layer itself when
    /// it is listed, otherwise its top-level layer.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window else { return self }
        let local = convert(window.convertPoint(fromScreen: point), from: nil)
        let hit = hitTarget(at: local)
        if case .annotation(let id) = hit { return accessibilityAnnotations().first { $0.id == id } ?? self }
        guard case .node(let id) = hit else { return self }
        let layers = accessibilityLayers()
        let listed = index.ancestry(of: id).reversed().lazy.compactMap { ancestor in layers.first { $0.id == ancestor } }.first
        return listed ?? self
    }

    /// The top-level layers and the selection as VoiceOver elements, positioned for the live viewport.
    func accessibilityLayers() -> [CanvasLayerElement] {
        let items = CanvasAccessibility.items(index: index, selection: selection)
        var next: [String: CanvasLayerElement] = [:]
        let elements = items.map { item -> CanvasLayerElement in
            let element = accessibilityElements[item.id] ?? CanvasLayerElement(id: item.id, canvas: self)
            element.setAccessibilityLabel(item.name)
            element.setAccessibilityRoleDescription(item.type.title)
            element.setAccessibilitySelected(item.selected)
            let r = item.viewRect(liveViewport)
            element.setAccessibilityFrameInParentSpace(NSRect(x: r.x, y: r.y, width: r.width, height: r.height))
            next[item.id] = element
            return element
        }
        accessibilityElements = next
        return elements
    }

    /// The annotation markers as VoiceOver buttons after the layers, read as "Annotation: <text>"; pressing one expands or
    /// collapses its thread as a click would.
    func accessibilityAnnotations() -> [CanvasAnnotationElement] {
        var next: [String: CanvasAnnotationElement] = [:]
        let elements = index.annotationMarkers().map { marker -> CanvasAnnotationElement in
            let id = marker.annotation.id
            let element = annotationElements[id] ?? CanvasAnnotationElement(id: id, canvas: self)
            element.setAccessibilityLabel(L("Annotation: %@", marker.annotation.text))
            element.setAccessibilityValue(annotation == .thread(id) ? L("Expanded") : nil)
            element.setAccessibilityFrameInParentSpace(CanvasOverlay.markerRect(marker.anchor, viewport: liveViewport))
            next[id] = element
            return element
        }
        annotationElements = next
        return elements
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor); self.eventMonitor = nil }
        removeFocusObservers()
        updateDisplayLink()
        updateContentsScale()
        guard let window else { return }
        // Bitmaps are drawn only in a window, at its display's scale.
        scheduleBitmaps(restart: true)
        // The Space key-up goes to whichever app or window is focused when it is released.
        let center = NotificationCenter.default
        focusObservers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseHeldInput() }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.releaseHeldInput() }
            },
        ]
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .keyUp]) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if event.type == .keyUp, event.keyCode == 49 { self.spaceHeld = false; return event }
            guard event.type == .magnify, self.bounds.contains(self.convert(event.locationInWindow, from: nil)),
                  !self.isOverFloatingView(event) else { return event }
            self.magnify(with: event)
            return nil
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateContentsScale()
        // On a display of another scale the bitmaps are drawn again.
        scheduleBitmaps(restart: true)
    }

    func dispose() {
        annotationPopover?.close()
        annotationPopover = nil
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor); self.eventMonitor = nil }
        removeFocusObservers()
        settleWork?.cancel()
        bitmapWork?.cancel()
        bitmapWork = nil
        buildWork?.cancel()
        buildWork = nil
        animation = nil
        stopDisplayLink()
    }

    deinit {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        focusObservers.forEach(NotificationCenter.default.removeObserver)
    }

    private func removeFocusObservers() {
        focusObservers.forEach(NotificationCenter.default.removeObserver)
        focusObservers = []
    }

    /// Clears Space panning and finishes any gesture when focus leaves, since the matching
    /// key-up or mouse-up will not arrive here. An in-progress move or resize keeps its result.
    func releaseHeldInput() {
        spaceHeld = false
        insertTarget = nil
        endGesture(interaction.cancel())
        if animation == nil { commitPendingZoom() }
    }

    // MARK: Updates from the store

    /// Shows the document; called on every document change, including during drags.
    func show(_ next: DesignIndex) {
        let previous = index
        index = next
        if showsNewDocument {
            showsNewDocument = false
            renderer.withoutEffects = bitmaps.awaiting(next.document.nodes)
            buildWork?.cancel()
            buildWork = nil
            unbuilt = next.document.nodeCount > Self.buildAtOnce ? Set(next.document.nodes.map(\.id)) : []
            if !unbuilt.isEmpty { scheduleBuild() }
        } else {
            // A deleted layer is not built later; one added since is built now, as it was never waiting.
            if !unbuilt.isEmpty { unbuilt.formIntersection(next.document.nodes.map(\.id)) }
            if !renderer.withoutEffects.isEmpty {
                // A layer edited before its bitmap is drawn shows its effects, live.
                func byID(_ nodes: [DesignNode]) -> [String: DesignNode] { Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
                let before = byID(previous.document.nodes), after = byID(next.document.nodes)
                renderer.withoutEffects = renderer.withoutEffects.filter { after[$0] != nil && after[$0] == before[$0] }
            }
        }
        syncRenderer()
        // An edited layer is shown live until its bitmap is drawn again, once the edits pause.
        updateStandIns()
        scheduleBitmaps(restart: true)
        if !selection.allSatisfy(next.contains) {
            selection = selection.filter(next.contains)
            NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
        }
        if let hover, !next.contains(hover) { self.hover = nil; host?.canvasHover(nil) }
        if let connecting, !next.contains(connecting) { self.connecting = nil }
        interactionLayout = nil
        // A line's end is known by its position in its layer's list: an edit to that list after the press abandons it.
        if let link = interaction.pendingLink, previous.node(link.source)?.interactions != next.node(link.source)?.interactions {
            apply(interaction.cancel())
        }
        refreshOverlay()
    }

    /// Documents with up to this many layers are built in full when shown; larger ones a part at a time (#248).
    static let buildAtOnce = 6000
    /// About how many layers each run loop turn builds of a large document.
    static let layersPerTurn = 1500
    /// The top-level layers of a large document just shown that are not built yet. Building 16,000 layers at once held the
    /// main thread for half a second, and drawing their text in the next commit as long again; built a part per turn, the
    /// canvas shows at once and stays responsive while the rest fills in (#248).
    private(set) var unbuilt: Set<String> = []
    private var buildWork: DispatchWorkItem?

    /// Syncs the layers with the document, leaving out the top-level layers not built yet.
    func syncRenderer() {
        renderer.sync(unbuilt.isEmpty ? document.nodes : document.nodes.filter { !unbuilt.contains($0.id) })
    }

    private func scheduleBuild() {
        let work = DispatchWorkItem { [weak self] in self?.buildNext() }
        buildWork = work
        DispatchQueue.main.async(execute: work)
    }

    /// Builds the waiting top-level layers nearest the middle of the view, about `layersPerTurn` layers with their
    /// descendants, and queues the rest for the next turn.
    private func buildNext() {
        buildWork = nil
        let view = visibleWorldRect
        func distance(_ node: DesignNode) -> Double {
            hypot(node.x + node.width / 2 - view.midX, node.y + node.height / 2 - view.midY)
        }
        func layers(_ node: DesignNode) -> Int { node.children.reduce(1) { $0 + layers($1) } }
        var count = 0
        for node in document.nodes.filter({ unbuilt.contains($0.id) }).sorted(by: { distance($0) < distance($1) }) {
            guard count < Self.layersPerTurn else { break }
            unbuilt.remove(node.id)
            count += layers(node)
        }
        syncRenderer()
        if !unbuilt.isEmpty { scheduleBuild() }
    }

    /// Set until the canvas first shows a document, and when the store loads another: its top-level layers with effects are
    /// then built without them until their bitmaps are drawn (#247). Composited live, the glass and blurs of a large design
    /// kept the window server busy for half a minute after opening it. Later edits never take effects away.
    private var showsNewDocument = true

    /// The store is about to show another document: the bitmaps of the last one are dropped, and its layers start bare.
    func documentLoaded() {
        bitmaps.removeAll()
        showsNewDocument = true
    }

    /// The available fonts changed; the store follows with `show`.
    func fontsChanged() {
        renderer.fontsChanged()
        bitmaps.removeAll()
    }

    func setSelection(_ next: Set<String>) {
        guard next != selection else { return }
        selection = next
        refreshOverlay()
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    func update(viewportRequest: ViewportRequest, tool: CanvasTool) {
        self.tool = tool
        if requestToken != viewportRequest.token {
            requestToken = viewportRequest.token
            apply(viewportRequest)
        }
    }

    /// Text and images are rasterized for the committed zoom so they stay sharp. The zoom is rounded up to a
    /// power of two, so zooming within one step reuses the existing bitmaps instead of redrawing every text layer.
    func updateContentsScale() {
        let backing = window?.backingScaleFactor ?? 2
        renderer.contentsScale = backing * CGFloat(Self.rasterZoom(committedViewport.scale))
        // A bitmap from a coarser zoom no longer stands in at rest.
        updateStandIns()
    }

    static func rasterZoom(_ scale: Double) -> Double {
        let clamped = min(max(scale, 0.25), CanvasGeometry.maxScale)
        return pow(2, (log2(clamped) - 1e-9).rounded(.up))
    }

    func refreshOverlay() {
        let visible = index.annotationMarkers()
        var markers = visible.map { (id: $0.annotation.id, count: $0.annotation.count, anchor: $0.anchor) }
        var expanded: String?
        switch annotation {
        case .thread(let id): expanded = id
        case .draft(let node, let x, let y):
            if let rect = index.worldRect(node) {
                let draft = DesignAnnotation(id: CanvasOverlay.draftMarker, node: node, x: x, y: y, author: .person, text: "-")
                markers.append((id: draft.id, count: 1, anchor: draft.anchor(in: rect)))
                expanded = draft.id
            }
        case nil: break
        }
        overlay.render(viewport: liveViewport, index: index, selection: selection, hover: hover,
                       marquee: marquee, guides: guides, handlesFor: handleTarget, markers: markers, expanded: expanded,
                       connectionPoints: connectionSources.flatMap { ConnectorEditing.connectionPoints(of: $0, in: index, scale: liveViewport.scale).map(\.point) },
                       connectorHandles: selectedConnector.map { ConnectorEditing.handles(of: $0, in: index, scale: liveViewport.scale) } ?? [],
                       insertTarget: insertTarget?.connector ?? linkTarget, fieldRow: selectedFieldRow(), interactions: interactionDrawing())
        cellEditor?.place()
        // The popover follows its marker while the canvas pans and zooms; AppKit throws if it is moved while not on screen.
        if let popover = annotationPopover, popover.isShown, let rect = annotationAnchorRect(visible), popover.positioningRect != rect {
            popover.positioningRect = rect
        }
    }

    /// The screen rectangle of the expanded annotation's marker; nil when its layer is gone or hidden.
    func annotationAnchorRect(_ markers: [(annotation: DesignAnnotation, anchor: Point)]? = nil) -> NSRect? {
        switch annotation {
        case .thread(let id):
            return (markers ?? index.annotationMarkers()).first { $0.annotation.id == id }.map { CanvasOverlay.markerRect($0.anchor, viewport: liveViewport) }
        case .draft(let node, let x, let y):
            guard let rect = index.worldRect(node) else { return nil }
            let draft = DesignAnnotation(id: CanvasOverlay.draftMarker, node: node, x: x, y: y, author: .person, text: "-")
            return CanvasOverlay.markerRect(draft.anchor(in: rect), viewport: liveViewport)
        case nil:
            return nil
        }
    }

    /// Expands an annotation's thread next to its marker in a popover, or collapses it (nil). `content` builds the thread view
    /// when a different annotation is expanded.
    func showAnnotation(_ target: AnnotationTarget?, content: () -> NSViewController) {
        if target != annotation {
            annotationPopover?.close()
            annotationPopover = nil
            annotation = target
        }
        guard annotation != nil, let rect = annotationAnchorRect(), window != nil else {
            annotationPopover?.close()
            annotationPopover = nil
            refreshOverlay()
            return
        }
        if annotationPopover == nil {
            let popover = NSPopover()
            // Collapsing is the canvas's job, so pressing the marker again collapses it instead of reopening it.
            popover.behavior = .applicationDefined
            popover.animates = !reduceMotion()
            popover.contentViewController = content()
            popover.show(relativeTo: rect, of: self, preferredEdge: .maxX)
            annotationPopover = popover
        }
        refreshOverlay()
    }

    override func layout() {
        super.layout()
        applyViewport()
        if bounds.size != lastReportedSize, bounds.width > 0, bounds.height > 0 {
            lastReportedSize = bounds.size
            let size = bounds.size
            DispatchQueue.main.async { [weak self] in self?.host?.canvasSizeChanged(size) }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    private func updateColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        }
        gridLayer.updateColor(for: effectiveAppearance)
    }

    // MARK: Hit testing

    /// The single selected layer that shows resize handles; groups resize with their children and have none.
    var handleTarget: String? {
        guard selection.count == 1, let id = selection.first, let node = index.node(id), node.type != .group, node.type != .connector,
              !node.locked else { return nil }
        return id
    }

    /// The single selected connector, which shows its handles.
    private var selectedConnector: String? {
        guard selection.count == 1, let id = selection.first, let node = index.node(id), node.type == .connector, !node.locked else { return nil }
        return id
    }

    // MARK: Interaction lines

    private var currentInteractionLayout: InteractionLines.Layout {
        if let interactionLayout { return interactionLayout }
        let layout = InteractionLines.layout(in: index)
        interactionLayout = layout
        return layout
    }

    /// Whether a layer and every layer it is in can be edited (none is locked).
    private func isEditable(_ id: String) -> Bool {
        !index.ancestry(of: id).contains { index.node($0)?.locked ?? true }
    }

    /// The single selected layer that shows the handle new interaction lines are dragged out of.
    var interactionSource: String? {
        guard showsInteractions, tool == .move, selection.count == 1, let id = selection.first, index.node(id)?.type != .connector,
              isEditable(id), index.ancestry(of: id).allSatisfy({ index.node($0)?.visible ?? false }) else { return nil }
        return id
    }

    /// The top-level frame a dragged interaction line would land on and change something there; outlined while dragging.
    private var linkTarget: String? {
        guard let drag = linkDrag, let frame = InteractionLines.destination(at: drag.point, in: document),
              var node = index.node(drag.link.source) else { return nil }
        return InteractionLines.link(drag.link, to: frame, in: &node, holdingFrame: index.ancestry(of: drag.link.source).first) ? frame : nil
    }

    /// Whether a line stands out: with no selection all do; otherwise those from the selected layers and the layers in them, and
    /// those into a selected frame.
    private func isStandingOut(_ line: InteractionLine) -> Bool {
        selection.isEmpty || selection.contains(line.destination) || index.ancestry(of: line.source).contains(where: selection.contains)
    }

    /// What the overlay draws for interactions: nothing unless the Prototype tab is shown. With a selection, the lines from or
    /// into it stand out and the rest are faded.
    private func interactionDrawing() -> CanvasOverlay.Interactions? {
        guard showsInteractions else { return nil }
        let layout = currentInteractionLayout
        var drawing = CanvasOverlay.Interactions()
        var dragged: InteractionLink?
        if case .retarget = linkDrag?.link { dragged = linkDrag?.link }
        for line in layout.lines where dragged != .retarget(source: line.source, index: line.index) {
            if isStandingOut(line) { drawing.lines.append(line) } else { drawing.fadedLines.append(line) }
        }
        drawing.missing = layout.missing.map { ($0.point, $0.order) }
        if let id = interactionSource, let rect = index.worldRect(id) { drawing.handle = rect }
        if let drag = linkDrag {
            switch drag.link {
            case .new(let source):
                if let rect = index.worldRect(source) {
                    let right = drag.point.x >= rect.midX
                    drawing.preview = (Point(x: right ? rect.maxX : rect.minX, y: rect.midY), drag.point)
                }
            case .retarget(let source, let position):
                if let line = layout.lines.first(where: { $0.source == source && $0.index == position }) { drawing.preview = (line.start, drag.point) }
            }
        }
        return drawing
    }

    /// The layers that show connection points: the one hovered last and the one selected. With the Prototype tab shown, dragging
    /// from beside a layer makes an interaction with the move tool, so none show.
    private var connectionSources: [String] {
        guard tool == .move && !showsInteractions || tool == .connector, interaction.isIdle else { return [] }
        let selected = selection.count == 1 ? selection.first : nil
        return Array(Set([connecting, selected].compactMap { $0 })).filter { index.node($0).map { !$0.locked && $0.visible } ?? false }
    }

    private func isNear(_ a: Point, _ screen: NSPoint, _ radius: Double) -> Bool {
        hypot(a.x * liveViewport.scale + liveViewport.x - screen.x, a.y * liveViewport.scale + liveViewport.y - screen.y) <= radius
    }

    func worldPoint(_ screen: NSPoint) -> Point {
        CanvasGeometry.screenToWorld(Point(x: screen.x, y: screen.y), viewport: liveViewport)
    }

    /// What a press at a canvas (screen-space) point targets: a handle, a top-level frame label, or a layer.
    func hitTarget(at screen: NSPoint, deep: Bool = false) -> HitTarget {
        for marker in index.annotationMarkers().reversed() where CanvasOverlay.markerRect(marker.anchor, viewport: liveViewport).contains(screen) {
            return .annotation(marker.annotation.id)
        }
        if showsInteractions, tool == .move {
            if let id = interactionSource, let rect = index.worldRect(id),
               CanvasOverlay.interactionHandleRect(of: rect, viewport: liveViewport).insetBy(dx: -2, dy: -2).contains(screen) {
                return .interactionHandle(id)
            }
        }
        if let id = selectedConnector {
            if let handle = ConnectorEditing.handles(of: id, in: index, scale: liveViewport.scale).first(where: { isNear($0.point, screen, CanvasOverlay.handleHitRadius) }) {
                return .connectorHandle(id, handle.kind)
            }
            if let rect = index.worldRect(id), let frames = index.node(id)?.connector?.geometry.labelFrames {
                let point = worldPoint(screen)
                if let label = frames.lastIndex(where: { $0.contains(Point(x: point.x - rect.x, y: point.y - rect.y)) }) { return .connectorLabel(id, label) }
            }
        }
        if let id = handleTarget, let rect = index.worldRect(id) {
            for handle in ResizeHandle.allCases {
                let anchor = CanvasOverlay.screenPoint(handle, of: rect, viewport: liveViewport)
                if abs(anchor.x - screen.x) <= CanvasOverlay.handleHitRadius, abs(anchor.y - screen.y) <= CanvasOverlay.handleHitRadius {
                    return .handle(id, handle)
                }
            }
        }
        // An arrowhead lies under the selected layer's resize handles, which come first. Of arrowheads on the same spot, one of a
        // line standing out (the selection's) comes before faded ones, so the one drawn on top is the one pressed.
        if showsInteractions, tool == .move {
            let ends = currentInteractionLayout.lines.filter { isNear($0.end, screen, CanvasOverlay.handleHitRadius) && isEditable($0.source) }
            if let line = ends.last(where: isStandingOut) ?? ends.last { return .interactionEnd(line.source, line.index) }
        }
        for node in document.nodes.reversed() where node.type == .frame && node.visible && !node.locked {
            if CanvasOverlay.labelRect(for: node, viewport: liveViewport).contains(screen) { return .label(node.id) }
        }
        let path = DesignHitTest.path(at: worldPoint(screen), in: document, tolerance: 5 / liveViewport.scale)
        let hit = DesignHitTest.selectable(path: path, selection: selection, index: index, deep: deep)
        // A connection point lies over empty canvas, the layers its layer is in, and the connectors already attached to its
        // layer; another layer there is hit itself.
        // In a container the layer under the point counts, as for a drop: a step next to the one showing its points is hit itself.
        let under = hit.map { ConnectorEditing.target($0, in: path, index: index) }
        for id in connectionSources where hit == nil || tool == .connector || index.ancestry(of: id).dropLast().contains(under!)
            || index.node(hit!)?.connector?.attached(to: id) == true {
            for place in ConnectorEditing.connectionPoints(of: id, in: index, scale: liveViewport.scale) where isNear(place.point, screen, CanvasOverlay.handleHitRadius) {
                return .connectionPoint(id, place.anchor)
            }
        }
        return hit.map(HitTarget.node) ?? .empty
    }

    /// While a thread's popover holds the keyboard, the first click back on the canvas acts (collapsing the thread or
    /// pinning a new note) instead of only making the editor window key again.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { annotationPopover != nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(convert(point, from: superview)) else { return nil }
        if let field = cellEditor?.field, field.frame.contains(convert(point, from: superview)) {
            return field.hitTest(convert(point, from: superview))
        }
        return self
    }

    // MARK: Entity tables

    /// The canvas rectangle of the chosen field row.
    private func selectedFieldRow() -> Rect? {
        guard let chosen = host?.canvasSelectedField, let node = index.node(chosen.table), let world = index.worldRect(chosen.table),
              let row = node.table?.rowRect(chosen.field, width: node.width) else { return nil }
        return Rect(x: world.x, y: world.y + row.y, width: row.width, height: row.height)
    }

    /// The cell of an entity table at a point in canvas coordinates.
    private func cell(of id: String, at point: Point) -> EntityTable.Cell? {
        guard let node = index.node(id), let world = index.worldRect(id) else { return nil }
        return node.table?.cell(at: Point(x: point.x - world.x, y: point.y - world.y), width: node.width)
    }

    func editCell(of id: String, at point: Point) {
        guard let cell = cell(of: id, at: point) else { return }
        cellEditor = EntityTableEditor(table: id, cell: cell, canvas: self)
    }

    func cellEditorEnded() { cellEditor = nil }

    private func interactionContext() -> InteractionContext {
        var rects: [String: Rect] = [:]
        for node in document.nodes { rects[node.id] = node.frame }
        var movable = Set<String>()
        var snapTargets: [Rect] = []
        var parents = Set<String?>()
        for id in selection {
            guard let rect = index.worldRect(id), let node = index.node(id), let parent = index.parentID(of: id) else { continue }
            rects[id] = rect
            parents.insert(parent)
            let parentHasLayout = parent.flatMap { index.node($0)?.layout } != nil
            if node.type == .connector {
                // A connector attached at both ends moves only along with other layers.
                let free = node.connector.map { $0.start.attachment == nil || $0.end.attachment == nil } ?? false
                if !node.locked, free || selection.count > 1 { movable.insert(id) }
            } else if !node.locked, !parentHasLayout { movable.insert(id) }
        }
        for parent in parents {
            let siblings = parent.flatMap { index.node($0)?.children } ?? document.nodes
            for sibling in siblings where !selection.contains(sibling.id) && sibling.visible && sibling.type != .connector {
                if let rect = index.worldRect(sibling.id) { snapTargets.append(rect) }
            }
            if let parent, let rect = index.worldRect(parent) { snapTargets.append(rect) }
            // Layout guides of the nearest enclosing frame, past any groups in between.
            if let parent, let frameID = index.ancestry(of: parent).last(where: { index.node($0)?.type == .frame }),
               let frame = index.guideFrames.first(where: { $0.id == frameID }) {
                snapTargets += frame.guides.flatMap { $0.snapRects(in: frame.rect) }
            }
        }
        let candidates = Set(document.nodes.filter { $0.visible && !$0.locked }.map(\.id))
        return InteractionContext(viewport: liveViewport, rects: rects, marqueeCandidates: candidates, snapTargets: snapTargets,
                                  movable: movable, selection: selection, tool: tool, spaceHeld: spaceHeld)
    }

    // MARK: Pointer input

    private func screenPoint(_ event: NSEvent) -> (NSPoint, Point) {
        let point = convert(event.locationInWindow, from: nil)
        return (point, Point(x: point.x, y: point.y))
    }

    private func modifiers(_ event: NSEvent) -> PointerModifiers {
        var result: PointerModifiers = []
        if event.modifierFlags.contains(.shift) { result.insert(.shift) }
        if event.modifierFlags.contains(.control) { result.insert(.control) }
        return result
    }

    private func pointerDown(_ event: NSEvent, button: PointerButton) {
        guard !isOverFloatingView(event) else { return }
        noteInput()
        commitPendingZoom()
        window?.makeFirstResponder(self)
        let (screen, point) = screenPoint(event)
        let wasBusy = !interaction.isIdle
        // The Annotate tool pins to the deepest layer under the pointer, wherever the selection is.
        let hit = hitTarget(at: screen, deep: tool == .annotate || event.modifierFlags.contains(.command))
        // A press anywhere but on a marker collapses the expanded annotation; panning leaves it open.
        var onMarker = false
        if case .annotation = hit { onMarker = true }
        if annotation != nil, !onMarker, button == .primary, tool != .hand, !spaceHeld { host?.canvasCollapseAnnotation() }
        let effects = interaction.pointerDown(at: point, hit: hit, button: button, modifiers: modifiers(event),
                                              clickCount: event.clickCount, context: interactionContext())
        if wasBusy { settlePan() }
        // A press on an already selected entity table chooses the row under it.
        if button == .primary, tool == .move, !spaceHeld, event.clickCount == 1, case .node(let id) = hit, selection == [id],
           let cell = cell(of: id, at: worldPoint(screen)) {
            if case .field(let field, _) = cell { host?.canvasSelectField(id, field) } else { host?.canvasSelectField(id, nil) }
        }
        apply(effects)
    }

    private func pointerDragged(_ event: NSEvent) {
        noteInput()
        let effects = interaction.pointerDragged(to: screenPoint(event).1, modifiers: modifiers(event), context: interactionContext())
        apply(effects)
        updateInsertTarget(effects, freely: event.modifierFlags.contains(.control))
    }

    private func pointerUp(_ event: NSEvent) {
        endGesture(interaction.pointerUp(at: screenPoint(event).1, context: interactionContext()))
    }

    /// Finds the connector the one layer being moved is over.
    private func updateInsertTarget(_ effects: [InteractionEffect], freely: Bool) {
        var next: (layer: String, connector: String)?
        for case .moveNodes(let origins) in effects where origins.count == 1 && !freely {
            let id = origins.first!.key
            next = index.worldRect(id).flatMap { ConnectorEditing.insertTarget(for: id, at: $0, in: gestureIndex, scale: liveViewport.scale) }.map { (id, $0) }
        }
        guard next?.connector != insertTarget?.connector || next?.layer != insertTarget?.layer else { return }
        insertTarget = next
        refreshOverlay()
    }

    private func endGesture(_ effects: [InteractionEffect]) {
        apply(effects)
        settlePan()
    }

    private func settlePan() {
        guard gesturePanned else { return }
        gesturePanned = false
        restingCursor.set()
        settleViewport()
    }

    override func mouseDown(with event: NSEvent) { pointerDown(event, button: .primary) }
    override func mouseDragged(with event: NSEvent) { pointerDragged(event) }
    override func mouseUp(with event: NSEvent) { pointerUp(event) }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else { super.otherMouseDown(with: event); return }
        pointerDown(event, button: .middle)
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard event.buttonNumber == 2 else { super.otherMouseDragged(with: event); return }
        pointerDragged(event)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { super.otherMouseUp(with: event); return }
        pointerUp(event)
    }

    override func mouseMoved(with event: NSEvent) {
        if isOverFloatingView(event) { setHover(nil); return }
        if spaceHeld, !gesturePanned { NSCursor.openHand.set() }
        let screen = screenPoint(event).0
        let next: String?
        var connectable: String?
        switch hitTarget(at: screen, deep: event.modifierFlags.contains(.command)) {
        case .node(let id):
            next = id
            // Inside a container the connection points are those of the layer a connector end would attach to.
            connectable = index.node(id)?.shape?.kind.isContainer == true
                ? ConnectorEditing.target(id, in: DesignHitTest.path(at: worldPoint(screen), in: document, tolerance: 5 / liveViewport.scale), index: index)
                : id
        case .label(let id): next = id
        case .connectionPoint(let id, _): next = id
        case .connectorHandle(let id, _), .connectorLabel(let id, _): next = id
        case .interactionHandle(let id), .interactionEnd(let id, _): next = id
        case .handle, .empty, .annotation: next = nil
        }
        updateConnecting(connectable ?? next, at: screen)
        setHover(next)
    }

    /// The hovered layer shows its connection points; they stay while the pointer moves out to them, past the layer's edge and
    /// over the layers it is in.
    private func updateConnecting(_ hovered: String?, at screen: NSPoint) {
        if let connecting, hovered != connecting, let box = index.worldRect(connecting),
           hovered == nil || index.ancestry(of: connecting).contains(hovered!) || index.node(hovered!)?.connector?.attached(to: connecting) == true {
            // Out to the points too, which a rotated shape puts past its rectangle.
            let rect = Rect.union([box] + ConnectorEditing.connectionPoints(of: connecting, in: index, scale: liveViewport.scale)
                .map { Rect(x: $0.point.x, y: $0.point.y, width: 0, height: 0) })!
            if CanvasOverlay.screenRect(rect, viewport: liveViewport)
                .insetBy(dx: -ConnectorEditing.connectionPointOffset - 8, dy: -ConnectorEditing.connectionPointOffset - 8).contains(screen) { return }
        }
        guard connecting != hovered else { return }
        connecting = hovered
        refreshOverlay()
    }

    override func mouseExited(with event: NSEvent) { setHover(nil); updateConnecting(nil, at: NSPoint(x: -1e9, y: -1e9)) }

    private func setHover(_ id: String?) {
        guard hover != id else { return }
        showHover(id)
        host?.canvasHover(id)
    }

    /// Outlines the layer hovered in the layers panel.
    func showHover(_ id: String?) {
        guard hover != id else { return }
        hover = id
        refreshOverlay()
    }

    private func apply(_ effects: [InteractionEffect]) {
        for effect in effects {
            switch effect {
            case .select(let next):
                report(next)
            case .beginGesture(let name):
                gestureIndex = index
                host?.canvasBeginGesture(name)
            case .moveNodes(let origins):
                host?.canvasMove(origins)
            case .resize(let id, let rect):
                host?.canvasResize(id, to: rect)
            case .endGesture:
                if let target = insertTarget {
                    insertTarget = nil
                    host?.canvasInsert(target.layer, into: target.connector)
                }
                host?.canvasEndGesture()
            case .beginConnector(let drag):
                host?.canvasBeginConnector(drag)
            case .dragConnector(let drag, let point, let constrained, let freely):
                host?.canvasDragConnector(drag, to: point, scale: liveViewport.scale, constrained: constrained, freely: freely)
            case .endConnector(let drag):
                host?.canvasEndConnector(drag, scale: liveViewport.scale)
            case .cancelConnector:
                host?.canvasCancelConnector()
            case .marquee(let rect):
                marquee = rect
                refreshOverlay()
            case .guides(let next):
                guides = next
                refreshOverlay()
            case .pan(let next):
                if !gesturePanned { gesturePanned = true; NSCursor.closedHand.set() }
                setLiveViewport(next, zooming: false)
            case .focus(let id):
                host?.canvasFocus(id)
            case .enter(let id, let point):
                if index.node(id)?.type == .connector { host?.canvasAddLabel(id, at: point); continue }
                if index.node(id)?.type == .entityTable { editCell(of: id, at: point) }
                else if let child = DesignHitTest.enter(id, at: point, in: document) { report([child]) }
            case .create(let type, let rect, let clicked):
                host?.canvasCreate(type, in: rect, clicked: clicked)
            case .toggleAnnotation(let id):
                host?.canvasToggleAnnotation(id)
            case .annotate(let node, let point):
                host?.canvasAnnotate(node, at: point)
            case .dragLink(let link, let point):
                linkDrag = (link, point)
                refreshOverlay()
            case .endLink(let link, let point):
                linkDrag = nil
                host?.canvasLink(link, to: InteractionLines.destination(at: point, in: document))
                refreshOverlay()
            case .cancelLink:
                linkDrag = nil
                refreshOverlay()
            }
        }
    }

    // MARK: Scroll and zoom

    override func scrollWheel(with event: NSEvent) {
        guard !isOverFloatingView(event) else { return }
        noteInput()
        stopAnimation()
        // A line-based mouse wheel reports about one unit per notch; trackpads report points.
        let delta = CanvasGeometry.wheelDelta(Point(x: event.scrollingDeltaX, y: event.scrollingDeltaY),
                                              precise: event.hasPreciseScrollingDeltas)
        let viewport = liveViewport
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
            let point = convert(event.locationInWindow, from: nil)
            let scale = CanvasGeometry.wheelZoomScale(viewport.scale, deltaY: delta.y)
            setLiveViewport(CanvasGeometry.zoomAt(viewport, point: Point(x: point.x, y: point.y), scale: scale), zooming: true)
        } else {
            setLiveViewport(Viewport(x: viewport.x + delta.x, y: viewport.y + delta.y, scale: viewport.scale), zooming: false)
        }
        settleSoon()
    }

    override func magnify(with event: NSEvent) {
        magnify(by: event.magnification, at: convert(event.locationInWindow, from: nil), phase: event.phase)
    }

    /// A pinch zooms as a transform until it ends, or until 150ms pass without another magnify event.
    func magnify(by magnification: Double, at point: NSPoint, phase: NSEvent.Phase) {
        noteInput()
        stopAnimation()
        let viewport = liveViewport
        setLiveViewport(CanvasGeometry.zoomAt(viewport, point: Point(x: point.x, y: point.y), scale: viewport.scale * (1 + magnification)),
                        zooming: true)
        if !phase.isDisjoint(with: [.ended, .cancelled]) {
            settleWork?.cancel()
            settleViewport()
        } else {
            settleSoon()
        }
    }

    // MARK: Keyboard

    static let toolKeys: [String: CanvasTool] = ["v": .move, "h": .hand, "f": .frame, "r": .rectangle, "o": .ellipse, "t": .text, "l": .connector,
                                                 "c": .annotate]

    override func keyDown(with event: NSEvent) {
        guard window?.firstResponder === self else { super.keyDown(with: event); return }
        noteInput()
        let flags = event.modifierFlags.intersection([.command, .shift, .control, .option])
        let plain = flags.subtracting(.shift).isEmpty
        let action: () -> Void
        // Tool letters follow the typed character, not the physical key, so other layouts work.
        if flags.isEmpty, let letter = event.charactersIgnoringModifiers?.lowercased(), let next = Self.toolKeys[letter] {
            action = { self.host?.canvasToolChanged(next) }
        } else {
            switch event.keyCode {
            case 49: action = { self.spaceHeld = true }
            // Esc collapses an expanded annotation first, and otherwise selects the parent layer.
            case 53 where escapeConnector(): return
            case 53: action = { if self.annotation != nil { self.host?.canvasCollapseAnnotation() } else { self.selectParent() } }
            case 36 where flags.isEmpty: action = { self.selectChildren() }
            case 51, 117:
                guard flags.isEmpty, !selection.isEmpty, interaction.isIdle else { super.keyDown(with: event); return }
                action = { self.host?.canvasDelete(self.selection) }
            case 0 where flags == .command: action = { self.selectAllSiblings() }
            case 18 where flags == .shift: action = { self.host?.canvasCommand(.fitAll) }
            case 19 where flags == .shift: action = { self.host?.canvasCommand(.zoomToSelection) }
            case 29 where flags == .shift: action = { self.host?.canvasCommand(.actualSize) }
            case 123, 124, 125, 126:
                guard plain, !selection.isEmpty, interaction.isIdle else { super.keyDown(with: event); return }
                let step = flags.contains(.shift) ? 10.0 : 1.0
                let delta: Point
                switch event.keyCode {
                case 123: delta = Point(x: -step, y: 0)
                case 124: delta = Point(x: step, y: 0)
                case 125: delta = Point(x: 0, y: step)
                default: delta = Point(x: 0, y: -step)
                }
                action = { self.host?.canvasNudge(self.selection, by: delta) }
            default:
                super.keyDown(with: event)
                return
            }
        }
        commitPendingZoom()
        action()
    }

    // MARK: Dropping shapes

    /// The shape dragged over the canvas from the shape library; nil over the floating toolbar.
    private func draggedShape(_ sender: NSDraggingInfo) -> ShapeKind? {
        guard !floatingFrame.contains(convert(sender.draggingLocation, from: nil)) else { return nil }
        return sender.draggingPasteboard.data(forType: ShapeLibraryPanel.pasteboardType).flatMap { ShapeKind(rawValue: String(decoding: $0, as: UTF8.self)) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggedShape(sender) == nil ? [] : .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let kind = draggedShape(sender) else { return false }
        noteInput()
        commitPendingZoom()
        window?.makeFirstResponder(self)
        host?.canvasDropShape(kind, at: worldPoint(convert(sender.draggingLocation, from: nil)))
        return true
    }

    /// Esc while drawing or changing a connector, or dragging an interaction line, abandons it.
    private func escapeConnector() -> Bool {
        guard let effects = interaction.escape() else { return false }
        apply(effects)
        refreshOverlay()
        return true
    }

    // MARK: Context menu

    override func menu(for event: NSEvent) -> NSMenu? {
        guard interaction.isIdle, tool == .move || tool == .connector, !isOverFloatingView(event) else { return nil }
        let screen = screenPoint(event).0
        let id: String
        var waypoint: Int?
        switch hitTarget(at: screen) {
        case .connectorHandle(let connector, let kind):
            id = connector
            if case .waypoint(let number) = kind { waypoint = number }
        case .connectorLabel(let connector, _): id = connector
        case .node(let node) where index.node(node)?.type == .connector: id = node
        default: return nil
        }
        if selection != [id] { report([id]) }
        return host?.canvasConnectorMenu(id, waypoint: waypoint, at: worldPoint(screen))
    }

    // MARK: Edit menu

    // The Edit menu's Cut, Copy, and Paste reach these only while the canvas has focus; a focused text field takes them first.
    @objc func copy(_ sender: Any?) { host?.canvasCopy(selection, cut: false) }
    @objc func cut(_ sender: Any?) { host?.canvasCopy(selection, cut: true) }
    @objc func paste(_ sender: Any?) { commitPendingZoom(); host?.canvasPaste() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): return !selection.isEmpty && interaction.isIdle
        case #selector(cut(_:)): return !selection.isEmpty && interaction.isIdle && host?.canvasCanRestructure(selection) == true
        case #selector(paste(_:)): return interaction.isIdle && host?.canvasCanPaste == true
        default: return true
        }
    }

    private func report(_ next: Set<String>) {
        selection = next
        host?.canvasSelect(next)
        refreshOverlay()
    }

    /// VoiceOver pressed a layer element: select it as a click would.
    func selectFromAccessibility(_ id: String) {
        guard index.contains(id) else { return }
        commitPendingZoom()
        report([id])
        NSAccessibility.post(element: self, notification: .selectedChildrenChanged)
    }

    /// Esc selects the parent layer, or clears the selection at the top level.
    private func selectParent() {
        report(Set(selection.compactMap { document.parentID(of: $0) ?? nil }))
    }

    /// Return selects the children of the selected containers.
    private func selectChildren() {
        let children = selection.flatMap { id in (document.node(id)?.children ?? []).filter(\.visible).map(\.id) }
        if !children.isEmpty { report(Set(children)) }
    }

    /// ⌘A selects every layer at the level of the current selection (the top level when nothing is selected).
    private func selectAllSiblings() {
        let parent = selection.first.flatMap { document.parentID(of: $0) ?? nil }
        let siblings = parent.flatMap { document.node($0)?.children } ?? document.nodes
        report(Set(siblings.filter { $0.visible && !$0.locked }.map(\.id)))
    }

    // MARK: Cursor

    override func resetCursorRects() {
        let cursor: NSCursor
        if tool == .hand || spaceHeld { cursor = .openHand } else if tool.creates != nil || tool == .annotate || tool == .connector { cursor = .crosshair } else { return }
        // The four strips around the floating toolbar, so the pointer stays an arrow over it.
        let (b, f) = (bounds, floatingFrame)
        for rect in [CGRect(x: b.minX, y: b.minY, width: b.width, height: f.minY - b.minY),
                     CGRect(x: b.minX, y: f.maxY, width: b.width, height: b.maxY - f.maxY),
                     CGRect(x: b.minX, y: f.minY, width: f.minX - b.minX, height: f.height),
                     CGRect(x: f.maxX, y: f.minY, width: b.maxX - f.maxX, height: f.height)] where rect.width > 0 && rect.height > 0 {
            addCursorRect(rect, cursor: cursor)
        }
    }

    private var restingCursor: NSCursor { tool == .hand || spaceHeld ? .openHand : tool.creates != nil || tool == .annotate || tool == .connector ? .crosshair : .arrow }

    override func keyUp(with event: NSEvent) {
        if window?.firstResponder !== self { super.keyUp(with: event); return }
        if event.keyCode == 49 { spaceHeld = false } else { super.keyUp(with: event) }
    }
}

final class CanvasFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// A layer on the canvas as VoiceOver sees it; pressing it selects the layer.
final class CanvasLayerElement: NSAccessibilityElement {
    let id: String
    private weak var canvas: FudehandCanvasView?

    init(id: String, canvas: FudehandCanvasView) {
        self.id = id
        self.canvas = canvas
        super.init()
        setAccessibilityParent(canvas)
        setAccessibilityRole(.layoutItem)
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated {
            guard let canvas else { return false }
            canvas.selectFromAccessibility(id)
            return true
        }
    }
}

/// An annotation marker as VoiceOver sees it; pressing it expands or collapses the thread.
final class CanvasAnnotationElement: NSAccessibilityElement {
    let id: String
    private weak var canvas: FudehandCanvasView?

    init(id: String, canvas: FudehandCanvasView) {
        self.id = id
        self.canvas = canvas
        super.init()
        setAccessibilityParent(canvas)
        setAccessibilityRole(.button)
    }

    override func accessibilityPerformPress() -> Bool {
        MainActor.assumeIsolated {
            guard let canvas else { return false }
            canvas.host?.canvasToggleAnnotation(id)
            return true
        }
    }
}

extension FudehandCanvasView: NSMenuItemValidation {}
