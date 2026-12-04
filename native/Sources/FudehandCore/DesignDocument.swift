import Foundation

/// Errors from reading, writing, and validating a design document; `message` is shown directly to the user or the Agent.
public struct DesignError: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// An sRGB color with components 0–1; written in files as `#RRGGBB` or `#RRGGBBAA`.
public struct DesignColor: Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double
    public init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }

    public init(hex: String) throws {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : ""
        guard digits.count == 6 || digits.count == 8, digits.allSatisfy(\.isHexDigit), let value = UInt64(digits, radix: 16) else {
            throw DesignError("Color must be #RRGGBB or #RRGGBBAA: \(hex)")
        }
        let rgba = digits.count == 6 ? value << 8 | 0xFF : value
        func channel(_ shift: UInt64) -> Double { Double((rgba >> shift) & 0xFF) / 255 }
        self.init(r: channel(24), g: channel(16), b: channel(8), a: channel(0))
    }

    public var hex: String {
        func byte(_ v: Double) -> String { String(format: "%02X", Int((min(max(v, 0), 1) * 255).rounded())) }
        return "#" + byte(r) + byte(g) + byte(b) + (byte(a) == "FF" ? "" : byte(a))
    }

    public static let black = DesignColor(r: 0, g: 0, b: 0)
    public static let white = DesignColor(r: 1, g: 1, b: 1)
}

public struct DesignStroke: Equatable, Sendable {
    public var color: DesignColor
    public var width: Double
    /// Shape layers only: the lengths of dashes and gaps in turn; empty draws a solid line.
    public var dash: [Double]
    public init(color: DesignColor, width: Double, dash: [Double] = []) { self.color = color; self.width = width; self.dash = dash }
    public static let maximumDashes = 6
}

public enum TextAlign: String, Sendable, CaseIterable { case left, center, right }
public enum TextAutoResize: String, Sendable, CaseIterable { case none, height, widthAndHeight = "width-and-height" }

public struct DesignText: Hashable, Sendable {
    public var content: String
    public var fontSize: Double
    public var fontWeight: Int
    public var fontFamily: String?
    public var color: DesignColor
    public var align: TextAlign
    /// Line height multiple; nil means the font's default line height.
    public var lineHeight: Double?
    public var autoResize: TextAutoResize
    /// Contents prototype playback shows in turn instead of `content`; editing and snapshots show `content`.
    public var sequence: TextSequence?
    public var italic: Bool
    public var underline: Bool
    /// The time prototype playback shows instead of `content`. Never set together with `sequence`.
    public var timer: TextTimer?

    public init(content: String, fontSize: Double = 16, fontWeight: Int = 400, fontFamily: String? = nil,
                color: DesignColor = .black, align: TextAlign = .left, lineHeight: Double? = nil,
                autoResize: TextAutoResize = .widthAndHeight, sequence: TextSequence? = nil, italic: Bool = false, underline: Bool = false) {
        self.content = content; self.fontSize = fontSize; self.fontWeight = fontWeight; self.fontFamily = fontFamily
        self.color = color; self.align = align; self.lineHeight = lineHeight; self.autoResize = autoResize; self.sequence = sequence
        self.italic = italic; self.underline = underline
    }
}

public enum ImageFit: String, Sendable, CaseIterable { case fill, fit, stretch }

public struct DesignImage: Equatable, Sendable {
    /// Raw PNG, JPEG, or SVG bytes; saved in files as base64. SVG keeps its source and is rasterized when drawn.
    public private(set) var data: Data
    public var fit: ImageFit
    /// Pictures prototype playback shows in turn; the first one is `data`, which editing and snapshots show.
    public var sequence: ImageSequence? {
        didSet { if let first = sequence?.items.first { data = first.data } }
    }

    public init(data: Data, fit: ImageFit = .fill, sequence: ImageSequence? = nil) {
        self.data = sequence?.items.first?.data ?? data; self.fit = fit; self.sequence = sequence
    }

    /// What the layer shows, still or in sequence: one overridable property, since the still image is the sequence's first.
    var picture: Picture {
        get { Picture(data: data, sequence: sequence) }
        set { sequence = newValue.sequence; data = newValue.data }
    }

    struct Picture: Equatable { var data: Data; var sequence: ImageSequence? }
}

/// A built-in icon library. An icon is addressed as `<library>/<name>`, e.g. `sf/house.fill` or `material-rounded/home.fill`.
public enum IconLibrary: String, Sendable, CaseIterable {
    case sf, materialOutlined = "material-outlined", materialRounded = "material-rounded", materialSharp = "material-sharp", weui, lucide

    /// Splits `<library>/<name>`; nil when the library is unknown or either part is empty.
    public static func parse(_ fullName: String) -> (library: IconLibrary, name: String)? {
        guard let slash = fullName.firstIndex(of: "/"), let library = IconLibrary(rawValue: String(fullName[..<slash])) else { return nil }
        let name = String(fullName[fullName.index(after: slash)...])
        return name.isEmpty ? nil : (library, name)
    }
}

/// An icon layer's content: only the icon's name and color are stored; its artwork comes from the icon library when drawn.
public struct DesignIcon: Equatable, Sendable {
    public var name: String
    public var color: DesignColor
    public init(name: String, color: DesignColor = .black) { self.name = name; self.color = color }
}

public struct EdgeInsets: Equatable, Sendable {
    public var top: Double, right: Double, bottom: Double, left: Double
    public init(top: Double = 0, right: Double = 0, bottom: Double = 0, left: Double = 0) {
        self.top = top; self.right = right; self.bottom = bottom; self.left = left
    }
}

public enum LayoutDirection: String, Sendable, CaseIterable { case horizontal, vertical }
public enum LayoutAlign: String, Sendable, CaseIterable { case start, center, end, spaceBetween = "space-between" }
public enum LayoutCrossAlign: String, Sendable, CaseIterable { case start, center, end, stretch }

/// A frame's auto layout.
public struct AutoLayout: Equatable, Sendable {
    public var direction: LayoutDirection
    public var spacing: Double
    public var padding: EdgeInsets
    public var align: LayoutAlign
    public var crossAlign: LayoutCrossAlign
    public init(direction: LayoutDirection = .vertical, spacing: Double = 0, padding: EdgeInsets = EdgeInsets(),
                align: LayoutAlign = .start, crossAlign: LayoutCrossAlign = .start) {
        self.direction = direction; self.spacing = spacing; self.padding = padding; self.align = align; self.crossAlign = crossAlign
    }
}

public enum SizingMode: String, Sendable, CaseIterable { case fixed, hug, fill }

public struct Sizing: Equatable, Sendable {
    public var horizontal: SizingMode
    public var vertical: SizingMode
    public init(horizontal: SizingMode = .fixed, vertical: SizingMode = .fixed) { self.horizontal = horizontal; self.vertical = vertical }
    public static let fixed = Sizing()
}

/// How a prototype transition moves between frames. A push names the direction the content travels: `push-left` brings the
/// destination in from the right edge. `sheet` slides the destination up from the bottom over the current frame.
public enum TransitionType: String, Sendable, CaseIterable {
    case none, dissolve, pushLeft = "push-left", pushRight = "push-right", pushUp = "push-up", pushDown = "push-down", sheet
}

public enum TransitionEasing: String, Sendable, CaseIterable { case linear, easeIn = "ease-in", easeOut = "ease-out", easeInOut = "ease-in-out" }

public struct PrototypeTransition: Equatable, Sendable {
    public var type: TransitionType
    /// Seconds.
    public var duration: Double
    public var easing: TransitionEasing
    public init(type: TransitionType = .none, duration: Double = 0.3, easing: TransitionEasing = .easeOut) {
        self.type = type; self.duration = duration; self.easing = easing
    }
    public static let maximumDuration = 10.0
    /// Whether moving with it takes any time.
    public var animates: Bool { type != .none && duration > 0 }
}

/// Where an overlay is placed over the frame on show: centered, along the bottom edge, or just below the layer that opened it.
public enum OverlayPosition: String, Sendable, CaseIterable { case center, bottom, belowTrigger = "below-trigger" }

/// How an overlay opens: where it sits, the color drawn between it and the frame below (nil draws none), and whether a click
/// outside it closes it.
public struct OverlaySettings: Equatable, Sendable {
    public var position: OverlayPosition
    public var background: DesignColor?
    public var closeOnOutsideClick: Bool
    public init(position: OverlayPosition = .center, background: DesignColor? = nil, closeOnOutsideClick: Bool = true) {
        self.position = position; self.background = background; self.closeOnOutsideClick = closeOnOutsideClick
    }
}

/// What an interaction does in a prototype: go to a top-level frame, or back to the frame shown before it; open a top-level
/// frame as an overlay over the frame on show, or close the topmost overlay; show the hidden and hide the shown among some layers;
/// play some layers' animations from the start; or start, pause, resume, or reset some text layers' timers.
/// Going back replays, in reverse, the transition that arrived at the current frame.
public enum InteractionAction: Equatable, Sendable {
    case navigate(destination: String, transition: PrototypeTransition)
    case back
    case openOverlay(destination: String, overlay: OverlaySettings, transition: PrototypeTransition)
    case closeOverlay
    case toggleVisibility(targets: [String])
    case playAnimation(targets: [String])
    case timer(TimerAction, targets: [String])
}

/// What sets an interaction off: a click on its layer, a time in seconds after its frame has appeared, the end of a layer's
/// animation (one that repeats forever never ends), or a text layer's countdown reaching 0.
public enum InteractionTrigger: Equatable, Sendable {
    case click
    case delay(Double)
    case animationEnd(layer: String)
    case timerEnd(layer: String)

    public static let maximumDelay = 3600.0
}

/// One of a layer's interactions in a prototype: a trigger and the action it performs. Those set off together are performed in
/// the order of the layer's list.
public struct DesignInteraction: Equatable, Sendable {
    public var trigger: InteractionTrigger
    public var action: InteractionAction
    public init(_ action: InteractionAction, trigger: InteractionTrigger = .click) { self.action = action; self.trigger = trigger }

    /// The interaction with the layers it names (its targets, or the layer whose animation or timer ends) replaced by `map`, which drops
    /// the ones it returns nil for; nil when that leaves it nothing to act on or to wait for.
    func retargeted(_ map: (String) -> String?) -> DesignInteraction? {
        var next = self
        switch trigger {
        case .animationEnd(let layer):
            guard let layer = map(layer) else { return nil }
            next.trigger = .animationEnd(layer: layer)
        case .timerEnd(let layer):
            guard let layer = map(layer) else { return nil }
            next.trigger = .timerEnd(layer: layer)
        case .click, .delay: break
        }
        switch action {
        case .toggleVisibility(let targets):
            let targets = targets.compactMap(map)
            if targets.isEmpty { return nil }
            next.action = .toggleVisibility(targets: targets)
        case .playAnimation(let targets):
            let targets = targets.compactMap(map)
            if targets.isEmpty { return nil }
            next.action = .playAnimation(targets: targets)
        case .timer(let what, let targets):
            let targets = targets.compactMap(map)
            if targets.isEmpty { return nil }
            next.action = .timer(what, targets: targets)
        case .navigate, .back, .openOverlay, .closeOverlay: break
        }
        return next
    }
}

/// The direction a frame's content scrolls in prototype playback when it overflows the frame.
public enum ScrollDirection: String, Sendable, CaseIterable { case none, vertical, horizontal }

/// The look a layer takes on in one state during prototype playback; nil fields keep the layer's own value.
public struct LayerStyle: Equatable, Sendable {
    public var fill: DesignColor?
    public var opacity: Double?
    public init(fill: DesignColor? = nil, opacity: Double? = nil) { self.fill = fill; self.opacity = opacity }
}

public enum EffectType: String, Sendable, CaseIterable {
    case dropShadow = "drop-shadow", innerShadow = "inner-shadow", layerBlur = "layer-blur", backgroundBlur = "background-blur", noise, texture, glass,
         shader, transform3D = "transform-3d", perspective
    public var isShadow: Bool { self == .dropShadow || self == .innerShadow }
    /// Marked Beta in the add menu: these turn layers only on screen; layout, selection, and hit testing still use their flat
    /// rectangles (ADR 0012).
    public var isBeta: Bool { self == .transform3D || self == .perspective }
    /// The add menu's groups, as in the effects menu design: the established effects, then Shader, then the Beta ones.
    public var menuGroup: Int { isBeta ? 2 : self == .shader ? 1 : 0 }

    /// Whether a layer of `type` takes this effect. Noise, texture, glass, and shaders paint over a layer's area, so only
    /// frames, rectangles, and ellipses do. Perspective is how a frame's children are seen, so only frames take it.
    public func supports(_ type: NodeType) -> Bool {
        switch self {
        case .noise, .texture, .glass, .shader: return type == .frame || type == .rectangle || type == .ellipse
        case .perspective: return type == .frame
        default: return type.hasEffects
        }
    }
}

/// How a texture combines with what is under it in its layer.
public enum TextureBlend: String, Sendable, CaseIterable {
    case normal, multiply, screen, overlay, softLight = "soft-light"
}

/// One entry in a layer's effects list. A shadow uses color, offset, radius, and spread; a blur uses only `radius`; noise uses
/// color, size, density, and seed (see `NoiseTile`); a texture uses its image, size (the tile width), opacity, and blend;
/// glass uses radius (its backdrop blur), saturation, color (the tint drawn over the backdrop), and highlight; a 3D transform
/// uses rotateX, rotateY, and translateZ; perspective uses distance, originX, and originY; a shader uses shader (a
/// `ShaderCatalog` id), shaderParams (every parameter of that entry), opacity, and blend.
/// Shadows of frames, rectangles,
/// ellipses, and images follow the layer's shape (spread grows or shrinks it); those of text and icons follow the glyphs and
/// ignore spread. A drop shadow is not drawn under the layer itself, so it does not show through a see-through fill.
public struct DesignEffect: Equatable, Sendable {
    public var type: EffectType
    public var visible: Bool
    public var color: DesignColor
    public var x: Double
    public var y: Double
    /// The blur radius in points; a Gaussian blur with a standard deviation of half of it.
    public var radius: Double
    public var spread: Double
    /// Noise: the side of a grain in points. Texture: the width of one tile in points; its height follows the image.
    public var size: Double
    /// Noise only: the share of grain cells drawn, 0–1.
    public var density: Double
    /// Noise only: picks the grain pattern; the same seed gives the same grains everywhere.
    public var seed: Int
    /// Texture only: the PNG, JPEG, or SVG that is tiled; saved in files as base64.
    public var texture: Data?
    /// Texture only: 0–1.
    public var opacity: Double
    /// Texture only.
    public var blend: TextureBlend
    /// Glass only: how much the blurred backdrop's colors are boosted, 0–2 (1 leaves them).
    public var saturation: Double
    /// Glass only: the opacity, 0–1, of a light edge along the inside of the shape's top.
    public var highlight: Double
    /// 3D transform only: degrees about the layer's horizontal and vertical center lines, and points toward the viewer.
    public var rotateX: Double
    public var rotateY: Double
    public var translateZ: Double
    /// Perspective only: how far in front of the frame its children are seen from, in points, and from where, as fractions of
    /// the frame's width and height.
    public var distance: Double
    public var originX: Double
    public var originY: Double
    /// Shader only: the `ShaderCatalog` entry drawn, and a value for each of its parameters.
    public var shader: String
    public var shaderParams: [String: ShaderValue]

    /// `color` defaults to black at 25% opacity for a shadow, black at 20% for noise, and white at 20% for glass; `size` to 1
    /// for noise and 64 for a texture; `radius` to 4, or 20 for glass.
    public init(type: EffectType, visible: Bool = true, color: DesignColor? = nil, x: Double = 0, y: Double = 4,
                radius: Double? = nil, spread: Double = 0, size: Double? = nil, density: Double = 0.5, seed: Int = 0,
                texture: Data? = nil, opacity: Double = 1, blend: TextureBlend = .normal, saturation: Double = 1.4, highlight: Double = 0.5,
                rotateX: Double = 0, rotateY: Double = 0, translateZ: Double = 0, distance: Double = 800, originX: Double = 0.5,
                originY: Double = 0.5) {
        self.type = type; self.visible = visible; self.x = x; self.y = y; self.radius = radius ?? (type == .glass ? 20 : 4); self.spread = spread
        self.color = color ?? (type == .glass ? DesignColor(r: 1, g: 1, b: 1, a: 51.0 / 255)
                               : DesignColor(r: 0, g: 0, b: 0, a: type == .noise ? 51.0 / 255 : 64.0 / 255))
        self.size = size ?? (type == .texture ? 64 : 1); self.density = density; self.seed = seed
        self.texture = texture; self.opacity = opacity; self.blend = blend; self.saturation = saturation; self.highlight = highlight
        self.rotateX = rotateX; self.rotateY = rotateY; self.translateZ = translateZ
        self.distance = distance; self.originX = originX; self.originY = originY
        // A new shader effect draws the catalog's first entry with its defaults.
        let first = ShaderCatalog.all[0]
        self.shader = type == .shader ? first.id : ""
        self.shaderParams = type == .shader ? first.defaults : [:]
    }

    public static let maximumRadius = 250.0
    public static let noiseSizes = 0.5...8.0
    public static let textureSizes = 4.0...1024.0
    /// Past 80° a layer turns edge-on and vanishes.
    public static let maximumRotation = 80.0
    public static let maximumDepth = 1000.0
    public static let perspectiveDistances = 100.0...10_000.0
}

/// How a layer looks while the pointer is over it and while it is pressed during prototype playback.
public struct LayerStates: Equatable, Sendable {
    public var hover: LayerStyle?
    public var pressed: LayerStyle?
    public init(hover: LayerStyle? = nil, pressed: LayerStyle? = nil) { self.hover = hover; self.pressed = pressed }
    /// Seconds a layer takes to change into and out of a state.
    public static let transitionDuration = 0.15
}

public enum NodeType: String, Sendable, CaseIterable {
    case frame, rectangle, ellipse, text, image, icon, entityTable = "entity-table", group, shape, connector

    /// The default name of a new layer.
    public var title: String {
        switch self {
        case .frame: return L("Frame")
        case .rectangle: return L("Rectangle")
        case .ellipse: return L("Ellipse")
        case .text: return L("Text")
        case .image: return L("Image")
        case .icon: return L("Icon")
        case .entityTable: return L("Entity Table")
        case .group: return L("Group")
        case .shape: return L("Shape")
        case .connector: return L("Connector")
        }
    }

    public var hasChildren: Bool { self == .frame || self == .group || self == .shape }
    public var hasCornerRadius: Bool { self == .frame || self == .rectangle || self == .image }
    public var hasEffects: Bool { self != .group && self != .connector }
}

/// One node in the layer tree. Coordinates are relative to the parent node, and the order of `children` is the stacking order (later ones on top).
public struct DesignNode: Equatable, Sendable, Identifiable {
    public var id: String
    public var type: NodeType
    public var name: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var visible = true
    public var locked = false
    public var opacity = 1.0
    public var fill: DesignColor?
    public var stroke: DesignStroke?
    public var cornerRadius = 0.0
    public var clipsContent = true
    public var sizing = Sizing.fixed
    public var text: DesignText?
    public var image: DesignImage?
    public var icon: DesignIcon?
    /// Shape layers only. Their `text` is optional and centered in the shape.
    public var shape: DesignShape?
    /// Entity tables only.
    public var table: EntityTable? {
        @inlinable get { tableBox?.table }
        set { tableBox = newValue.map(EntityTableBox.init) }
    }
    @usableFromInline var tableBox: EntityTableBox?
    public var layout: AutoLayout?
    /// In the order they are performed.
    public var interactions: [DesignInteraction] = []
    /// Frames only.
    public var scroll = ScrollDirection.none
    /// Stays in place, above the scrolled content, when its parent frame scrolls.
    public var fixedOnScroll = false
    public var states: LayerStates?
    public var animation: LayerAnimation?
    /// Image layers only: set when the layer is a version snapshot of a frame.
    public var versionSnapshot: VersionSnapshot?
    /// Drawn in order: later effects on top.
    public var effects: [DesignEffect] = []
    /// Frames only: grids, columns, and rows drawn over the frame on the editing canvas, in the order they were added.
    public var layoutGuides: [LayoutGuide] = []
    public var children: [DesignNode] = []
    /// The component fields below, held out of line and nil on a layer that has none: copying a node then costs one pointer
    /// instead of three reference-counted values, so documents without components walk and copy the tree as fast as before.
    @usableFromInline var componentBox: ComponentBox?
    /// Set on a main component: the source that instances mirror.
    public var component: Bool {
        @inlinable get { componentBox?.fields.component ?? false }
        set { componentFields.component = newValue }
    }
    /// On an instance's root layer: the id of its main component.
    public var instance: String? {
        @inlinable get { componentBox?.fields.instance }
        set { componentFields.instance = newValue }
    }
    /// On every layer inside an instance, the root included: the id of the layer in the main component that it mirrors.
    public var source: String? {
        @inlinable get { componentBox?.fields.source }
        set { componentFields.source = newValue }
    }
    /// On layers inside an instance: the property paths this layer overrides, so they no longer follow the main component.
    public var overrides: Set<String> {
        @inlinable get { componentBox?.fields.overrides ?? [] }
        set { componentFields.overrides = newValue }
    }

    /// On a component set: its variant property names, in display order.
    public var componentSet: [String]? {
        @inlinable get { componentBox?.fields.componentSet }
        set { componentFields.componentSet = newValue }
    }
    /// On a variant (a main component directly inside a component set): its value for each of the set's properties.
    public var variant: [String: String]? {
        @inlinable get { componentBox?.fields.variant }
        set { componentFields.variant = newValue }
    }

    /// On a connector: its ends, routing, and style. Held in the same out-of-line storage, so other layers do not grow.
    public var connector: DesignConnector? {
        get { componentBox?.fields.connector }
        set { componentFields.connector = newValue }
    }

    /// Turns with a text layer's timer in playback. Held out of line like `connector`.
    public var timerRotation: TimerRotation? {
        get { componentBox?.fields.timerRotation }
        set { componentFields.timerRotation = newValue }
    }

    private var componentFields: ComponentFields {
        get { componentBox?.fields ?? ComponentFields() }
        set { componentBox = newValue == ComponentFields() ? nil : ComponentBox(newValue) }
    }

    public init(id: String, type: NodeType, name: String? = nil, x: Double = 0, y: Double = 0,
                width: Double = 100, height: Double = 100) {
        self.id = id; self.type = type; self.name = name ?? type.title
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var frame: Rect {
        get { Rect(x: x, y: y, width: width, height: height) }
        set { x = newValue.x; y = newValue.y; width = newValue.width; height = newValue.height }
    }
}

/// A layer's component fields (`DesignNode.component`, `instance`, `source`, `overrides`, `componentSet`, `variant`), `connector`, and `timerRotation`.
@usableFromInline struct ComponentFields: Equatable, Sendable {
    @usableFromInline var component = false
    @usableFromInline var instance: String?
    @usableFromInline var source: String?
    @usableFromInline var overrides: Set<String> = []
    @usableFromInline var componentSet: [String]?
    @usableFromInline var variant: [String: String]?
    var connector: DesignConnector?
    var timerRotation: TimerRotation?
}

/// Immutable storage for a layer's component fields; never holds the defaults (the node keeps nil instead), so two nodes are
/// equal exactly when their fields are.
@usableFromInline final class ComponentBox: Equatable, Sendable {
    @usableFromInline let fields: ComponentFields
    init(_ fields: ComponentFields) { self.fields = fields }
    @usableFromInline static func == (lhs: ComponentBox, rhs: ComponentBox) -> Bool { lhs === rhs || lhs.fields == rhs.fields }
}

/// A design document: the ordered list of top-level layers and the annotations pinned to them.
public struct DesignDocument: Equatable, Sendable {
    public static let format = "fudehand.design"
    /// The format name written before the product was renamed; files carrying it still open.
    static let legacyFormat = "ui-atlas.design"
    /// 2 added layer interactions, 3 layer animations and text sequences, 4 scrolling, layer states, overlays, and visibility
    /// toggles, 5 icon layers, 6 version snapshots, 7 annotations, 8 frame layout guides, 9 effects, 10 components, 11 component sets and variants,
    /// 12 entity tables, 13 connectors, 14 several interactions per layer, their triggers, and animations an interaction starts, 15 shape
    /// layers, stroke dashes, and italic and underlined text, 16 connector ends on field rows and cardinalities,
    /// 17 image sequences and the move animation, 18 progress animations,
    /// 19 timers and layers that turn with them, 20 fixed connector ends past a rotated shape's rectangle; older files open unchanged
    /// and are written as the current version.
    public static let formatVersion = 20
    public static let fileExtension = "fudehand"

    public var nodes: [DesignNode]
    /// Notes pinned to layers, in the order they were added (ADR 0011).
    public var annotations: [DesignAnnotation]
    /// What a new connector starts with.
    public var connectorStyle = ConnectorStyle()
    /// How connectors that do not say otherwise cross those below them.
    public var connectorJumps = ConnectorJump.none
    public init(nodes: [DesignNode] = [], annotations: [DesignAnnotation] = []) { self.nodes = nodes; self.annotations = annotations }

    public static func decode(_ data: Data) throws -> DesignDocument {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              [format, legacyFormat].contains(object["format"] as? String) else { throw DesignError(L("Not a Fudehand project file")) }
        guard let version = object["version"] as? NSNumber, !DesignJSON.isBool(version), version.doubleValue == version.doubleValue.rounded(),
              version.intValue >= 1 else {
            throw DesignError(L("Project file is missing its format version"))
        }
        if version.intValue > formatVersion {
            throw DesignError(L("File was created by a newer version of Fudehand (format version %d); upgrade Fudehand to open it", version.intValue))
        }
        guard let nodes = object["nodes"] as? [Any] else { throw DesignError(L("Project file is missing nodes")) }
        let annotations: [Any]
        switch object["annotations"] {
        case nil, is NSNull: annotations = []
        case let list as [Any]: annotations = list
        default: throw DesignError("annotations must be an array")
        }
        var document = DesignDocument(nodes: try nodes.map { try DesignJSON.node(from: $0) },
                                      annotations: try annotations.map(DesignAnnotation.from))
        let settings = DesignJSON.Reader(object: object, owner: "document", path: "")
        if let style = try settings.child("connectorStyle") { document.connectorStyle = try DesignJSON.connectorStyle(style) }
        document.connectorJumps = try settings.choice("connectorJumps", default: .none)
        try document.validateUniqueIDs()
        try document.validateComponents()
        try document.validateAnnotations()
        // Broken component references never stop a file from opening: those instances open detached, the rest synced.
        ComponentSync.repair(&document)
        document.pruneAnnotations()
        return document
    }

    public func encoded() throws -> Data {
        var object: [String: Any] = ["format": Self.format, "version": Self.formatVersion,
                                     "nodes": nodes.map { DesignJSON.object($0, includeImageData: true) }]
        if !annotations.isEmpty { object["annotations"] = annotations.map(\.object) }
        if connectorStyle != ConnectorStyle() { object["connectorStyle"] = DesignJSON.connectorStyleObject(connectorStyle) }
        if connectorJumps != .none { object["connectorJumps"] = connectorJumps.rawValue }
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(UInt8(ascii: "\n"))
        return data
    }

    func validateUniqueIDs() throws {
        var seen = Set<String>()
        var duplicate: String?
        forEach { node in if !seen.insert(node.id).inserted, duplicate == nil { duplicate = node.id } }
        if let duplicate { throw DesignError("Duplicate layer id: \(duplicate)") }
    }

    /// The structural component rules: a main component is not an instance and is not inside a main component or an instance; `source`
    /// and `overrides` appear only inside an instance. A component set is a frame outside components, instances, and other sets whose
    /// children are all variants; a variant has a value for each of the set's properties, and no two variants share all values. Missing
    /// main components, cycles, and mismatched sources are not errors here.
    func validateComponents() throws {
        func validateSet(_ node: DesignNode, properties: [String]) throws {
            var seenNames = Set<String>()
            for name in properties {
                if name.isEmpty { throw DesignError("Layer \(node.id): variant property names cannot be empty") }
                if !seenNames.insert(name).inserted { throw DesignError("Layer \(node.id): duplicate variant property \(name)") }
            }
            var seenValues = Set<[String]>()
            for child in node.children {
                guard child.component, let values = child.variant else {
                    throw DesignError("Layer \(child.id): only variants can be inside component set \(node.id)")
                }
                if Set(values.keys) != seenNames {
                    throw DesignError("Layer \(child.id): variant values must match the properties of component set \(node.id)")
                }
                if values.values.contains(where: \.isEmpty) { throw DesignError("Layer \(child.id): variant values cannot be empty") }
                if !seenValues.insert(properties.map { values[$0]! }).inserted {
                    throw DesignError("Layer \(child.id): another variant of component set \(node.id) has the same values")
                }
            }
        }
        func visit(_ nodes: [DesignNode], inComponent: Bool, inInstance: Bool, inSet: Bool, parentIsSet: Bool) throws {
            for node in nodes {
                if node.component {
                    if node.instance != nil { throw DesignError("Layer \(node.id): a main component cannot be an instance") }
                    if inComponent { throw DesignError("Layer \(node.id): a main component cannot be inside another main component") }
                    if inInstance { throw DesignError("Layer \(node.id): a main component cannot be inside an instance") }
                }
                if node.variant != nil {
                    if !node.component { throw DesignError("Layer \(node.id): a variant must be a main component") }
                    if !parentIsSet { throw DesignError("Layer \(node.id): variant is only allowed directly inside a component set") }
                }
                if let properties = node.componentSet {
                    if node.type != .frame { throw DesignError("Layer \(node.id): a component set must be a frame") }
                    if node.component || node.instance != nil {
                        throw DesignError("Layer \(node.id): a component set cannot be a main component or an instance")
                    }
                    if inComponent || inInstance || inSet {
                        throw DesignError("Layer \(node.id): a component set cannot be inside a main component, an instance, or another component set")
                    }
                    try validateSet(node, properties: properties)
                }
                let insideInstance = inInstance || node.instance != nil
                if !insideInstance {
                    if node.source != nil { throw DesignError("Layer \(node.id): source is only allowed inside an instance") }
                    if !node.overrides.isEmpty { throw DesignError("Layer \(node.id): overrides are only allowed inside an instance") }
                }
                try visit(node.children, inComponent: inComponent || node.component, inInstance: insideInstance,
                          inSet: inSet || node.componentSet != nil, parentIsSet: node.componentSet != nil)
            }
        }
        try visit(nodes, inComponent: false, inInstance: false, inSet: false, parentIsSet: false)
    }

    /// Depth-first traversal of all nodes.
    public func forEach(_ body: (DesignNode) -> Void) {
        func visit(_ nodes: [DesignNode]) { for node in nodes { body(node); visit(node.children) } }
        visit(nodes)
    }

    public var nodeCount: Int { var count = 0; forEach { _ in count += 1 }; return count }
}
