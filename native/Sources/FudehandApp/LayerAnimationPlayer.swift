import AppKit
import FudehandCore

/// Plays layer animations and image sequences on a renderer's layers, for the prototype window (`sync`) and the animation preview
/// (`start`, which also runs the subtree's text sequences). Core Animation runs the animations; nothing here touches the design document, and the
/// editing canvas never uses it, so it stays still.
@MainActor
final class LayerAnimationPlayer {
    private let renderer: DesignRenderer
    /// The animations on the renderer's layers, and the layers that also got a shimmer mask.
    private var applied: [String: AnimationRun] = [:]
    private var masked: [String: CALayer] = [:]
    /// The image sequences on the renderer's image layers.
    private var sequenced: [String: ImageSequence.Run] = [:]
    /// The media time the subtree appeared at: the clock of its text sequences.
    private var begin: CFTimeInterval?
    private var subtree: DesignNode?
    private var timer: Timer?
    /// Called when a text sequence moves to its next item; the owner renders `playing(_:)` again.
    var redraw: () -> Void = {}

    static let key = "fudehand.animation"
    static let sequenceKey = "fudehand.imageSequence"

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
    /// those without a start wait in their starting state. `images` are the image sequences its image layers play.
    func sync(_ runs: [String: AnimationRun], images: [String: ImageSequence.Run] = [:]) {
        guard runs != applied || images != sequenced else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        remove(applied.filter { runs[$0.key] != $0.value }.map(\.key))
        for (id, run) in runs where applied[id] == nil {
            guard let layer = renderer.layer(for: id) else { continue }
            let start = run.start.map { $0 + run.animation.delay } ?? CACurrentMediaTime() + Self.waiting
            if let mask = Self.add(run.animation, to: layer, at: start) { masked[id] = mask }
            // A background blur moves and fades with its layer; a shimmer's mask would replace the blur's shape, so it is left out.
            if run.animation.type != .shimmer {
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
        CATransaction.commit()
    }

    /// How far off, in seconds, an animation waiting for an interaction is set to begin; its backwards fill shows its starting state.
    private static let waiting: CFTimeInterval = 1e7

    private func remove(_ ids: [String]) {
        for id in ids {
            for layer in [renderer.layer(for: id)].compactMap({ $0 }) + renderer.backdrops(for: id) { layer.removeAnimation(forKey: Self.key) }
            if let mask = masked.removeValue(forKey: id), renderer.layer(for: id)?.mask === mask { renderer.layer(for: id)?.mask = nil }
            applied[id] = nil
        }
    }

    private func removeSequences(_ ids: [String]) {
        for id in ids {
            renderer.contentLayer(for: id)?.removeAnimation(forKey: Self.sequenceKey)
            sequenced[id] = nil
        }
    }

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

    /// Adds the Core Animation for `animation` to `layer`, beginning at media time `start`. Returns the mask it put on the layer, if any.
    @discardableResult
    static func add(_ animation: LayerAnimation, to layer: CALayer, at start: CFTimeInterval) -> CALayer? {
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
        var mask: CAGradientLayer?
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
        }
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
        // The shimmer moves its mask; the rest move the layer.
        (mask ?? layer).add(group, forKey: key)
        return mask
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
