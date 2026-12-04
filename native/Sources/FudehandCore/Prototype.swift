import Foundation

/// The rules of prototype playback, independent of rendering: where playback starts, which layer a click reaches, how
/// scrolling, layer states, overlays, and visibility toggles change what is shown, when animations and timed interactions start,
/// and how going to a frame and going back move through the frames shown so far.
public enum Prototype {
    /// Only a top-level frame can be a destination (hidden ones too: playback shows them); an interaction pointing anywhere else does nothing.
    public static func frame(_ id: String, in document: DesignDocument) -> DesignNode? {
        document.nodes.first { $0.id == id && $0.type == .frame }
    }

    /// Checks that every interaction in `node` and its children points at something that exists: a top-level frame of `document`
    /// for navigate and open-overlay, layers of `document` for toggle-visibility, play-animation, the timer actions, the animation-end and timer-end triggers, and timer rotations. Edits by the Agent are checked this way; a
    /// project file may still hold an interaction whose frame or layer was deleted later, and playback skips it.
    public static func checkDestinations(of node: DesignNode, in document: DesignDocument) throws {
        for (index, interaction) in node.interactions.enumerated() {
            let path = node.interactions.count == 1 ? "interaction" : "interaction[\(index)]"
            switch interaction.trigger {
            case .animationEnd(let layer), .timerEnd(let layer):
                if document.node(layer) == nil { throw DesignError("Layer \(node.id): \(path).layer \(layer) is not a layer") }
            case .click, .delay: break
            }
            switch interaction.action {
            case .navigate(let destination, _), .openOverlay(let destination, _, _):
                if frame(destination, in: document) == nil {
                    throw DesignError("Layer \(node.id): \(path).destination \(destination) is not a top-level frame")
                }
            case .toggleVisibility(let targets), .playAnimation(let targets), .timer(_, let targets):
                if let missing = targets.first(where: { document.node($0) == nil }) {
                    throw DesignError("Layer \(node.id): \(path).targets includes \(missing), which is not a layer")
                }
            case .back, .closeOverlay: break
            }
        }
        if let timer = node.timerRotation?.timer, document.node(timer) == nil {
            throw DesignError("Layer \(node.id): timerRotation.timer \(timer) is not a layer")
        }
        for child in node.children { try checkDestinations(of: child, in: document) }
    }

    /// The frame playback starts from: the top-level frame holding the selection (the topmost one when several do), otherwise the first top-level frame.
    public static func startFrame(in document: DesignDocument, selection: Set<String>) -> String? {
        let frames = document.nodes.filter { $0.type == .frame }
        let selected = Set(selection.compactMap { document.ancestry(of: $0).first })
        return (frames.last { selected.contains($0.id) } ?? frames.first)?.id
    }

    /// A layer under a point, with its rectangle relative to the frame's top-left corner.
    public struct Hit: Equatable {
        public let node: DesignNode
        public let rect: Rect
    }

    /// The chain from `frame` down to the topmost visible layer under `point` (relative to the frame's top-left corner). Hidden
    /// layers and everything inside them are never hit, a layer clipped away by a frame cannot be hit, and a group is only hit
    /// through its children. Empty when the point is outside the frame.
    public static func hits(in frame: DesignNode, at point: Point) -> [Hit] {
        guard Rect(x: 0, y: 0, width: frame.width, height: frame.height).contains(point) else { return [] }
        func path(_ node: DesignNode, _ origin: Point) -> [Hit]? {
            let rect = Rect(x: origin.x, y: origin.y, width: node.width, height: node.height)
            // A connector is hit on its line, not across its bounding box.
            if node.type == .connector {
                return DesignHitTest.hits(node, at: Point(x: point.x - rect.x, y: point.y - rect.y), 4) ? [Hit(node: node, rect: rect)] : nil
            }
            let inside = node.covers(Point(x: point.x - origin.x, y: point.y - origin.y))
            if node.type == .frame, node.clipsContent, !inside { return nil }
            for child in node.children.reversed() where child.visible {
                if let below = path(child, Point(x: origin.x + child.x, y: origin.y + child.y)) { return [Hit(node: node, rect: rect)] + below }
            }
            return inside && node.type != .group ? [Hit(node: node, rect: rect)] : nil
        }
        return path(frame, Point(x: 0, y: 0)) ?? []
    }

    /// The layer that answers a click at `point`: the topmost hit layer if it has a click interaction, otherwise its nearest ancestor that has one, up to the frame itself.
    public static func responder(in frame: DesignNode, at point: Point) -> DesignNode? {
        hits(in: frame, at: point).last { answersClicks($0.node) }?.node
    }

    static func answersClicks(_ node: DesignNode) -> Bool { node.interactions.contains { $0.trigger == .click } }

    /// How far `frame`'s content can scroll: the extent of its visible children that do not stay fixed (plus the auto layout
    /// padding after them) beyond the frame's size, along its scroll direction only.
    public static func scrollRange(of frame: DesignNode) -> Size {
        guard frame.type == .frame, frame.scroll != .none else { return Size(width: 0, height: 0) }
        let content = frame.children.filter { $0.visible && !$0.fixedOnScroll }
        let right = (content.map { $0.x + $0.width }.max() ?? 0) + (frame.layout?.padding.right ?? 0)
        let bottom = (content.map { $0.y + $0.height }.max() ?? 0) + (frame.layout?.padding.bottom ?? 0)
        return frame.scroll == .vertical ? Size(width: 0, height: max(0, bottom - frame.height))
            : Size(width: max(0, right - frame.width), height: 0)
    }

    /// `node` as playback shows it: toggled layers shown or hidden, the content of scrolled frames moved by their offset while
    /// layers fixed on scroll stay put above it, and layers in a state drawn with that state's look.
    public static func playback(_ node: DesignNode, scroll: [String: Point] = [:], visibility: [String: Bool] = [:],
                                styles: [String: LayerStyle] = [:]) -> DesignNode {
        var result = node
        if let visible = visibility[node.id] { result.visible = visible }
        if let style = styles[node.id] {
            if let fill = style.fill { result.fill = fill }
            if let opacity = style.opacity { result.opacity = opacity }
        }
        result.children = node.children.map { playback($0, scroll: scroll, visibility: visibility, styles: styles) }
        if node.type == .frame, node.scroll != .none {
            let offset = scroll[node.id] ?? Point(x: 0, y: 0)
            var content: [DesignNode] = [], fixed: [DesignNode] = []
            for var child in result.children {
                if child.fixedOnScroll { fixed.append(child); continue }
                child.x -= offset.x
                child.y -= offset.y
                content.append(child)
            }
            result.children = content + fixed
        }
        return result
    }

    /// The look of a layer while hovered and while pressed; pressed applies on top of hover.
    public static func style(of node: DesignNode, hovered: Bool, pressed: Bool) -> LayerStyle? {
        guard let states = node.states else { return nil }
        var style = LayerStyle()
        for layer in [hovered ? states.hover : nil, pressed ? states.pressed : nil].compactMap({ $0 }) {
            if let fill = layer.fill { style.fill = fill }
            if let opacity = layer.opacity { style.opacity = opacity }
        }
        return style == LayerStyle() ? nil : style
    }

    /// The id of the scrim drawn below an overlay frame.
    public static func scrimID(_ frame: String) -> String { "prototype.scrim.\(frame)" }

    /// Where an overlay of `size` sits over a frame of `stage` size: centered, along the bottom edge (centered horizontally), or
    /// with its top-left corner at the bottom-left of the layer that opened it; always kept inside the frame where it fits.
    public static func overlayOrigin(_ position: OverlayPosition, size: Size, stage: Size, trigger: Rect) -> Point {
        let x: Double, y: Double
        switch position {
        case .center: (x, y) = ((stage.width - size.width) / 2, (stage.height - size.height) / 2)
        case .bottom: (x, y) = ((stage.width - size.width) / 2, stage.height - size.height)
        case .belowTrigger: (x, y) = (trigger.minX, trigger.maxY)
        }
        func clamp(_ value: Double, _ length: Double, _ limit: Double) -> Double { max(0, min(value, limit - length)) }
        return Point(x: clamp(x, size.width, stage.width), y: clamp(y, size.height, stage.height))
    }
}

/// An overlay open in the prototype window: a top-level frame shown over the frame on show, and how it was opened.
public struct PrototypeOverlay: Equatable {
    public let frame: String
    public let settings: OverlaySettings
    public let transition: PrototypeTransition
    /// The rectangle of the layer that opened it, in the coordinates of the frame on show.
    public let trigger: Rect
    public init(frame: String, settings: OverlaySettings, transition: PrototypeTransition, trigger: Rect) {
        self.frame = frame; self.settings = settings; self.transition = transition; self.trigger = trigger
    }
}

/// A layer's animation in this playback: when it was started (its own delay counts from then), or nil while it waits for an
/// interaction to play it. `frame` is the top-level frame on show that holds the layer.
public struct AnimationRun: Equatable {
    public let animation: LayerAnimation
    public let start: Double?
    public let frame: String
    public init(animation: LayerAnimation, start: Double?, frame: String) { self.animation = animation; self.start = start; self.frame = frame }
}

/// One playback session in the preview window: the frame shown, the frames that led to it, the overlays open over it, the
/// scroll offsets and visibility toggles of this playback, its animations, and the interactions waiting for their time, none of
/// which touch the design document. The window passes the time in with `advance`, then takes the changes one at a time with `next`.
public struct PrototypePlayer: Equatable {
    /// A move from one frame to another, played with `transition`; `reversed` plays it backwards, as going back does.
    public struct Step: Equatable {
        public let from: String
        public let to: String
        public let transition: PrototypeTransition
        public let reversed: Bool
        public init(from: String, to: String, transition: PrototypeTransition, reversed: Bool) {
            self.from = from; self.to = to; self.transition = transition; self.reversed = reversed
        }
    }

    /// What an interaction changed, for the window to show.
    public enum Effect: Equatable {
        case move(Step)
        case openOverlay(PrototypeOverlay)
        case closeOverlay(PrototypeOverlay)
        case toggle
        case play
        case timer
    }

    /// The layers under a point in the frame that takes input: the one answering a click and the one showing states.
    public struct Target: Equatable {
        public var responder: Prototype.Hit?
        public var styled: String?
        /// The point is outside the topmost overlay, where a click may close it.
        public var outside: Bool
        public init(responder: Prototype.Hit? = nil, styled: String? = nil, outside: Bool = false) {
            self.responder = responder; self.styled = styled; self.outside = outside
        }
    }

    /// Something due at a time while `frame` is on show.
    private struct Pending: Equatable {
        enum Event: Equatable {
            case interaction(DesignInteraction, layer: String)
            case animationEnd(layer: String)
            case timerEnd(layer: String)
        }
        let due: Double
        let event: Event
        let frame: String
    }

    /// An action set off and not yet performed; `trigger` is the rectangle of its layer in stage coordinates. `frame` is the
    /// top-level frame whose closing cancels it: set for delays and ends of animations and timers, not for the rest of a clicked list.
    private struct Queued: Equatable {
        let action: InteractionAction
        let trigger: Rect
        let frame: String?
    }

    private struct Visit: Equatable {
        let frame: String
        /// The transition that left this frame for the next one; going back plays it in reverse.
        let transition: PrototypeTransition
    }

    public private(set) var current: String
    private var history: [Visit] = []
    /// Bottom to top.
    public private(set) var overlays: [PrototypeOverlay] = []
    /// An overlay playing its closing transition: still rendered, on top, but it no longer takes input.
    public private(set) var closing: PrototypeOverlay?
    /// By scrolling frame id.
    public private(set) var scrollOffsets: [String: Point] = [:]
    /// Layers whose visibility a toggle changed, by id.
    public private(set) var visibility: [String: Bool] = [:]
    /// Set while a transition plays: clicks in the meantime are ignored, so a transition is never cut short or queued, and
    /// queued actions wait for its end.
    public private(set) var isTransitioning = false
    /// The animations of the layers on show, by layer id.
    public private(set) var runs: [String: AnimationRun] = [:]
    /// The timers of the frames on show, by layer id, hidden or not.
    public private(set) var timers: [String: TimerRun] = [:]
    /// When each frame on show has appeared (its transition over), which starts its text and image sequences.
    private var frameStarts: [String: Double] = [:]
    /// When a toggle last showed each layer; its text and image sequences start then.
    private var shownAt: [String: Double] = [:]
    private var pending: [Pending] = []
    private var queue: [Queued] = []
    /// The time as of the last `advance`, in seconds on the window's clock.
    public private(set) var now = 0.0

    public init(start: String) { current = start }

    // MARK: What is shown

    /// The frame on show and the open overlays (with the closing one when `includingClosing`), bottom to top. Overlays whose
    /// frame was deleted are left out.
    private func placed(in document: DesignDocument, includingClosing: Bool = false) -> [(overlay: PrototypeOverlay?, frame: DesignNode)] {
        guard let base = Prototype.frame(current, in: document) else { return [] }
        let shown = overlays + (includingClosing ? [closing].compactMap { $0 } : [])
        return [(nil, base)] + shown.compactMap { overlay in Prototype.frame(overlay.frame, in: document).map { (overlay, $0) } }
    }

    /// The frames of `placed` as laid out at `now` (as stored when nil), each paired with its origin on the stage.
    private func laidOut(in document: DesignDocument, includingClosing: Bool = false, at now: Double?,
                         measure: TextMeasure) -> [(overlay: PrototypeOverlay?, frame: DesignNode, origin: Point)] {
        let placed = placed(in: document, includingClosing: includingClosing)
        guard let base = placed.first?.frame else { return [] }
        let stage = Size(width: base.width, height: base.height)
        return placed.map { item in
            let frame = now.map { laidOut(item.frame, at: $0, measure: measure) } ?? item.frame
            let origin = item.overlay.map {
                Prototype.overlayOrigin($0.settings.position, size: Size(width: frame.width, height: frame.height), stage: stage, trigger: $0.trigger)
            }
            return (item.overlay, frame, origin ?? Point(x: 0, y: 0))
        }
    }

    private func tree(_ frame: DesignNode, styles: [String: LayerStyle] = [:]) -> DesignNode {
        Prototype.playback(frame, scroll: scrollOffsets, visibility: visibility, styles: styles)
    }

    /// `frame` with the toggles of this playback applied; a frame on show is visible whatever its own setting.
    private func toggled(_ frame: DesignNode) -> DesignNode {
        var result = Prototype.playback(frame, visibility: visibility)
        result.visible = true
        return result
    }

    /// `frame` with its text sequences and timers showing their texts of `now` and the layout run again; unchanged when it has none.
    private func laidOut(_ frame: DesignNode, at now: Double, measure: TextMeasure) -> DesignNode {
        guard let start = frameStarts[frame.id] else { return frame }
        let texts = timers.filter { $0.value.frame == frame.id }.mapValues { $0.timer.text(at: $0.elapsed(at: now)) }
        guard !texts.isEmpty || TextSequence.containsSequences(frame) else { return frame }
        let shown = toggled(frame)
        guard !texts.isEmpty || TextSequence.hasSequences(in: shown) else { return frame }
        return TextSequence.playing(shown, at: now, start: start, shown: shownAt, texts: texts, measure: measure)
    }

    /// The layers to render, bottom to top: the frame on show at the origin, then for each overlay its scrim (when it has a
    /// background) covering the frame on show, and the overlay frame at its origin; an overlay that is closing stays on top until
    /// its transition ends. All are visible whatever their own setting. With `sequencesAt`, text sequences and timers show
    /// their texts of that time, with the layout run again (before scrolling moves the content). Input goes by the layout of `now`.
    public func scene(in document: DesignDocument, styles: [String: LayerStyle] = [:], sequencesAt now: Double? = nil,
                      measure: TextMeasure = { _, _ in Size(width: 0, height: 0) }) -> [DesignNode] {
        guard let base = Prototype.frame(current, in: document) else { return [] }
        return laidOut(in: document, includingClosing: true, at: now, measure: measure).flatMap { item -> [DesignNode] in
            var frame = tree(item.frame, styles: styles)
            frame.x = item.origin.x
            frame.y = item.origin.y
            frame.visible = true
            guard let background = item.overlay?.settings.background else { return [frame] }
            var scrim = DesignNode(id: Prototype.scrimID(item.frame.id), type: .rectangle, width: base.width, height: base.height)
            scrim.fill = background
            return [scrim, frame]
        }
    }

    /// The hit chain in the topmost frame as laid out at `now` (with rectangles in stage coordinates), or nil when the point is outside the topmost
    /// overlay, where nothing below takes input.
    private func hits(at point: Point, in document: DesignDocument, measure: TextMeasure) -> [Prototype.Hit]? {
        guard let top = laidOut(in: document, at: now, measure: measure).last else { return [] }
        let local = point - top.origin
        if top.overlay != nil, !Rect(x: 0, y: 0, width: top.frame.width, height: top.frame.height).contains(local) { return nil }
        return Prototype.hits(in: tree(top.frame), at: local).map { Prototype.Hit(node: $0.node, rect: $0.rect.offsetBy(top.origin)) }
    }

    public func target(at point: Point, in document: DesignDocument,
                       measure: TextMeasure = { _, _ in Size(width: 0, height: 0) }) -> Target {
        guard let chain = hits(at: point, in: document, measure: measure) else { return Target(outside: true) }
        return Target(responder: chain.last { Prototype.answersClicks($0.node) }, styled: chain.last { $0.node.states != nil }?.node.id)
    }

    // MARK: Input

    /// A click at `point` in stage coordinates (the frame on show's top-left is the origin); returns what the first of the layer's
    /// click interactions to change anything changed (`next` performs the rest), or nil when the click does nothing.
    /// With an overlay open, only that overlay takes clicks; a click outside it closes it when its settings say so.
    public mutating func click(at point: Point, in document: DesignDocument,
                               measure: TextMeasure = { _, _ in Size(width: 0, height: 0) }) -> Effect? {
        guard !isTransitioning else { return nil }
        guard let chain = hits(at: point, in: document, measure: measure) else {
            return overlays.last?.settings.closeOnOutsideClick == true ? closeOverlay() : nil
        }
        guard let responder = chain.last(where: { Prototype.answersClicks($0.node) }) else { return nil }
        for interaction in responder.node.interactions where interaction.trigger == .click {
            queue.append(Queued(action: interaction.action, trigger: responder.rect, frame: nil))
        }
        return next(in: document)
    }

    /// Performs queued actions until one changes something, and returns that; nil when none is left or a transition holds them up.
    public mutating func next(in document: DesignDocument) -> Effect? {
        while !isTransitioning, !queue.isEmpty {
            let item = queue.removeFirst()
            if let effect = perform(item.action, trigger: item.trigger, in: document) { return effect }
        }
        return nil
    }

    /// Performs an action; `trigger` is the rectangle of the layer that set it off, in stage coordinates.
    public mutating func perform(_ action: InteractionAction, trigger: Rect = Rect(x: 0, y: 0, width: 0, height: 0),
                                 in document: DesignDocument) -> Effect? {
        guard !isTransitioning else { return nil }
        switch action {
        case .navigate(let destination, let transition):
            guard let frame = Prototype.frame(destination, in: document) else { return nil }
            overlays = []
            history.append(Visit(frame: current, transition: transition))
            resetScroll(in: frame)
            return .move(begin(Step(from: current, to: destination, transition: transition, reversed: false), in: document))
        case .back:
            if !overlays.isEmpty { return closeOverlay() }
            // Frames deleted since they were shown are skipped.
            while let visit = history.popLast() {
                if Prototype.frame(visit.frame, in: document) != nil {
                    return .move(begin(Step(from: current, to: visit.frame, transition: visit.transition, reversed: true), in: document))
                }
            }
            return nil
        case .openOverlay(let destination, let settings, let transition):
            // A frame already on show cannot be opened over itself.
            guard let frame = Prototype.frame(destination, in: document), destination != current,
                  !overlays.contains(where: { $0.frame == destination }) else { return nil }
            let overlay = PrototypeOverlay(frame: destination, settings: settings, transition: transition, trigger: trigger)
            overlays.append(overlay)
            resetScroll(in: frame)
            isTransitioning = transition.animates
            appear(frame, after: transition.animates ? transition.duration : 0)
            return .openOverlay(overlay)
        case .closeOverlay:
            return closeOverlay()
        case .toggleVisibility(let targets):
            let before = animated(in: document), timersBefore = visibleTimers(in: document)
            var changed = false
            for id in Set(targets) {
                guard let node = document.node(id) else { continue }
                let visible = !(visibility[id] ?? node.visible)
                visibility[id] = visible
                if visible { shownAt[id] = now }
                changed = true
            }
            let after = animated(in: document)
            for id in before.keys where after[id] == nil { stop(id) }
            for (id, item) in after where before[id] == nil { start(id, item.animation, in: item.frame, at: now) }
            for (id, item) in visibleTimers(in: document) where timersBefore[id] == nil && item.timer.start == .appear {
                set(id, TimerRun(timer: item.timer, since: now, frame: item.frame))
            }
            return changed ? .toggle : nil
        case .playAnimation(let targets):
            let onShow = animated(in: document)
            var played = false
            for id in targets {
                guard let item = onShow[id] else { continue }
                play(id, item.animation, in: item.frame, at: now)
                played = true
            }
            return played ? .play : nil
        case .timer(let action, let targets):
            var changed = false
            for id in targets {
                guard document.node(id)?.text?.timer != nil, let run = timers[id] ?? newTimer(id, in: document) else { continue }
                let next: TimerRun
                switch action {
                case .start: next = TimerRun(timer: run.timer, since: now, frame: run.frame)
                case .pause: next = run.paused(at: now)
                case .resume:
                    if run.isRunning || run.timer.duration.map({ run.elapsed >= $0 }) == true { continue }
                    next = TimerRun(timer: run.timer, elapsed: run.elapsed, since: now, frame: run.frame)
                case .reset: next = TimerRun(timer: run.timer, frame: run.frame)
                }
                if next == timers[id] { continue }
                set(id, next)
                changed = true
            }
            return changed ? .timer : nil
        }
    }

    private mutating func closeOverlay() -> Effect? {
        guard let overlay = overlays.popLast() else { return nil }
        isTransitioning = overlay.transition.animates
        pending.removeAll { $0.frame == overlay.frame }
        queue.removeAll { $0.frame == overlay.frame }
        if isTransitioning { closing = overlay } else { forget(overlay.frame) }
        return .closeOverlay(overlay)
    }

    // MARK: Time

    /// Starts the frame on show and the open overlays from the beginning at `now`: their animations, text sequences, timers, and delays.
    public mutating func appear(at now: Double, in document: DesignDocument) {
        cancel()
        self.now = now
        for id in [current] + overlays.map(\.frame) {
            if let frame = Prototype.frame(id, in: document) { appear(frame, after: 0) }
        }
    }

    /// Stops everything that runs or waits: the window has closed.
    public mutating func cancel() {
        runs = [:]
        timers = [:]
        frameStarts = [:]
        pending = []
        queue = []
    }

    /// Moves the time on and queues what has come due, in order of time: delays, and the interactions that wait for an animation
    /// or timer that has ended. Whether their layer is visible makes no difference. What those set off in turn comes due at the next call.
    public mutating func advance(to now: Double, in document: DesignDocument,
                                 measure: TextMeasure = { _, _ in Size(width: 0, height: 0) }) {
        self.now = now
        let due = pending.filter { $0.due <= now }.enumerated().sorted { ($0.element.due, $0.offset) < ($1.element.due, $1.offset) }.map(\.element)
        guard !due.isEmpty else { return }
        pending.removeAll { $0.due <= now }
        for item in due {
            switch item.event {
            case .interaction(let interaction, let layer):
                // One edited or deleted since its frame appeared is left for the next time it does.
                guard document.node(layer)?.interactions.contains(interaction) == true else { continue }
                enqueue(interaction, of: layer, frame: item.frame, in: document, measure: measure)
            case .animationEnd(let ended):
                guard document.node(ended) != nil else { continue }
                enqueue(.animationEnd(layer: ended), in: document, measure: measure)
            case .timerEnd(let ended):
                guard document.node(ended)?.text?.timer != nil else { continue }
                if let run = timers[ended], let duration = run.timer.duration {
                    timers[ended] = TimerRun(timer: run.timer, elapsed: duration, frame: run.frame)
                }
                enqueue(.timerEnd(layer: ended), in: document, measure: measure)
            }
        }
    }

    /// Queues the interactions on show that `trigger` sets off.
    private mutating func enqueue(_ trigger: InteractionTrigger, in document: DesignDocument, measure: TextMeasure) {
        for frame in placed(in: document).map(\.frame) {
            DesignDocument(nodes: [frame]).forEach { node in
                for interaction in node.interactions where interaction.trigger == trigger {
                    enqueue(interaction, of: node.id, frame: frame.id, in: document, measure: measure)
                }
            }
        }
    }

    /// When the window must next call `advance`, or draw a text sequence's next item or a timer's next text; nil when nothing is to come.
    public func nextDue(in document: DesignDocument) -> Double? {
        let sequences = placed(in: document, includingClosing: true).compactMap { item in
            frameStarts[item.frame.id].flatMap { TextSequence.nextChange(in: toggled(item.frame), after: now, start: $0, shown: shownAt) }
        }
        let visible = timers.isEmpty ? [:] : visibleTimers(in: document)
        let changes = timers.compactMap { visible[$0.key] == nil ? nil : $0.value.nextChange(after: now) }
        return (pending.map(\.due) + sequences + changes).min()
    }

    /// The image sequences of the layers on show, by layer id.
    public func imageRuns(in document: DesignDocument) -> [String: ImageSequence.Run] {
        var result: [String: ImageSequence.Run] = [:]
        for item in placed(in: document, includingClosing: true) where ImageSequence.containsSequences(item.frame) {
            guard let start = frameStarts[item.frame.id] else { continue }
            result.merge(ImageSequence.runs(in: toggled(item.frame), start: start, shown: shownAt)) { $1 }
        }
        return result
    }

    private mutating func enqueue(_ interaction: DesignInteraction, of layer: String, frame: String, in document: DesignDocument, measure: TextMeasure) {
        let trigger = stageRect(of: layer, in: document, measure: measure) ?? Rect(x: 0, y: 0, width: 0, height: 0)
        queue.append(Queued(action: interaction.action, trigger: trigger, frame: frame))
    }

    /// The rectangle of a layer on show, in stage coordinates.
    private func stageRect(of id: String, in document: DesignDocument, measure: TextMeasure) -> Rect? {
        func find(_ node: DesignNode, _ origin: Point) -> Rect? {
            if node.id == id { return Rect(x: origin.x, y: origin.y, width: node.width, height: node.height) }
            return node.children.lazy.compactMap { find($0, Point(x: origin.x + $0.x, y: origin.y + $0.y)) }.first
        }
        for item in laidOut(in: document, at: now, measure: measure) {
            if let rect = find(tree(item.frame), item.origin) { return rect }
        }
        return nil
    }

    /// The visible layers on show that have an animation, by id, with the frame on show holding each.
    private func animated(in document: DesignDocument) -> [String: (animation: LayerAnimation, frame: String)] {
        var result: [String: (animation: LayerAnimation, frame: String)] = [:]
        for frame in placed(in: document).map(\.frame) {
            for (id, animation) in LayerAnimation.animated(in: toggled(frame)) { result[id] = (animation, frame.id) }
        }
        return result
    }

    /// The timers of the visible layers on show, by id, with the frame on show holding each.
    private func visibleTimers(in document: DesignDocument) -> [String: (timer: TextTimer, frame: String)] {
        var result: [String: (timer: TextTimer, frame: String)] = [:]
        func collect(_ node: DesignNode, _ frame: String) {
            guard node.visible else { return }
            if let timer = node.text?.timer { result[node.id] = (timer, frame) }
            for child in node.children { collect(child, frame) }
        }
        for frame in placed(in: document, includingClosing: true).map(\.frame) { collect(toggled(frame), frame.id) }
        return result
    }

    /// The layers on show that turn with a timer on show, by id.
    public func hands(in document: DesignDocument) -> [String: TimerHand] {
        guard !timers.isEmpty else { return [:] }
        var result: [String: TimerHand] = [:]
        for frame in placed(in: document, includingClosing: true).map(\.frame) {
            DesignDocument(nodes: [frame]).forEach { node in
                guard let rotation = node.timerRotation, document.node(rotation.timer)?.text?.timer != nil,
                      let run = timers[rotation.timer] else { return }
                result[node.id] = TimerHand(run: run, secondsPerTurn: rotation.secondsPerTurn)
            }
        }
        return result
    }

    /// A timer added to a layer on show since its frame appeared, standing at its start.
    private func newTimer(_ id: String, in document: DesignDocument) -> TimerRun? {
        guard let timer = document.node(id)?.text?.timer,
              let frame = placed(in: document).first(where: { DesignDocument(nodes: [$0.frame]).node(id) != nil })?.frame else { return nil }
        return TimerRun(timer: timer, frame: frame.id)
    }

    /// Changes a timer and, with it, when it ends.
    private mutating func set(_ id: String, _ run: TimerRun) {
        timers[id] = run
        pending.removeAll { $0.event == .timerEnd(layer: id) }
        if let end = run.end { pending.append(Pending(due: end, event: .timerEnd(layer: id), frame: run.frame)) }
    }

    /// A frame comes on show, its transition taking `wait` seconds: its animations, sequences, timers, and delays start after that.
    private mutating func appear(_ frame: DesignNode, after wait: Double) {
        let start = now + wait
        frameStarts[frame.id] = start
        for (id, animation) in LayerAnimation.animated(in: toggled(frame)) { self.start(id, animation, in: frame.id, at: start) }
        var visible: Set<String> = []
        func collect(_ node: DesignNode) { if node.visible { visible.insert(node.id); node.children.forEach(collect) } }
        collect(toggled(frame))
        DesignDocument(nodes: [frame]).forEach { node in
            if let timer = node.text?.timer {
                set(node.id, TimerRun(timer: timer, since: timer.start == .appear && visible.contains(node.id) ? start : nil, frame: frame.id))
            }
            for interaction in node.interactions {
                guard case .delay(let delay) = interaction.trigger else { continue }
                pending.append(Pending(due: start + delay, event: .interaction(interaction, layer: node.id), frame: frame.id))
            }
        }
    }

    /// A layer appears: its animation plays, or waits for an interaction to play it.
    private mutating func start(_ id: String, _ animation: LayerAnimation, in frame: String, at time: Double) {
        if animation.start == .appear { play(id, animation, in: frame, at: time) }
        else { runs[id] = AnimationRun(animation: animation, start: nil, frame: frame) }
    }

    private mutating func play(_ id: String, _ animation: LayerAnimation, in frame: String, at time: Double) {
        stop(id)
        runs[id] = AnimationRun(animation: animation, start: time, frame: frame)
        if let end = animation.endTime { pending.append(Pending(due: time + end, event: .animationEnd(layer: id), frame: frame)) }
    }

    private mutating func stop(_ id: String) {
        runs[id] = nil
        pending.removeAll { $0.event == .animationEnd(layer: id) }
    }

    /// A closed overlay is gone from the screen.
    private mutating func forget(_ frame: String) {
        runs = runs.filter { $0.value.frame != frame }
        timers = timers.filter { $0.value.frame != frame }
        frameStarts[frame] = nil
    }

    /// Scrolls the innermost scrolling frame under `point` that can move along `delta` (in content offset terms: positive moves
    /// further into the content), clamped to its range. A mouse wheel (`wheel`), which only turns vertically, scrolls a
    /// horizontal frame with its vertical delta; a trackpad's vertical swipe passes a horizontal frame by. Returns whether anything moved.
    public mutating func scroll(by delta: Point, at point: Point, wheel: Bool = false, in document: DesignDocument,
                                measure: TextMeasure = { _, _ in Size(width: 0, height: 0) }) -> Bool {
        guard let chain = hits(at: point, in: document, measure: measure) else { return false }
        let shown = DesignDocument(nodes: placed(in: document).suffix(1).map { laidOut($0.frame, at: now, measure: measure) })
        for hit in chain.reversed() where hit.node.type == .frame && hit.node.scroll != .none {
            // The hit chain holds playback copies; the range comes from the frame's children as laid out, not yet scrolled (with toggles applied).
            guard let original = shown.node(hit.node.id) else { continue }
            let range = Prototype.scrollRange(of: Prototype.playback(original, visibility: visibility))
            let amount = hit.node.scroll == .vertical ? delta.y : (wheel && delta.x == 0 ? delta.y : delta.x)
            let old = scrollOffsets[hit.node.id] ?? Point(x: 0, y: 0)
            var next = old
            if hit.node.scroll == .vertical { next.y = min(max(old.y + amount, 0), range.height) }
            else { next.x = min(max(old.x + amount, 0), range.width) }
            guard next != old else { continue }
            scrollOffsets[hit.node.id] = next
            return true
        }
        return false
    }

    /// A frame arrived at starts scrolled to the top, as do the frames inside it.
    private mutating func resetScroll(in frame: DesignNode) {
        DesignDocument(nodes: [frame]).forEach { scrollOffsets[$0.id] = nil }
    }

    /// Leaving a frame cancels everything it had running, waiting, or queued, and the frame arrived at appears.
    private mutating func begin(_ step: Step, in document: DesignDocument) -> Step {
        current = step.to
        isTransitioning = step.transition.animates
        cancel()
        if let frame = Prototype.frame(step.to, in: document) { appear(frame, after: isTransitioning ? step.transition.duration : 0) }
        return step
    }

    /// Called when the transition of the last step or overlay has finished playing.
    public mutating func finishTransition() {
        isTransitioning = false
        if let closing { forget(closing.frame) }
        closing = nil
    }
}
