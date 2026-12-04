import AppKit
import FudehandCore

/// Plays layer animations and image sequences on a renderer's layers, for the prototype window (`sync`, which also turns clock
/// hands) and the animation preview (`start`, which also runs the subtree's text sequences). Core Animation runs the animations; nothing here touches the design document, and the
/// editing canvas never uses it, so it stays still.
@MainActor
final class LayerAnimationPlayer {
    private let renderer: DesignRenderer
    /// The animations on the renderer's layers, and the layers that also got a mask (shimmer, progress).
    private var applied: [String: AnimationRun] = [:]
    private var masked: [String: (layer: CALayer, mask: CALayer, size: CGSize)] = [:]
    /// The image sequences on the renderer's image layers.
    private var sequenced: [String: ImageSequence.Run] = [:]
    /// The hands turning on the renderer's layers.
    private var turning: [String: TimerHand] = [:]
    /// The media time the subtree appeared at: the clock of its text sequences.
    private var begin: CFTimeInterval?
    private var subtree: DesignNode?
    private var timer: Timer?
    /// Called when a text sequence moves to its next item; the owner renders `playing(_:)` again.
    var redraw: () -> Void = {}

    static let key = "fudehand.animation"
    static let sequenceKey = "fudehand.imageSequence"
    static let timerKey = "fudehand.timer"

    init(renderer: DesignRenderer) { self.renderer = renderer }

    /// `node` as it shows now: the current item of every text sequence, laid out again. Unchanged when it has no sequence or the
    /// player is stopped.
    func playing(_ node: DesignNode) -> DesignNode {
        guard let begin, TextSequence.hasSequences(in: node) else { return node }
        return TextSequence.playing(node, at: CACurrentMediaTime() - begin, measure: TextMetrics.measure)
    }

    /// Plays the animations of `node`, already rendered, and its image and text sequences, whatever starts them in the prototype.
    func start(_ node: DesignNode) {
        stop()
        let now = CACurrentMediaTime()
        begin = now
        subtree = node
        sync(Dictionary(uniqueKeysWithValues: LayerAnimation.animated(in: node).map {
            ($0.id, AnimationRun(animation: $0.animation, start: now, frame: node.id))
        }), images: ImageSequence.runs(in: node, start: now))
        schedule()
    }

    /// Makes the renderer's layers, already rendered, play `runs`: those that changed start anew, those gone are taken off, and
    /// those without a start wait in their starting state. A progress whose layer has changed size goes on at the new size.
    /// `images` are the image sequences its image layers play, and `hands` turn, or stand, with their timers.
    func sync(_ runs: [String: AnimationRun], images: [String: ImageSequence.Run] = [:], hands: [String: TimerHand] = [:]) {
        let stale = masked.filter { id, value in
            guard let layer = renderer.layer(for: id) else { return false }
            return layer !== value.layer || applied[id]?.animation.type == .progress && layer.bounds.size != value.size
        }.keys
        guard runs != applied || images != sequenced || hands != turning || !stale.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        remove(applied.filter { runs[$0.key] != $0.value || stale.contains($0.key) }.map(\.key))
        for (id, run) in runs where applied[id] == nil {
            guard let layer = renderer.layer(for: id) else { continue }
            let start = run.start.map { $0 + run.animation.delay } ?? CACurrentMediaTime() + Self.waiting
            let radius = renderer.contentLayer(for: id)?.cornerRadius ?? 0
            if let mask = Self.add(run.animation, to: layer, cornerRadius: radius, at: start) {
                masked[id] = (layer, mask, layer.bounds.size)
            }
            if run.animation.type == .progress {
                for backdrop in renderer.backdrops(for: id) { Self.addProgress(run.animation, toBackdrop: backdrop, size: layer.bounds.size, cornerRadius: radius, at: start) }
            // A background blur moves and fades with its layer; a shimmer's mask would replace the blur's shape, so it is left out.
            } else if run.animation.type != .shimmer {
                for backdrop in renderer.backdrops(for: id) { Self.add(run.animation, to: backdrop, at: start) }
            }
            applied[id] = run
        }
        removeSequences(sequenced.filter { images[$0.key] != $0.value }.map(\.key))
        for (id, run) in images where sequenced[id] == nil {
            guard let layer = renderer.contentLayer(for: id) as? ImageLayer else { continue }
            Self.add(run.sequence, to: layer, at: run.start)
            sequenced[id] = run
        }
        release(turning.filter { hands[$0.key] != $0.value }.map(\.key))
        for (id, hand) in hands where turning[id] == nil {
            guard let layer = renderer.layer(for: id) else { continue }
            for target in [layer] + renderer.backdrops(for: id) { target.add(Self.turn(hand), forKey: Self.timerKey) }
            turning[id] = hand
        }
        CATransaction.commit()
    }

    /// The rotation of a hand: a steady turn while its timer runs, otherwise the angle it stands at.
    private static func turn(_ hand: TimerHand) -> CABasicAnimation {
        let run = hand.run
        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        let start = hand.angle(at: run.since ?? 0)
        turn.fromValue = start
        turn.toValue = start
        turn.duration = 1
        turn.fillMode = .both
        turn.isRemovedOnCompletion = false
        guard let since = run.since else { return turn }
        turn.beginTime = since
        if let duration = run.timer.duration {
            turn.toValue = 0.0
            turn.duration = duration - run.elapsed
        } else {
            turn.toValue = start + 2 * Double.pi
            turn.duration = hand.secondsPerTurn
            turn.repeatCount = .infinity
        }
        return turn
    }

    private func release(_ ids: [String]) {
        for id in ids {
            for layer in [renderer.layer(for: id)].compactMap({ $0 }) + renderer.backdrops(for: id) { layer.removeAnimation(forKey: Self.timerKey) }
            turning[id] = nil
        }
    }

    /// How far off, in seconds, an animation waiting for an interaction is set to begin; its backwards fill shows its starting state.
    private static let waiting: CFTimeInterval = 1e7

    private func remove(_ ids: [String]) {
        for id in ids {
            for layer in [renderer.layer(for: id)].compactMap({ $0 }) + renderer.backdrops(for: id) { layer.removeAnimation(forKey: Self.key) }
            if let (layer, mask, _) = masked.removeValue(forKey: id), layer.mask === mask { layer.mask = nil }
            applied[id] = nil
        }
    }

    private func removeSequences(_ ids: [String]) {
        for id in ids {
            renderer.contentLayer(for: id)?.removeAnimation(forKey: Self.sequenceKey)
            sequenced[id] = nil
        }
    }

    /// Makes the animations fit the subtree rendered again.
    func refresh() { sync(applied, images: sequenced, hands: turning) }

    func stop() {
        timer?.invalidate()
        timer = nil
        let wasSequenced = begin != nil && subtree.map(TextSequence.hasSequences) == true
        begin = nil
        subtree = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        remove(Array(applied.keys))
        removeSequences(Array(sequenced.keys))
        release(Array(turning.keys))
        CATransaction.commit()
        // Back to the layers' own contents.
        if wasSequenced { redraw() }
    }

    /// Wakes up when the next sequence item is due.
    private func schedule() {
        guard let begin, let subtree, let next = TextSequence.nextChange(in: subtree, after: CACurrentMediaTime() - begin) else { return }
        timer = Timer.scheduledTimer(withTimeInterval: max(begin + next - CACurrentMediaTime(), 0.01), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.redraw()
                self.schedule()
            }
        }
    }

    // MARK: Animations

    static func timing(_ easing: TransitionEasing) -> CAMediaTimingFunction {
        CAMediaTimingFunction(name: PrototypeStageView.timing(easing))
    }

    /// Adds the Core Animation for `animation` to `layer`, whose content's corners are `cornerRadius`, beginning at media time
    /// `start`. Returns the mask it put on the layer, if any.
    @discardableResult
    static func add(_ animation: LayerAnimation, to layer: CALayer, cornerRadius: CGFloat = 0, at start: CFTimeInterval) -> CALayer? {
        let opacity = layer.opacity
        func basic(_ keyPath: String, from: Any, to: Any? = nil) -> CABasicAnimation {
            let value = CABasicAnimation(keyPath: keyPath)
            value.fromValue = from
            value.toValue = to
            return value
        }
        func keyframes(_ keyPath: String, _ values: [Any]) -> CAKeyframeAnimation {
            let value = CAKeyframeAnimation(keyPath: keyPath)
            value.values = values
            value.timingFunctions = Array(repeating: timing(animation.easing), count: values.count - 1)
            return value
        }
        let fade = basic("opacity", from: 0, to: opacity)
        /// Added to where the layer is placed.
        func moving(_ animation: CAPropertyAnimation) -> CAAnimation { animation.isAdditive = true; return animation }
        let parts: [CAAnimation]
        var mask: CALayer?
        switch animation.type {
        case .fadeIn:
            parts = [fade]
        case .slideIn:
            let d = animation.distance
            let offset: CGPoint = switch animation.from {
            case .left: CGPoint(x: -d, y: 0)
            case .right: CGPoint(x: d, y: 0)
            case .top: CGPoint(x: 0, y: -d)
            case .bottom: CGPoint(x: 0, y: d)
            }
            parts = [moving(basic("position", from: NSValue(point: offset), to: NSValue(point: .zero))), fade]
        case .scaleIn:
            parts = [basic("transform.scale", from: 0.8, to: 1), fade]
        case .spin:
            parts = [basic("transform.rotation.z", from: 0, to: 2 * Double.pi)]
        case .pulse:
            parts = [animation.property == .scale ? keyframes("transform.scale", [1, 1.1, 1])
                                                  : keyframes("opacity", [opacity, opacity * 0.4, opacity])]
        case .shimmer:
            // A band sweeps across, letting what is behind show through: a mask six times as wide as the layer, see-through
            // only in its middle, moves from left of the layer to right of it. Masking keeps the layer's own shape and covers its
            // children too; the extra width still covers a layer that grows during playback (a longer text sequence item).
            let width = layer.bounds.width
            let band = CAGradientLayer()
            band.actions = DesignRenderer.noActions
            band.startPoint = CGPoint(x: 0, y: 0.5)
            band.endPoint = CGPoint(x: 1, y: 0.5)
            let solid = CGColor(gray: 0, alpha: 1), faint = CGColor(gray: 0, alpha: 0.45)
            band.colors = [solid, solid, faint, solid, solid]
            band.locations = [0, 0.465, 0.5, 0.535, 1]
            band.bounds = CGRect(x: 0, y: 0, width: width * 6, height: layer.bounds.height)
            band.position = CGPoint(x: -0.3 * width, y: layer.bounds.height / 2)
            layer.mask = band
            mask = band
            parts = [basic("position.x", from: -0.3 * width, to: 1.3 * width)]
        case .move:
            let d = animation.distance
            let offset: CGPoint = switch animation.direction {
            case .left: CGPoint(x: -d, y: 0)
            case .right: CGPoint(x: d, y: 0)
            case .up: CGPoint(x: 0, y: -d)
            case .down: CGPoint(x: 0, y: d)
            }
            let rest = NSValue(point: .zero), away = NSValue(point: offset)
            parts = [moving(animation.alternate ? keyframes("position", [rest, away, rest]) : basic("position", from: rest, to: away))]
        case .progress:
            // A mask with the layer's corners grows from the starting edge, uncovering the layer and its children in place.
            let shown = CALayer()
            shown.actions = DesignRenderer.noActions
            shown.backgroundColor = CGColor(gray: 0, alpha: 1)
            let frames = animation.progressFrames(of: Size(width: layer.bounds.width, height: layer.bounds.height), cornerRadius: cornerRadius)
            parts = progressParts(frames)
            // Where it stays when it has finished. A full layer shows as designed, with what it paints outside its own box
            // (shadows, overflowing children), so its mask then reaches far around it.
            let end = frames[frames.count - 1]
            let full = animation.endRatio == 1
            shown.frame = full ? layer.bounds.insetBy(dx: -10_000, dy: -10_000) : rect(end.rect)
            shown.cornerRadius = full ? 0 : end.cornerRadius
            layer.mask = shown
            mask = shown
        }
        // The shimmer and the progress move their mask; the rest move the layer.
        (mask ?? layer).add(group(animation, parts, at: start), forKey: key)
        return mask
    }

    private static func rect(_ rect: Rect) -> CGRect { CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }

    /// Animations of a centered layer's bounds, position, and corners through `frames`.
    private static func progressParts(_ frames: [(time: Double, rect: Rect, cornerRadius: Double)]) -> [CAAnimation] {
        func keyframes(_ keyPath: String, _ values: [Any]) -> CAKeyframeAnimation {
            let value = CAKeyframeAnimation(keyPath: keyPath)
            value.values = values
            value.keyTimes = frames.map { NSNumber(value: $0.time) }
            return value
        }
        return [
            // The bounds keep the part's own origin, so what they clip stays in place.
            keyframes("bounds", frames.map { NSValue(rect: rect($0.rect)) }),
            keyframes("position", frames.map { NSValue(point: CGPoint(x: rect($0.rect).midX, y: rect($0.rect).midY)) }),
            keyframes("cornerRadius", frames.map(\.cornerRadius)),
        ]
    }

    /// Grows a background blur along with its layer of `size`. The blur's own bounds change: a mask would replace the blur's shape.
    /// They take the part of the layer its mask shows, in the layer's coordinates, which the blur shares with its layer even where
    /// it reaches past it (a rotated shape's).
    static func addProgress(_ animation: LayerAnimation, toBackdrop backdrop: CALayer, size: CGSize, cornerRadius: CGFloat, at start: CFTimeInterval) {
        let frames = animation.progressFrames(of: Size(width: size.width, height: size.height), cornerRadius: cornerRadius)
        let parts = progressParts(frames)
        // Added to where the blur is, whose position is the layer's center: a layer that scrolls takes its blur along.
        if let move = parts[1] as? CAKeyframeAnimation {
            move.values = frames.map { NSValue(point: CGPoint(x: rect($0.rect).midX - size.width / 2, y: rect($0.rect).midY - size.height / 2)) }
            move.isAdditive = true
        }
        let group = group(animation, parts, at: start)
        // A full layer shows as designed, so its blur then goes back to its own bounds. Otherwise the blur has no model value for
        // where the progress ends, so the animation stays.
        if animation.endRatio != 1 {
            group.fillMode = .both
            group.isRemovedOnCompletion = false
        }
        backdrop.add(group, forKey: key)
    }

    /// `parts` played as `animation` says, beginning at media time `start`.
    private static func group(_ animation: LayerAnimation, _ parts: [CAAnimation], at start: CFTimeInterval) -> CAAnimationGroup {
        let group = CAAnimationGroup()
        group.animations = parts
        // A pulse and a move that comes back ease each half themselves; everything else eases the whole cycle.
        if animation.type != .pulse, !(animation.type == .move && animation.alternate) { group.timingFunction = timing(animation.easing) }
        group.duration = animation.duration
        for part in parts { part.duration = animation.duration }
        group.beginTime = start
        group.fillMode = .backwards
        if animation.type == .move, !animation.alternate {
            // It stays where it arrived until the frame leaves.
            group.fillMode = .both
            group.isRemovedOnCompletion = false
        }
        group.repeatCount = animation.repeatCount.map(Float.init) ?? .infinity
        return group
    }

    /// Adds the Core Animation that shows `sequence` in `layer`, beginning at media time `start`; until then the layer shows its
    /// own image, the first item. The fill mode of the layer applies to every item.
    static func add(_ sequence: ImageSequence, to layer: ImageLayer, at start: CFTimeInterval) {
        let total = sequence.items.reduce(0) { $0 + $1.duration }
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.calculationMode = .discrete
        animation.values = layer.images(of: sequence)
        // Discrete keyframes take one more time than values: each value's start, then the end.
        var elapsed = 0.0
        animation.keyTimes = sequence.items.map { item in
            defer { elapsed += item.duration }
            return NSNumber(value: elapsed / total)
        } + [1]
        animation.duration = total
        animation.beginTime = start
        animation.repeatCount = sequence.loop ? .infinity : 1
        // Without a loop the last item stays until the frame leaves.
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: sequenceKey)
    }
}
