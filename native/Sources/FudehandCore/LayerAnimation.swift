import Foundation

/// What a layer animation does. Entrances play when the layer's frame appears; loops keep going while it is on show; a progress
/// grows the layer from one edge and stays where it ends.
public enum AnimationType: String, Sendable, CaseIterable {
    case fadeIn = "fade-in", slideIn = "slide-in", scaleIn = "scale-in", spin, pulse, shimmer, move, progress

    public var isEntrance: Bool { self == .fadeIn || self == .slideIn || self == .scaleIn }

    /// Whether a layer of `type` takes this animation. A progress needs a size of the layer's own: a text's follows its contents,
    /// a group's its children, and a connector's its ends.
    public func supports(_ type: NodeType) -> Bool { self != .progress || ![.text, .group, .connector].contains(type) }
}

/// The side a slide-in comes in from, or the edge a progress grows from.
public enum AnimationEdge: String, Sendable, CaseIterable { case left, right, top, bottom }

/// What a pulse changes back and forth.
public enum PulseProperty: String, Sendable, CaseIterable { case scale, opacity }

/// What starts an animation: its layer appearing, or an interaction playing it; until then the layer waits in the animation's
/// starting state.
public enum AnimationStart: String, Sendable, CaseIterable { case appear, interaction }
/// The way a move goes.
public enum MoveDirection: String, Sendable, CaseIterable { case left, right, up, down }

/// A layer's animation in prototype playback. It only changes how the layer is shown while playing or previewing, never the
/// design document; the editing canvas and snapshots show the layer still.
public struct LayerAnimation: Equatable, Sendable {
    public var type: AnimationType
    /// Slide-in and progress only.
    public var from: AnimationEdge
    /// Slide-in: how far away, in pt, the layer starts. Move: how far it goes.
    public var distance: Double
    /// Move only.
    public var direction: MoveDirection
    /// Move only: whether it comes back within each cycle. Otherwise each cycle starts over from the layer's place, and the layer
    /// stays where the last one ends.
    public var alternate: Bool
    /// Pulse only.
    public var property: PulseProperty
    /// Progress only: how much of the layer shows at the start and at the end, 0 to 1.
    public var startRatio: Double
    public var endRatio: Double
    /// Seconds; one cycle for a loop.
    public var duration: Double
    /// Seconds before the first cycle.
    public var delay: Double
    public var easing: TransitionEasing
    /// How many times it plays; nil is forever.
    public var repeatCount: Int?
    public var start = AnimationStart.appear

    /// An animation of `type` with that type's defaults.
    public init(type: AnimationType) {
        self.type = type
        from = type == .progress ? .left : .bottom
        distance = type == .move ? 100 : 40
        direction = .right
        alternate = true
        property = .scale
        startRatio = 0
        endRatio = 1
        duration = type.isEntrance ? 0.3 : type == .shimmer ? 1.5 : type == .move ? 2 : 1
        delay = 0
        easing = type.isEntrance ? .easeOut : type == .pulse || type == .move ? .easeInOut : .linear
        repeatCount = type.isEntrance || type == .progress ? 1 : nil
    }

    /// Seconds from its start to its end; nil when it repeats forever.
    public var endTime: Double? { repeatCount.map { delay + duration * Double($0) } }

    public static let maximumDuration = 60.0
    public static let maximumDelay = 60.0
    public static let maximumDistance = 10_000.0
    public static let maximumRepeat = 1000

    /// The part of a layer of `size` that a progress shows at `ratio`, in the layer's own coordinates.
    public func progressRect(_ ratio: Double, of size: Size) -> Rect {
        let width = size.width * ratio, height = size.height * ratio
        return switch from {
        case .left: Rect(x: 0, y: 0, width: width, height: size.height)
        case .right: Rect(x: size.width - width, y: 0, width: width, height: size.height)
        case .top: Rect(x: 0, y: 0, width: size.width, height: height)
        case .bottom: Rect(x: 0, y: size.height - height, width: size.width, height: height)
        }
    }

    /// The part of a layer of `size` a progress shows and that part's corner radius, at times 0 to 1 of a cycle; both are linear
    /// in between. The corners are `cornerRadius`, or as large as a part that short can have.
    public func progressFrames(of size: Size, cornerRadius: Double) -> [(time: Double, rect: Rect, cornerRadius: Double)] {
        let radius = min(cornerRadius, min(size.width, size.height) / 2)
        let length = from == .left || from == .right ? size.width : size.height
        // The ratio from which the part is long enough for full corners.
        let full = length > 0 ? 2 * radius / length : 0
        let between = full > min(startRatio, endRatio) && full < max(startRatio, endRatio) ? [full] : []
        return ([startRatio] + between + [endRatio]).enumerated().map { index, ratio in
            let time = index == 0 ? 0 : ratio == endRatio ? 1 : (ratio - startRatio) / (endRatio - startRatio)
            return (time, progressRect(ratio, of: size), min(radius, length * ratio / 2))
        }
    }

    /// The visible layers in `node` (itself included) that have an animation, in drawing order. Hidden layers and everything in
    /// them do not animate.
    public static func animated(in node: DesignNode) -> [(id: String, animation: LayerAnimation)] {
        guard node.visible else { return [] }
        let own = node.animation.map { [(id: node.id, animation: $0)] } ?? []
        return own + node.children.flatMap { animated(in: $0) }
    }
}

/// A text layer's text sequence: contents shown one after another at a fixed interval during playback, to look like a countdown
/// or a changing number. Appearance only: it triggers nothing when it ends.
public struct TextSequence: Hashable, Sendable {
    public var items: [String]
    /// Seconds each item stays.
    public var interval: Double
    /// Whether it starts over after the last item; otherwise the last item stays.
    public var loop: Bool

    public init(items: [String], interval: Double = 1, loop: Bool = false) {
        self.items = items; self.interval = interval; self.loop = loop
    }

    public static let minimumInterval = 0.05
    public static let maximumInterval = 3600.0
    public static let maximumItems = 1000

    /// Step `elapsed / interval`, with a little slack so a timer firing a hair early still lands on the step it was set for.
    private func step(_ elapsed: Double) -> Int { Int((max(elapsed, 0) / interval + 1e-9).rounded(.down)) }

    /// The item shown `elapsed` seconds after the sequence started.
    public func index(at elapsed: Double) -> Int {
        let step = step(elapsed)
        return loop ? step % items.count : min(step, items.count - 1)
    }

    /// When the shown item next changes, in seconds since the start; nil when it never does again.
    public func nextChange(after elapsed: Double) -> Double? {
        let step = step(elapsed)
        guard items.count > 1, loop || step < items.count - 1 else { return nil }
        return Double(step + 1) * interval
    }

    /// Whether any visible text layer in `node` has a sequence.
    public static func hasSequences(in node: DesignNode) -> Bool {
        node.visible && (node.text?.sequence != nil || node.children.contains { hasSequences(in: $0) })
    }

    /// Whether `node` holds a sequence, shown or not.
    static func containsSequences(_ node: DesignNode) -> Bool {
        node.text?.sequence != nil || node.children.contains(where: containsSequences)
    }

    /// The earliest time after `now` at which a sequence in `node` changes; nil when none ever does again. Sequences start at
    /// `start`, or later when their layer or one holding it was shown only then (`shown`, by layer id).
    public static func nextChange(in node: DesignNode, after now: Double, start: Double = 0, shown: [String: Double] = [:]) -> Double? {
        guard node.visible else { return nil }
        let start = max(start, shown[node.id] ?? start)
        let own = node.text?.sequence?.nextChange(after: now - start).map { start + $0 }
        return node.children.compactMap { nextChange(in: $0, after: now, start: start, shown: shown) }.reduce(own) { min($0 ?? $1, $1) }
    }

    /// `node` as playback shows it at `now`, its sequences started as for `nextChange`: every sequence shows its current item, and
    /// every layer in `texts` (by id) that text, with the layer's own text style, and the layout runs again so auto-sized text and
    /// auto layout parents fit the new contents.
    public static func playing(_ node: DesignNode, at now: Double, start: Double = 0, shown: [String: Double] = [:],
                               texts: [String: String] = [:], measure: TextMeasure) -> DesignNode {
        func substitute(_ node: inout DesignNode, start: Double) {
            let start = max(start, shown[node.id] ?? start)
            if let sequence = node.text?.sequence { node.text?.content = sequence.items[sequence.index(at: now - start)] }
            if node.text?.timer != nil, let text = texts[node.id] { node.text?.content = text }
            for index in node.children.indices { substitute(&node.children[index], start: start) }
        }
        var nodes = [node]
        substitute(&nodes[0], start: start)
        DesignLayout.apply(to: &nodes, measure: measure)
        return nodes[0]
    }
}
