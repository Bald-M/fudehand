import AppKit
import CoreImage
import FudehandCore
import ImageIO
import Metal

/// Syncs the design document to a Core Animation layer tree: one layer per node, reused by id, updating only the properties that changed.
@MainActor
final class DesignRenderer {
    /// The parent of all top-level layers. The canvas puts it inside the flipped world view layer, which already has a top-left origin, so it is not flipped again here.
    let root = CALayer()
    /// One per node, so a sync looks each id up once.
    private final class Record {
        /// What the parent holds: `content` itself, or, while the node has effects, a plain layer around it that also holds the
        /// drop shadows and background blurs. It carries the node's position, opacity, visibility, and layer blur, so a played
        /// animation moves and fades the effects with the layer.
        var layer: CALayer
        /// The layer of the node's type: fill, stroke, text, image, or icon, and the child layers.
        let content: CALayer
        /// Inner shadows and noise, drawn inside `content` below the child layers.
        var innerShadows: [CALayer] = []
        /// Background blurs, next to `layer` in the parent, just under it (see `EffectLayers.Built.backdrops`).
        var backdrops: [CALayer] = []
        /// Copies of a text or icon layer that effects draw from, kept at the same raster scale.
        var copies: [CALayer] = []
        /// The layer's own layers kept under its children: effects inside it, and above them a shape's lines and text or what a connector is
        /// drawn with.
        var underlay: [CALayer] {
            if let shape = content as? ShapeLayer { return innerShadows + [shape.lines, shape.label] }
            if let connector = content as? ConnectorLayer { return innerShadows + connector.parts }
            return innerShadows
        }
        /// The layers holding text or images rasterized for the zoom.
        var rasters: [CALayer] { [content] + copies + ((content as? ShapeLayer).map { [$0.label] } ?? []) }
        /// The node last applied to the layer (without children), used to skip unchanged nodes.
        var applied: DesignNode?
        /// The sync that last saw the node; records an older sync left behind belong to deleted nodes.
        var pass = 0
        /// The children last synced, and how many nodes their subtrees hold. A sync skips a subtree whose children array is
        /// unchanged: arrays compare by identity first, so an edit elsewhere in the document costs nothing here (#228).
        var syncedChildren: [DesignNode]?
        var subtreeCount = 0
        /// Whether the subtree was last synced without its effects (see `withoutEffects`).
        var syncedBare = false
        /// For a top-level node, where it and its descendants paint, in world coordinates (nil when that is unbounded), and the
        /// node it was worked out for.
        var paint: CGRect?
        var paintedNode: DesignNode?
        init(_ layer: CALayer) { self.layer = layer; content = layer }
    }
    private var records: [String: Record] = [:]
    private var pass = 0
    /// The top-level node ids, back to front, as of the last sync.
    private var topLevel: [String] = []
    /// The part of the world on screen. Top-level layers that paint nothing there are left out of `root`: Core Animation
    /// would still compute their background filters every frame (#241). Nil keeps every layer (snapshots, playback).
    var visibleRect: CGRect? {
        didSet { if visibleRect != oldValue { arrangeRoot() } }
    }
    /// Layers drawn instead of a top-level node's own layers, by node id (see `CanvasBitmaps`).
    var standIns: [String: CALayer] = [:] {
        didSet { if standIns != oldValue { arrangeRoot() } }
    }
    /// Top-level nodes whose layers, descendants included, are built without their effects; a sync applies a change to it. The
    /// canvas shows the frames of a document it has just opened this way until their bitmaps are drawn (#247).
    var withoutEffects: Set<String> = []
    /// Text and images are rasterized at this scale: screen scale × canvas zoom.
    var contentsScale: CGFloat = 2 {
        didSet {
            guard contentsScale != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in records.values.flatMap(\.rasters) where layer is TextLayer || layer is ShaderLayer || layer is EntityTableLayer || layer.contents != nil {
                layer.contentsScale = Self.rasterScale(contentsScale, for: layer.bounds.size)
                if layer is TextLayer || layer is ShaderLayer || layer is EntityTableLayer { layer.setNeedsDisplay() }
                (layer as? ImageLayer)?.rasterize(force: true)
                (layer as? IconLayer)?.rasterize(force: true)
            }
            for record in records.values { (record.content as? ConnectorLayer)?.rasterize(contentsScale) }
            CATransaction.commit()
        }
    }

    init() {
        root.actions = Self.noActions
    }

    static let noActions: [String: CAAction] = [
        "position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "sublayers": NSNull(), "contents": NSNull(),
        "backgroundColor": NSNull(), "borderColor": NSNull(), "borderWidth": NSNull(), "cornerRadius": NSNull(),
        "opacity": NSNull(), "hidden": NSNull(), "path": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(),
        "lineWidth": NSNull(), "contentsScale": NSNull(), "onOrderIn": NSNull(), "onOrderOut": NSNull(),
    ]

    var layerCount: Int { records.count }
    func layer(for id: String) -> CALayer? { records[id]?.layer }
    /// The layer that draws the node's fill; differs from `layer(for:)` while the node has effects.
    func contentLayer(for id: String) -> CALayer? { records[id]?.content }
    /// The node's background blur layers. They sit outside `layer(for:)`, so an animation of that layer is also added to these.
    func backdrops(for id: String) -> [CALayer] { records[id]?.backdrops ?? [] }

    /// The available fonts changed: the next sync typesets every text layer again, even when its node is unchanged.
    func fontsChanged() {
        // Forgetting only the text keeps the layer (a nil `applied` would read as a type change and replace it).
        for record in records.values {
            if record.content is TextLayer || record.content is ShapeLayer { record.applied?.text = nil }
            if record.content is ConnectorLayer { record.applied?.connector = nil }
            // Text layers anywhere in the tree must be reached again.
            record.syncedChildren = nil
        }
    }

    func sync(_ nodes: [DesignNode]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pass += 1
        var seen = syncChildren(of: root, nodes, skipping: true, bare: false)
        // Ids are unique, so when as many nodes were synced as there are records, none was left behind by a deleted node.
        // Otherwise sync every node again, so that only the records of deleted nodes are left with an older pass.
        if seen != records.count {
            seen = syncChildren(of: root, nodes, skipping: false, bare: false)
        }
        if seen != records.count {
            for (id, record) in records where record.pass != pass {
                record.layer.removeFromSuperlayer()
                record.backdrops.forEach { $0.removeFromSuperlayer() }
                records[id] = nil
            }
        }
        arrangeRoot()
        CATransaction.commit()
    }

    /// Puts the top-level layers into `root` back to front: each one's stand-in or its background blurs and layer, leaving out
    /// those whose paint misses `visibleRect`.
    private func arrangeRoot() {
        var ordered: [CALayer] = []
        for id in topLevel {
            guard let record = records[id] else { continue }
            if let visibleRect, let paint = record.paint, !paint.intersects(visibleRect) { continue }
            if let standIn = standIns[id] {
                ordered.append(standIn)
            } else {
                ordered += record.backdrops
                ordered.append(record.layer)
            }
        }
        let current = root.sublayers ?? []
        guard current.count != ordered.count || !zip(current, ordered).allSatisfy({ $0 === $1 }) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.sublayers = ordered
        CATransaction.commit()
    }

    /// Returns the number of nodes synced, descendants included. `below` are the parent's own layers kept under its children.
    /// `skipping` skips the subtrees of unchanged nodes whose children are unchanged, counting their nodes as synced. `bare` builds
    /// the nodes without their effects; at the top level, `withoutEffects` decides it for each node.
    private func syncChildren(of parent: CALayer, _ nodes: [DesignNode], below: [CALayer] = [], skipping: Bool, bare: Bool) -> Int {
        var ordered = below
        var seen = nodes.count
        for node in nodes {
            var record = records[node.id]
            if let existing = record, existing.applied?.type != node.type {
                existing.layer.removeFromSuperlayer()
                existing.backdrops.forEach { $0.removeFromSuperlayer() }
                record = nil
            }
            let current = record ?? {
                let created = Record(Self.makeLayer(for: node.type, scale: contentsScale))
                records[node.id] = created
                return created
            }()
            current.pass = pass
            let bare = parent === root ? withoutEffects.contains(node.id) : bare
            var shallow = node
            shallow.children = []
            if bare { shallow.effects = [] }
            var unchanged = true
            if current.applied != shallow {
                Self.apply(node, to: current.content, previous: current.applied, scale: contentsScale)
                applyEffects(shallow, to: current)
                current.applied = shallow
                unchanged = false
            }
            if skipping, unchanged, current.syncedBare == bare, let synced = current.syncedChildren, synced == node.children {
                seen += current.subtreeCount
            } else {
                current.subtreeCount = syncChildren(of: current.content, node.children, below: current.underlay, skipping: skipping, bare: bare)
                current.syncedChildren = node.children
                current.syncedBare = bare
                seen += current.subtreeCount
            }
            // Arrays compare by identity first, so an unchanged node costs little here.
            if parent === root, current.paintedNode != node {
                current.paint = node.paintBounds.map { CGRect(x: node.x + $0.x, y: node.y + $0.y, width: $0.width, height: $0.height) }
                current.paintedNode = node
            }
            ordered += current.backdrops
            ordered.append(current.layer)
        }
        // The top level is arranged by `arrangeRoot`, which leaves out layers off screen and puts in stand-ins.
        if parent === root {
            topLevel = nodes.map(\.id)
            return seen
        }
        let current = parent.sublayers ?? []
        if current.count != ordered.count || !zip(current, ordered).allSatisfy({ $0 === $1 }) {
            parent.sublayers = ordered
        }
        return seen
    }

    /// Builds the node's effect layers again when anything they depend on changed, wraps `content` while the node has visible
    /// effects, and moves the node's placement, opacity, and visibility onto the wrapper.
    private func applyEffects(_ node: DesignNode, to record: Record) {
        let wanted = node.effects.contains(where: \.visible)
        // Without a wrapper the node has no effect layers, so a node without effects has nothing to update.
        guard wanted || record.layer !== record.content else { return }
        // Wrapping or unwrapping builds the effect layers again: a node whose last effect was deleted would keep its old ones.
        var rebuild = false
        if wanted != (record.layer !== record.content) {
            if wanted {
                let wrapper = CALayer()
                wrapper.anchorPoint = CGPoint(x: 0.5, y: 0.5)
                wrapper.actions = Self.noActions
                record.layer = wrapper
            } else {
                record.content.removeFromSuperlayer()
                record.layer = record.content
            }
            rebuild = true
        }
        func inputs(_ node: DesignNode) -> DesignNode {
            var node = node
            node.x = 0; node.y = 0; node.opacity = 1; node.visible = true; node.name = ""; node.children = []
            return node
        }
        if rebuild || record.applied.map(inputs) != inputs(node) {
            let built = wanted ? EffectLayers.build(node, scale: contentsScale) : EffectLayers.Built()
            // A shader that only changed size keeps showing its bitmap until the size settles (see `ShaderLayer.carryOver`).
            for (old, new) in zip(record.innerShadows.compactMap { $0 as? ShaderLayer }, built.inner.compactMap { $0 as? ShaderLayer }) {
                new.carryOver(from: old)
            }
            record.innerShadows = built.inner
            // Playback animations added to the old background blurs (see `backdrops(for:)`) carry over, so a restyle mid-animation
            // (a hover fill, the next text sequence item) does not stop the blur while its layer keeps moving.
            for (old, new) in zip(record.backdrops, built.backdrops) {
                for key in old.animationKeys() ?? [] { if let animation = old.animation(forKey: key) { new.add(animation, forKey: key) } }
            }
            record.backdrops = built.backdrops
            record.copies = built.copies
            record.layer.filters = built.filters.isEmpty ? nil : built.filters
            record.layer.transform = built.transform
            for backdrop in built.backdrops { backdrop.transform = built.transform }
            record.content.sublayerTransform = built.sublayerTransform
            if wanted { record.layer.sublayers = built.behind + [record.content] }
        }
        guard wanted else { return }
        let wrapper = record.layer, content = record.content
        wrapper.position = content.position
        wrapper.bounds = content.bounds
        wrapper.isHidden = content.isHidden
        wrapper.opacity = content.opacity
        for backdrop in record.backdrops {
            backdrop.position = wrapper.position
            backdrop.isHidden = wrapper.isHidden
            backdrop.opacity = wrapper.opacity
        }
        content.position = CGPoint(x: content.bounds.midX, y: content.bounds.midY)
        content.isHidden = false
        content.opacity = 1
    }

    static func makeLayer(for type: NodeType, scale: CGFloat) -> CALayer {
        let layer: CALayer
        switch type {
        case .ellipse: layer = CAShapeLayer()
        case .text: layer = TextLayer()
        case .image: layer = ImageLayer()
        case .icon: layer = IconLayer()
        case .shape: layer = ShapeLayer()
        case .connector: layer = ConnectorLayer()
        case .entityTable: layer = EntityTableLayer()
        default: layer = CALayer()
        }
        // Centered, so a played animation rotates and scales a layer about its center (see `LayerAnimationPlayer`).
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.actions = noActions
        layer.contentsScale = scale
        return layer
    }

    static func cgColor(_ color: DesignColor?) -> CGColor? {
        color.map { CGColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: $0.a) }
    }

    /// Upper limit on a bitmap's side length: when zoomed in many times, large text or images are not rasterized at the full scale, avoiding huge bitmaps.
    static let maximumRasterSide: CGFloat = 8192

    static func rasterScale(_ scale: CGFloat, for size: CGSize) -> CGFloat {
        let side = max(size.width, size.height, 1)
        return max(1, min(scale, maximumRasterSide / side))
    }

    static func apply(_ node: DesignNode, to layer: CALayer, previous: DesignNode?, scale: CGFloat) {
        layer.position = CGPoint(x: node.x + node.width / 2, y: node.y + node.height / 2)
        layer.bounds = CGRect(x: 0, y: 0, width: node.width, height: node.height)
        if node.type == .text || node.type == .image || node.type == .icon || node.type == .entityTable { layer.contentsScale = rasterScale(scale, for: layer.bounds.size) }
        layer.isHidden = !node.visible
        layer.opacity = Float(node.opacity)
        if let connector = layer as? ConnectorLayer { connector.update(node, previous: previous, scale: scale); return }
        let stroke = node.stroke.flatMap { $0.width > 0 ? $0 : nil }
        if let shape = layer as? ShapeLayer {
            shape.update(node, previous: previous, scale: scale)
            return
        }
        if let shape = layer as? CAShapeLayer {
            // The stroke is drawn on the inside, matching rectangles.
            let inset = (stroke?.width ?? 0) / 2
            let rect = CGRect(x: 0, y: 0, width: node.width, height: node.height).insetBy(dx: inset, dy: inset)
            shape.path = CGPath(ellipseIn: rect.width > 0 && rect.height > 0 ? rect : .zero, transform: nil)
            shape.fillColor = cgColor(node.fill)
            shape.strokeColor = cgColor(stroke?.color)
            shape.lineWidth = stroke?.width ?? 0
            return
        }
        layer.backgroundColor = cgColor(node.fill)
        layer.borderColor = cgColor(stroke?.color)
        layer.borderWidth = stroke?.width ?? 0
        layer.cornerRadius = node.type.hasCornerRadius ? min(node.cornerRadius, min(node.width, node.height) / 2) : 0
        layer.masksToBounds = node.type == .image || (node.type == .frame && node.clipsContent)
        if let textLayer = layer as? TextLayer, let text = node.text, text != previous?.text || node.width != previous?.width {
            textLayer.attributed = TextMetrics.attributed(text)
        }
        (layer as? EntityTableLayer)?.update(node)
        if let icon = node.icon, let iconLayer = layer as? IconLayer { iconLayer.update(icon) }
        if let image = node.image {
            if let imageLayer = layer as? ImageLayer {
                if image.data != previous?.image?.data { imageLayer.load(image.data) } else { imageLayer.rasterize(force: false) }
            }
            switch image.fit {
            case .fill: layer.contentsGravity = .resizeAspectFill
            case .fit: layer.contentsGravity = .resizeAspect
            case .stretch: layer.contentsGravity = .resize
            }
        }
    }

    static func cgImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Decodes SVG data with the system renderer; nil for anything else, or an SVG without a usable size.
    static func svgImage(_ data: Data) -> NSImage? {
        guard cgImage(data) == nil, DesignJSON.isSVG(data), let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }

    /// The size a newly inserted image gets: half the pixel size for bitmaps (they are usually @2x), the declared size for SVG
    /// (the `viewBox` size when it declares no width and height). Nil when the data cannot be drawn.
    static func imageSize(_ data: Data) -> CGSize? {
        if let bitmap = cgImage(data) { return CGSize(width: Double(bitmap.width) / 2, height: Double(bitmap.height) / 2) }
        return svgImage(data)?.size
    }

    /// Renders a node (with its children) offscreen and returns a PNG; the node itself sits at the top-left corner of the image,
    /// except that a rotated shape is shown in full.
    static func snapshotPNG(_ node: DesignNode, scale: Double) throws -> Data {
        let image = try image(of: node, in: EffectLayers.area(node), scale: scale)
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw ControlCommandError("Could not encode the snapshot")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw ControlCommandError("Could not encode the snapshot") }
        return data as Data
    }

    /// Draws `rect` of the node (in its own coordinates, its top-left corner at 0, 0) at `scale` pixels per point, shown
    /// wherever it is placed, as the canvas draws it.
    static func image(of node: DesignNode, in rect: CGRect, scale: Double) throws -> CGImage {
        try OffscreenImage(of: node, in: rect, scale: scale).draw()
    }
}

/// The layer of an image node. A bitmap is decoded once into `contents`; an SVG keeps its source and is rasterized for the size it
/// is shown at, so it stays sharp when zoomed in: again when the zoom settles (a new `contentsScale`) or the layer grows.
final class ImageLayer: CALayer {
    private var svg: NSImage?
    private var svgKey: SVGCache.Key?
    /// The pixel size of the current SVG raster.
    private var raster: CGSize = .zero

    @MainActor func load(_ data: Data) {
        if let bitmap = DesignRenderer.cgImage(data) {
            svg = nil
            svgKey = nil
            contents = bitmap
            return
        }
        let key = SVGCache.Key(data)
        svg = SVGCache.image(key)
        svgKey = svg == nil ? nil : key
        contents = nil
        rasterize(force: true)
    }

    /// Rasterizes the SVG at the size that covers the bounds (what fill shows) × `contentsScale`. Unless forced, only when that is
    /// larger than the current raster, and then with 1.5× headroom: shrinking keeps the sharper raster, and a resize drag that
    /// enlarges the layer redraws in a few steps rather than on every frame.
    @MainActor func rasterize(force: Bool) {
        guard let svg, let svgKey else { return }
        let size = svg.size
        let cover = max(bounds.width / size.width, bounds.height / size.height) * contentsScale
        let limit = DesignRenderer.maximumRasterSide / max(size.width, size.height)
        let needed = CGSize(width: max(1, (size.width * min(cover, limit)).rounded(.up)), height: max(1, (size.height * min(cover, limit)).rounded(.up)))
        guard force || needed.width > raster.width || needed.height > raster.height else { return }
        let factor = min(force ? cover : cover * 1.5, limit)
        let pixels = CGSize(width: max(1, (size.width * factor).rounded(.up)), height: max(1, (size.height * factor).rounded(.up)))
        guard let image = SVGCache.raster(svgKey, svg, pixels: pixels) else { return }
        contents = image
        raster = pixels
    }

    /// What each item of `sequence` draws: a bitmap as it is, an SVG rasterized for the layer's size now. The rasters of a long
    /// sequence share what the bitmaps leave of `maximumPixels`, so all of them together stay within it; with nothing left, each SVG
    /// is still drawn, at one pixel.
    @MainActor func images(of sequence: ImageSequence, maximumPixels: Int = ImageSequence.maximumPixels) -> [CGImage] {
        let bitmaps = sequence.items.map { DesignRenderer.cgImage($0.data) }
        let left = maximumPixels - bitmaps.reduce(0) { $0 + ($1.map { $0.width * $0.height } ?? 0) }
        let budget = Double(max(0, left) / max(1, bitmaps.filter { $0 == nil }.count))
        return zip(sequence.items, bitmaps).map { item, bitmap in
            if let bitmap { return bitmap }
            let key = SVGCache.Key(item.data)
            guard let svg = SVGCache.image(key) else { return Self.blank }
            let cover = max(bounds.width / svg.size.width, bounds.height / svg.size.height) * contentsScale
            let limit = min(DesignRenderer.maximumRasterSide / max(svg.size.width, svg.size.height),
                            (budget / (svg.size.width * svg.size.height)).squareRoot())
            let factor = min(cover, limit)
            let pixels = CGSize(width: max(1, (svg.size.width * factor).rounded(.up)), height: max(1, (svg.size.height * factor).rounded(.up)))
            return SVGCache.raster(key, svg, pixels: pixels) ?? Self.blank
        }
    }

    /// Stands in for an item that cannot be drawn.
    private static let blank = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

/// Parsed SVG images and their rasters by data, shared by every image layer that shows the same data: a document that places
/// the same icon hundreds of times parses it once and rasterizes it once per pixel size, when it opens and after a zoom (#248).
@MainActor enum SVGCache {
    /// Hashes all of the data: `Data`'s own hash reads only its first bytes, which SVG icons tend to share.
    struct Key: Hashable {
        let data: Data
        private let digest: Int

        init(_ data: Data) {
            var hasher = Hasher()
            data.withUnsafeBytes { hasher.combine(bytes: $0) }
            self.data = data
            digest = hasher.finalize()
        }

        func hash(into hasher: inout Hasher) { hasher.combine(digest) }
        static func == (a: Key, b: Key) -> Bool { a.digest == b.digest && a.data == b.data }
    }

    private struct RasterKey: Hashable { let svg: Key, width: Int, height: Int }
    /// Kept entries are dropped all at once past these limits; layers keep showing the images they hold.
    static let maximumImages = 1024
    static let maximumRasterBytes = 64 * 1024 * 1024
    private static var images: [Key: NSImage?] = [:]
    private static var rasters: [RasterKey: CGImage] = [:]
    private static var rasterBytes = 0

    /// Forgets every image and raster; layers keep showing the ones they hold.
    static func removeAll() {
        images = [:]
        rasters = [:]
        rasterBytes = 0
    }

    /// The SVG the data holds, or nil when it is not one.
    static func image(_ key: Key) -> NSImage? {
        if let cached = images[key] { return cached }
        if images.count >= maximumImages { images = [:] }
        let image = DesignRenderer.svgImage(key.data)
        images[key] = image
        return image
    }

    /// `image` (the SVG of `key`) drawn to fill `pixels`.
    static func raster(_ key: Key, _ image: NSImage, pixels: CGSize) -> CGImage? {
        let rasterKey = RasterKey(svg: key, width: Int(pixels.width), height: Int(pixels.height))
        if let cached = rasters[rasterKey] { return cached }
        guard let context = CGContext(data: nil, width: rasterKey.width, height: rasterKey.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        image.draw(in: CGRect(origin: .zero, size: pixels))
        NSGraphicsContext.restoreGraphicsState()
        guard let raster = context.makeImage() else { return nil }
        let bytes = raster.bytesPerRow * raster.height
        // A raster larger than the whole budget is not kept.
        guard bytes <= maximumRasterBytes else { return raster }
        if rasterBytes + bytes > maximumRasterBytes { rasters = [:]; rasterBytes = 0 }
        rasters[rasterKey] = raster
        rasterBytes += bytes
        return raster
    }
}
