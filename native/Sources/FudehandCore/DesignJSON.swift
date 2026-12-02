import Foundation
import ImageIO

/// The single conversion and validation between design nodes and JSON: reading project files and the Agent creating and updating layers all go through here.
public enum DesignJSON {
    static let nodeKeys: Set<String> = ["id", "type", "name", "x", "y", "width", "height", "visible", "locked", "opacity", "fill",
                                        "stroke", "cornerRadius", "clipsContent", "sizing", "text", "image", "icon", "table", "shape", "layout", "interaction", "animation",
                                        "scroll", "fixedOnScroll", "states", "versionSnapshot", "layoutGuides", "effects", "children",
                                        "component", "instance", "source", "overrides", "componentSet", "variant", "connector", "timerRotation"]
    /// The component fields: read from files and the clipboard, but never changed by an update.
    public static let componentKeys: Set<String> = ["component", "instance", "source", "overrides", "componentSet", "variant"]
    /// The nested objects that are merged field by field on update. `interaction`, `animation`, `states`, `effects`, `timerRotation`, `text.sequence`,
    /// `text.timer`, and `image.sequence` are not among them, nor is the `layoutGuides` array: an update replaces them whole.
    static let nestedKeys: Set<String> = ["stroke", "sizing", "text", "image", "icon", "table", "shape", "layout", "padding", "versionSnapshot",
                                          "connector", "start", "end"]

    /// The upper limit on the absolute value of every numeric field.
    public static let maximumMagnitude = 1_000_000.0

    static func isBool(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }

    // MARK: Reading

    /// Reads a JSON object field by field; error messages carry the layer id and the field path.
    struct Reader {
        let object: [String: Any]
        let owner: String
        let path: String

        func fail(_ text: String) -> DesignError { DesignError("Layer \(owner): \(text)") }
        func name(_ key: String) -> String { path.isEmpty ? key : "\(path).\(key)" }

        func checkKeys(_ allowed: Set<String>) throws {
            if let unknown = object.keys.filter({ !allowed.contains($0) }).sorted().first { throw fail("unsupported field \(name(unknown))") }
        }

        func value(_ key: String) -> Any? {
            guard let value = object[key], !(value is NSNull) else { return nil }
            return value
        }

        func number(_ key: String, default fallback: Double? = nil, min: Double? = nil, max: Double? = nil) throws -> Double {
            guard let raw = value(key) else {
                if let fallback { return fallback }
                throw fail("missing \(name(key))")
            }
            guard let number = raw as? NSNumber, !DesignJSON.isBool(number), number.doubleValue.isFinite else {
                throw fail("\(name(key)) must be a number")
            }
            let result = number.doubleValue
            // Coordinates and sizes are limited to a sane range, so extreme values do not overflow rendering and UI conversions.
            guard abs(result) <= DesignJSON.maximumMagnitude else { throw fail("\(name(key)) is out of range (absolute value must not exceed 1000000)") }
            if let min, result < min { throw fail(min == 0 ? "\(name(key)) must not be negative" : "\(name(key)) must not be less than \(format(min))") }
            if let max, result > max { throw fail("\(name(key)) must not be greater than \(format(max))") }
            return result
        }

        func integer(_ key: String, default fallback: Double? = nil, min: Double? = nil, max: Double? = nil) throws -> Int {
            let result = try number(key, default: fallback, min: min, max: max)
            guard result == result.rounded() else { throw fail("\(name(key)) must be an integer") }
            return Int(result)
        }

        func optionalNumber(_ key: String, min: Double) throws -> Double? {
            value(key) == nil ? nil : try number(key, min: min)
        }

        func bool(_ key: String, default fallback: Bool) throws -> Bool {
            guard let raw = value(key) else { return fallback }
            guard let number = raw as? NSNumber, DesignJSON.isBool(number) else { throw fail("\(name(key)) must be true or false") }
            return number.boolValue
        }

        func string(_ key: String, default fallback: String? = nil) throws -> String {
            guard let raw = value(key) else {
                if let fallback { return fallback }
                throw fail("missing \(name(key))")
            }
            guard var text = raw as? String else { throw fail("\(name(key)) must be a string") }
            // JSONSerialization hands back bridged NSStrings that keep non-ASCII text in UTF-16; stored natively, find
            // (`DesignFind`) can compare their UTF-8 bytes instead of converting every layer's text on every search (#257).
            text.makeContiguousUTF8()
            return text
        }

        func choice<T: RawRepresentable & CaseIterable>(_ key: String, default fallback: T) throws -> T where T.RawValue == String {
            guard value(key) != nil else { return fallback }
            let text = try string(key)
            guard let result = T(rawValue: text) else {
                throw fail("\(name(key)) must be one of \(T.allCases.map(\.rawValue).joined(separator: ", ")); got \(text)")
            }
            return result
        }

        func color(_ key: String, default fallback: DesignColor? = nil) throws -> DesignColor? {
            guard value(key) != nil else { return fallback }
            do { return try DesignColor(hex: try string(key)) } catch let error as DesignError {
                throw fail("\(name(key)) \(error.message)")
            }
        }

        func child(_ key: String) throws -> Reader? {
            guard let raw = value(key) else { return nil }
            guard let object = raw as? [String: Any] else { throw fail("\(name(key)) must be an object") }
            return Reader(object: object, owner: owner, path: name(key))
        }

        private func format(_ value: Double) -> String {
            value == value.rounded() ? String(Int(value)) : String(value)
        }
    }

    /// Builds and validates a node (with its children) from a JSON object. `id` must already be present.
    public static func node(from value: Any) throws -> DesignNode {
        guard let object = value as? [String: Any] else { throw DesignError("Layer must be a JSON object") }
        guard let raw = object["id"] else { throw DesignError("Layer is missing id") }
        guard let id = raw as? String, !id.isEmpty else { throw DesignError("Layer id must be a non-empty string") }
        let reader = Reader(object: object, owner: id, path: "")
        try reader.checkKeys(nodeKeys)
        let typeName = try reader.string("type")
        guard let type = NodeType(rawValue: typeName) else {
            throw reader.fail("unknown type \(typeName); must be one of \(NodeType.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        func unsupported(_ key: String, _ allowed: Bool) throws {
            if !allowed, reader.value(key) != nil { throw reader.fail("\(type.rawValue) does not support \(key)") }
        }
        try unsupported("children", type.hasChildren)
        try unsupported("cornerRadius", type.hasCornerRadius)
        try unsupported("clipsContent", type == .frame)
        try unsupported("layout", type == .frame)
        try unsupported("scroll", type == .frame)
        try unsupported("layoutGuides", type == .frame)
        try unsupported("text", type == .text || type == .shape)
        try unsupported("image", type == .image)
        try unsupported("icon", type == .icon)
        try unsupported("shape", type == .shape)
        try unsupported("table", type == .entityTable)
        try unsupported("versionSnapshot", type == .image)
        try unsupported("effects", type.hasEffects)
        try unsupported("connector", type == .connector)
        try unsupported("fill", type != .connector)

        var node = DesignNode(id: id, type: type, name: try reader.string("name", default: type.title),
                              x: try reader.number("x", default: 0), y: try reader.number("y", default: 0),
                              width: try reader.number("width", default: 100, min: 0),
                              height: try reader.number("height", default: 100, min: 0))
        node.visible = try reader.bool("visible", default: true)
        node.locked = try reader.bool("locked", default: false)
        node.opacity = try reader.number("opacity", default: 1, min: 0, max: 1)
        node.fill = try reader.color("fill")
        if let stroke = try reader.child("stroke") {
            try stroke.checkKeys(["color", "width", "dash"])
            if type != .shape, stroke.value("dash") != nil { throw reader.fail("\(type.rawValue) does not support stroke.dash") }
            node.stroke = DesignStroke(color: try stroke.color("color", default: .black)!, width: try stroke.number("width", default: 1, min: 0),
                                       dash: try dash(stroke))
        }
        node.cornerRadius = try reader.number("cornerRadius", default: 0, min: 0)
        node.clipsContent = try reader.bool("clipsContent", default: true)
        if let sizing = try reader.child("sizing") {
            try sizing.checkKeys(["horizontal", "vertical"])
            node.sizing = Sizing(horizontal: try sizing.choice("horizontal", default: .fixed), vertical: try sizing.choice("vertical", default: .fixed))
        }
        if type == .text, reader.value("text") == nil { throw reader.fail("text layer is missing text") }
        if let text = try reader.child("text") {
            // A shape's text is laid out in the shape, so it has no size of its own.
            if type == .shape {
                for key in ["autoResize", "sequence", "timer"] where text.value(key) != nil { throw reader.fail("shape does not support text.\(key)") }
            }
            try text.checkKeys(["content", "fontSize", "fontWeight", "fontFamily", "color", "align", "lineHeight", "autoResize", "sequence", "italic", "underline", "timer"])
            let family = try text.string("fontFamily", default: "")
            node.text = DesignText(content: try text.string("content", default: ""),
                                   fontSize: try text.number("fontSize", default: 16, min: 1),
                                   fontWeight: try text.integer("fontWeight", default: 400, min: 100, max: 900),
                                   fontFamily: family.isEmpty ? nil : family,
                                   color: try text.color("color", default: .black)!,
                                   align: try text.choice("align", default: type == .shape ? .center : .left),
                                   lineHeight: try text.optionalNumber("lineHeight", min: 0.1),
                                   autoResize: try text.choice("autoResize", default: type == .shape ? .none : .widthAndHeight),
                                   sequence: try text.child("sequence").map(sequence),
                                   italic: try text.bool("italic", default: false),
                                   underline: try text.bool("underline", default: false))
            node.text?.timer = try text.child("timer").map(timer)
            if node.text?.timer != nil, node.text?.sequence != nil { throw reader.fail("text.timer and text.sequence cannot both be set") }
        }
        if type == .image {
            guard let image = try reader.child("image") else { throw reader.fail("image layer is missing image") }
            try image.checkKeys(["data", "fit", "sequence"])
            let sequence = try image.child("sequence").map(imageSequence)
            var data = sequence?.items.first?.data
            if data == nil || image.value("data") != nil {
                guard let still = Data(base64Encoded: try image.string("data"), options: .ignoreUnknownCharacters), isImage(still) else {
                    throw reader.fail("image.data must be a base64-encoded PNG, JPEG, or SVG")
                }
                guard data == nil || data == still else {
                    throw reader.fail("image.data is the first image of image.sequence; set image.sequence to null to show a still image")
                }
                data = still
            }
            node.image = DesignImage(data: data!, fit: try image.choice("fit", default: .fill), sequence: sequence)
        }
        if type == .icon {
            guard let icon = try reader.child("icon") else { throw reader.fail("icon layer is missing icon") }
            try icon.checkKeys(["name", "color"])
            // Only the name's form is checked here: whether the icon exists depends on the icon libraries on this Mac, and a file
            // naming an icon this Mac lacks still opens (the layer draws a placeholder).
            let name = try icon.string("name")
            guard IconLibrary.parse(name) != nil else {
                throw reader.fail("icon.name must be <library>/<name> with library one of \(IconLibrary.allCases.map(\.rawValue).joined(separator: ", ")); got \(name)")
            }
            node.icon = DesignIcon(name: name, color: try icon.color("color", default: .black)!)
        }
        if type == .shape {
            guard let shape = try reader.child("shape") else { throw reader.fail("shape layer is missing shape") }
            try shape.checkKeys(["kind", "rotation"])
            guard shape.value("kind") != nil else { throw reader.fail("missing shape.kind") }
            node.shape = DesignShape(kind: try shape.choice("kind", default: .process),
                                     rotation: try shape.number("rotation", default: 0, min: -360, max: 360))
        }
        if type == .connector {
            guard let connector = try reader.child("connector") else { throw reader.fail("connector layer is missing connector") }
            node.connector = try self.connector(connector)
        }
        if type == .entityTable {
            guard let table = try reader.child("table") else { throw reader.fail("entity-table layer is missing table") }
            node.table = try entityTable(table)
            if table.value("rowHeight") == nil, reader.value("height") != nil { try setTableHeight(&node) }
        }
        if let layout = try reader.child("layout") {
            try layout.checkKeys(["direction", "spacing", "padding", "align", "crossAlign"])
            var padding = EdgeInsets()
            if let inset = try layout.child("padding") {
                try inset.checkKeys(["top", "right", "bottom", "left"])
                padding = EdgeInsets(top: try inset.number("top", default: 0, min: 0), right: try inset.number("right", default: 0, min: 0),
                                     bottom: try inset.number("bottom", default: 0, min: 0), left: try inset.number("left", default: 0, min: 0))
            }
            node.layout = AutoLayout(direction: try layout.choice("direction", default: .vertical),
                                     spacing: try layout.number("spacing", default: 0),
                                     padding: padding,
                                     align: try layout.choice("align", default: .start),
                                     crossAlign: try layout.choice("crossAlign", default: .start))
        }
        if let value = reader.value("interaction") {
            if let object = value as? [String: Any] {
                node.interactions = [try interaction(Reader(object: object, owner: id, path: "interaction"))]
            } else if let list = value as? [[String: Any]] {
                node.interactions = try list.enumerated().map { index, object in
                    try interaction(Reader(object: object, owner: id, path: "interaction[\(index)]"))
                }
            } else {
                throw reader.fail("interaction must be an object or an array of objects")
            }
        }
        node.scroll = try reader.choice("scroll", default: .none)
        node.fixedOnScroll = try reader.bool("fixedOnScroll", default: false)
        node.component = try reader.bool("component", default: false)
        if reader.value("instance") != nil { node.instance = try reader.string("instance") }
        if reader.value("source") != nil { node.source = try reader.string("source") }
        if let raw = reader.value("overrides") {
            guard let list = raw as? [Any], list.allSatisfy({ $0 is String }) else { throw reader.fail("overrides must be an array of strings") }
            node.overrides = Set(list.map { $0 as! String })
        }
        if let raw = reader.value("componentSet") {
            guard let list = raw as? [Any], list.allSatisfy({ $0 is String }) else { throw reader.fail("componentSet must be an array of strings") }
            node.componentSet = list.map { $0 as! String }
        }
        if let raw = reader.value("variant") {
            guard let values = raw as? [String: Any], values.values.allSatisfy({ $0 is String }) else {
                throw reader.fail("variant must be an object of strings")
            }
            node.variant = values.mapValues { $0 as! String }
        }
        if let states = try reader.child("states") {
            try states.checkKeys(["hover", "pressed"])
            func style(_ key: String) throws -> LayerStyle? {
                guard let style = try states.child(key) else { return nil }
                try style.checkKeys(["fill", "opacity"])
                return LayerStyle(fill: try style.color("fill"), opacity: style.value("opacity") == nil ? nil : try style.number("opacity", min: 0, max: 1))
            }
            let value = LayerStates(hover: try style("hover"), pressed: try style("pressed"))
            node.states = value == LayerStates() ? nil : value
        }
        if let animation = try reader.child("animation") {
            node.animation = try self.animation(animation)
            if let animation = node.animation, !animation.type.supports(type) {
                throw reader.fail("\(type.rawValue) does not support \(animation.type.rawValue) animations")
            }
        }
        node.timerRotation = try reader.child("timerRotation").map(timerRotation)
        if let snapshot = try reader.child("versionSnapshot") {
            try snapshot.checkKeys(["frame", "createdAt", "note"])
            // Component sync can bring the two together; a file holding both still opens. `apply` refuses to set them.
            node.image?.sequence = nil
            let frame = try snapshot.string("frame")
            guard !frame.isEmpty else { throw reader.fail("\(snapshot.name("frame")) must be a non-empty frame id") }
            let text = try snapshot.string("createdAt")
            guard let date = VersionSnapshot.date(text) else {
                throw reader.fail("\(snapshot.name("createdAt")) must be an ISO 8601 date and time such as 2026-11-20T09:30:00Z; got \(text)")
            }
            node.versionSnapshot = VersionSnapshot(frame: frame, createdAt: date, note: try snapshot.string("note", default: ""))
        }
        if let effects = reader.value("effects") {
            guard let list = effects as? [Any], let objects = list as? [[String: Any]] else { throw reader.fail("effects must be an array of objects") }
            node.effects = try objects.enumerated().map { index, object in
                try effect(Reader(object: object, owner: id, path: "effects[\(index)]"))
            }
            if let unsupported = node.effects.first(where: { !$0.type.supports(type) }) {
                throw reader.fail("\(type.rawValue) does not support \(unsupported.type.rawValue) effects")
            }
            for single in [EffectType.glass, .transform3D, .perspective] where node.effects.filter({ $0.type == single }).count > 1 {
                throw reader.fail("a layer takes at most one \(single.rawValue) effect")
            }
            let glass = node.effects.filter { $0.type == .glass }.count
            // Glass already blurs what is under the layer; a background blur as well would blur it twice.
            if glass == 1, node.effects.contains(where: { $0.type == .backgroundBlur }) {
                throw reader.fail("glass and background-blur cannot be on the same layer")
            }
        }
        if let guides = reader.value("layoutGuides") {
            guard let list = guides as? [[String: Any]] else { throw reader.fail("layoutGuides must be an array of objects") }
            node.layoutGuides = try list.enumerated().map { index, object in
                try layoutGuide(Reader(object: object, owner: id, path: "layoutGuides[\(index)]"))
            }
        }
        if let children = reader.value("children") {
            guard let list = children as? [Any] else { throw reader.fail("children must be an array") }
            node.children = try list.map(node(from:))
        }
        return node
    }

    private static func dash(_ stroke: Reader) throws -> [Double] {
        guard let raw = stroke.value("dash") else { return [] }
        let error = stroke.fail("\(stroke.name("dash")) must be an array of at most \(DesignStroke.maximumDashes) numbers greater than 0")
        guard let list = raw as? [NSNumber], list.count <= DesignStroke.maximumDashes else { throw error }
        for number in list where isBool(number) || !(number.doubleValue > 0 && number.doubleValue <= maximumMagnitude) { throw error }
        return list.map(\.doubleValue)
    }

    /// Gives an entity table the height it was asked for, through its row height; refused when no allowed row height gives it.
    private static func setTableHeight(_ node: inout DesignNode) throws {
        guard let table = node.table else { return }
        let rows = Double(table.visibleFields.count + 1), range = EntityTable.rowHeights
        guard (range.lowerBound * rows...range.upperBound * rows).contains(node.height) else {
            throw DesignError("Layer \(node.id): height must be from \(Int(range.lowerBound * rows)) to \(Int(range.upperBound * rows)) for this table (row height 12–200)")
        }
        node.setHeight(node.height)
    }

    static let actions = ["navigate", "back", "open-overlay", "close-overlay", "toggle-visibility", "play-animation"] + TimerAction.allCases.map(\.rawValue)
    static let triggers = ["click", "after-delay", "animation-end", "timer-end"]

    static func interaction(_ reader: Reader) throws -> DesignInteraction {
        let name = try reader.string("trigger", default: "click")
        let trigger: InteractionTrigger, keys: Set<String>
        switch name {
        case "click": (trigger, keys) = (.click, ["trigger"])
        case "after-delay":
            (trigger, keys) = (.delay(try reader.number("delay", min: 0, max: InteractionTrigger.maximumDelay)), ["trigger", "delay"])
        case "animation-end", "timer-end":
            let layer = try reader.string("layer")
            guard !layer.isEmpty else { throw reader.fail("\(reader.name("layer")) must be a non-empty layer id") }
            (trigger, keys) = (name == "timer-end" ? .timerEnd(layer: layer) : .animationEnd(layer: layer), ["trigger", "layer"])
        default: throw reader.fail("\(reader.name("trigger")) must be one of \(triggers.joined(separator: ", ")); got \(name)")
        }
        return DesignInteraction(try action(reader, triggerKeys: keys), trigger: trigger)
    }

    private static func action(_ reader: Reader, triggerKeys: Set<String>) throws -> InteractionAction {
        let action = try reader.string("action")
        func checkKeys(_ keys: Set<String>) throws { try reader.checkKeys(keys.union(triggerKeys)) }
        func targets() throws -> [String] {
            guard let list = reader.value("targets") else { throw reader.fail("missing \(reader.name("targets"))") }
            guard let targets = list as? [String], !targets.isEmpty, !targets.contains("") else {
                throw reader.fail("\(reader.name("targets")) must be a non-empty array of layer ids")
            }
            return targets
        }
        func destination() throws -> String {
            let destination = try reader.string("destination")
            guard !destination.isEmpty else { throw reader.fail("\(reader.name("destination")) must be a non-empty frame id") }
            return destination
        }
        switch action {
        case "back":
            try checkKeys(["action"])
            return .back
        case "close-overlay":
            try checkKeys(["action"])
            return .closeOverlay
        case "navigate":
            try checkKeys(["action", "destination", "transition"])
            return .navigate(destination: try destination(), transition: try transition(reader))
        case "open-overlay":
            try checkKeys(["action", "destination", "position", "background", "closeOnOutsideClick", "transition"])
            let overlay = OverlaySettings(position: try reader.choice("position", default: .center), background: try reader.color("background"),
                                          closeOnOutsideClick: try reader.bool("closeOnOutsideClick", default: true))
            return .openOverlay(destination: try destination(), overlay: overlay, transition: try transition(reader))
        case "toggle-visibility":
            try checkKeys(["action", "targets"])
            return .toggleVisibility(targets: try targets())
        case "play-animation":
            try checkKeys(["action", "targets"])
            return .playAnimation(targets: try targets())
        default:
            if let timer = TimerAction(rawValue: action) {
                try checkKeys(["action", "targets"])
                return .timer(timer, targets: try targets())
            }
            throw reader.fail("\(reader.name("action")) must be one of \(actions.joined(separator: ", ")); got \(action)")
        }
    }

    static func transition(_ reader: Reader) throws -> PrototypeTransition {
        guard let value = try reader.child("transition") else { return PrototypeTransition() }
        try value.checkKeys(["type", "duration", "easing"])
        return PrototypeTransition(type: try value.choice("type", default: .none),
                                   duration: try value.number("duration", default: 0.3, min: 0, max: PrototypeTransition.maximumDuration),
                                   easing: try value.choice("easing", default: .easeOut))
    }

    static func animation(_ reader: Reader) throws -> LayerAnimation {
        let type: AnimationType = try reader.choice("type", default: .fadeIn)
        guard reader.value("type") != nil else { throw reader.fail("missing \(reader.name("type"))") }
        var keys: Set<String> = ["type", "duration", "delay", "easing", "repeat", "start"]
        if type == .slideIn { keys.formUnion(["from", "distance"]) }
        if type == .pulse { keys.insert("property") }
        if type == .move { keys.formUnion(["direction", "distance", "alternate"]) }
        if type == .progress { keys.formUnion(["from", "startRatio", "endRatio"]) }
        try reader.checkKeys(keys)
        var animation = LayerAnimation(type: type)
        animation.from = try reader.choice("from", default: animation.from)
        animation.distance = try reader.number("distance", default: animation.distance, min: 0, max: LayerAnimation.maximumDistance)
        animation.direction = try reader.choice("direction", default: animation.direction)
        animation.alternate = try reader.bool("alternate", default: animation.alternate)
        animation.property = try reader.choice("property", default: animation.property)
        animation.startRatio = try reader.number("startRatio", default: animation.startRatio, min: 0, max: 1)
        animation.endRatio = try reader.number("endRatio", default: animation.endRatio, min: 0, max: 1)
        animation.duration = try reader.number("duration", default: animation.duration, max: LayerAnimation.maximumDuration)
        guard animation.duration > 0 else { throw reader.fail("\(reader.name("duration")) must be greater than 0") }
        animation.delay = try reader.number("delay", default: 0, min: 0, max: LayerAnimation.maximumDelay)
        animation.easing = try reader.choice("easing", default: animation.easing)
        animation.start = try reader.choice("start", default: .appear)
        if let count = reader.value("repeat") {
            if count as? String == "infinite" {
                animation.repeatCount = nil
            } else if let number = count as? NSNumber, !isBool(number), number.doubleValue == number.doubleValue.rounded(),
                      (1...Double(LayerAnimation.maximumRepeat)).contains(number.doubleValue) {
                animation.repeatCount = number.intValue
            } else {
                throw reader.fail("\(reader.name("repeat")) must be an integer from 1 to \(LayerAnimation.maximumRepeat) or \"infinite\"")
            }
        }
        return animation
    }

    static func effect(_ reader: Reader) throws -> DesignEffect {
        guard reader.value("type") != nil else { throw reader.fail("missing \(reader.name("type"))") }
        let type: EffectType = try reader.choice("type", default: .dropShadow)
        try reader.checkKeys(type.isShadow ? ["type", "visible", "color", "x", "y", "radius", "spread"]
                             : type == .noise ? ["type", "visible", "color", "size", "density", "seed"]
                             : type == .texture ? ["type", "visible", "image", "size", "opacity", "blend"]
                             : type == .glass ? ["type", "visible", "radius", "saturation", "tint", "highlight"]
                             : type == .transform3D ? ["type", "visible", "rotateX", "rotateY", "translateZ"]
                             : type == .perspective ? ["type", "visible", "distance", "originX", "originY"]
                             : type == .shader ? ["type", "visible", "shader", "params", "opacity", "blend"] : ["type", "visible", "radius"])
        var effect = DesignEffect(type: type)
        effect.visible = try reader.bool("visible", default: true)
        if type == .transform3D {
            let turn = DesignEffect.maximumRotation, depth = DesignEffect.maximumDepth
            effect.rotateX = try reader.number("rotateX", default: 0, min: -turn, max: turn)
            effect.rotateY = try reader.number("rotateY", default: 0, min: -turn, max: turn)
            effect.translateZ = try reader.number("translateZ", default: 0, min: -depth, max: depth)
            return effect
        }
        if type == .perspective {
            let range = DesignEffect.perspectiveDistances
            effect.distance = try reader.number("distance", default: effect.distance, min: range.lowerBound, max: range.upperBound)
            effect.originX = try reader.number("originX", default: effect.originX, min: 0, max: 1)
            effect.originY = try reader.number("originY", default: effect.originY, min: 0, max: 1)
            return effect
        }
        if type == .noise {
            effect.color = try reader.color("color", default: effect.color)!
            effect.size = try reader.number("size", default: effect.size, min: DesignEffect.noiseSizes.lowerBound, max: DesignEffect.noiseSizes.upperBound)
            effect.density = try reader.number("density", default: effect.density, min: 0, max: 1)
            effect.seed = try reader.integer("seed", default: Double(effect.seed), min: 0)
            return effect
        }
        if type == .texture {
            guard let image = try reader.child("image") else { throw reader.fail("\(reader.path) texture is missing image") }
            try image.checkKeys(["data"])
            guard let data = Data(base64Encoded: try image.string("data"), options: .ignoreUnknownCharacters), isImage(data) else {
                throw reader.fail("\(image.name("data")) must be a base64-encoded PNG, JPEG, or SVG")
            }
            effect.texture = data
            effect.size = try reader.number("size", default: effect.size, min: DesignEffect.textureSizes.lowerBound,
                                            max: DesignEffect.textureSizes.upperBound)
            effect.opacity = try reader.number("opacity", default: effect.opacity, min: 0, max: 1)
            effect.blend = try reader.choice("blend", default: effect.blend)
            return effect
        }
        if type == .shader {
            let id = try reader.string("shader")
            guard let entry = ShaderCatalog.entry(id) else {
                throw reader.fail("\(reader.name("shader")) must be one of \(ShaderCatalog.all.map(\.id).joined(separator: ", ")); got \(id)")
            }
            effect.shader = id
            effect.shaderParams = entry.defaults
            if let params = try reader.child("params") {
                try params.checkKeys(Set(entry.parameters.map(\.name)))
                for parameter in entry.parameters {
                    switch parameter.defaultValue {
                    case .number(let fallback):
                        let range = parameter.range ?? -maximumMagnitude...maximumMagnitude
                        effect.shaderParams[parameter.name] = .number(try params.number(parameter.name, default: fallback,
                                                                                       min: range.lowerBound, max: range.upperBound))
                    case .color(let fallback):
                        if let raw = params.value(parameter.name), !(raw is String) {
                            throw params.fail("\(params.name(parameter.name)) must be a string")
                        }
                        effect.shaderParams[parameter.name] = .color(try params.color(parameter.name, default: fallback)!)
                    }
                }
            }
            effect.opacity = try reader.number("opacity", default: effect.opacity, min: 0, max: 1)
            effect.blend = try reader.choice("blend", default: effect.blend)
            return effect
        }
        effect.radius = try reader.number("radius", default: effect.radius, min: 0, max: DesignEffect.maximumRadius)
        if type == .glass {
            effect.saturation = try reader.number("saturation", default: effect.saturation, min: 0, max: 2)
            effect.color = try reader.color("tint", default: effect.color)!
            effect.highlight = try reader.number("highlight", default: effect.highlight, min: 0, max: 1)
        }
        if type.isShadow {
            effect.color = try reader.color("color", default: effect.color)!
            effect.x = try reader.number("x", default: effect.x)
            effect.y = try reader.number("y", default: effect.y)
            effect.spread = try reader.number("spread", default: effect.spread)
        }
        return effect
    }

    static func sequence(_ reader: Reader) throws -> TextSequence {
        try reader.checkKeys(["items", "interval", "loop"])
        guard let raw = reader.value("items") else { throw reader.fail("missing \(reader.name("items"))") }
        guard let items = raw as? [Any], let strings = items as? [String], (1...TextSequence.maximumItems).contains(strings.count) else {
            throw reader.fail("\(reader.name("items")) must hold 1 to \(TextSequence.maximumItems) strings")
        }
        return TextSequence(items: strings,
                            interval: try reader.number("interval", default: 1, min: TextSequence.minimumInterval, max: TextSequence.maximumInterval),
                            loop: try reader.bool("loop", default: false))
    }

    static func timer(_ reader: Reader) throws -> TextTimer {
        try reader.checkKeys(["direction", "from", "format", "start"])
        let direction: TimerDirection = try reader.choice("direction", default: .up)
        guard reader.value("direction") != nil else { throw reader.fail("missing \(reader.name("direction"))") }
        let from = try reader.number("from", default: 0, min: 0, max: TextTimer.maximumSeconds)
        guard direction == .up || from > 0 else { throw reader.fail("\(reader.name("from")) must be greater than 0 to count down") }
        return TextTimer(direction: direction, from: from, format: try reader.choice("format", default: .minutesSeconds),
                         start: try reader.choice("start", default: .appear))
    }

    static func timerRotation(_ reader: Reader) throws -> TimerRotation {
        try reader.checkKeys(["timer", "secondsPerTurn"])
        let timer = try reader.string("timer")
        guard !timer.isEmpty else { throw reader.fail("\(reader.name("timer")) must be a non-empty layer id") }
        return TimerRotation(timer: timer, secondsPerTurn: try reader.number("secondsPerTurn", default: 60, min: TimerRotation.minimumSecondsPerTurn,
                                                                             max: TextTimer.maximumSeconds))
    }

    /// An item that is an animated GIF becomes one item per frame, as PNG with the frame's own duration. Limits are checked before
    /// any frame is decoded.
    static func imageSequence(_ reader: Reader) throws -> ImageSequence {
        try reader.checkKeys(["items", "loop"])
        guard let raw = reader.value("items") else { throw reader.fail("missing \(reader.name("items"))") }
        let countError = reader.fail("\(reader.name("items")) must hold 1 to \(ImageSequence.maximumItems) images")
        guard let list = raw as? [Any], let objects = list as? [[String: Any]], (1...ImageSequence.maximumItems).contains(objects.count) else { throw countError }
        func checkBytes(_ bytes: Int) throws {
            if bytes > ImageSequence.maximumBytes { throw reader.fail("\(reader.name("items")) hold more than \(ImageSequence.maximumBytes >> 20) MB of images") }
        }
        var sources: [(data: Data, duration: Double?)] = []
        for (index, object) in objects.enumerated() {
            let item = Reader(object: object, owner: reader.owner, path: "\(reader.name("items"))[\(index)]")
            try item.checkKeys(["data", "duration"])
            guard let data = Data(base64Encoded: try item.string("data"), options: .ignoreUnknownCharacters), isImage(data) else {
                throw item.fail("\(item.name("data")) must be a base64-encoded PNG, JPEG, SVG, or GIF")
            }
            let range = ImageSequence.durations
            sources.append((data, item.value("duration") == nil ? nil : try item.number("duration", min: range.lowerBound, max: range.upperBound)))
        }
        guard sources.reduce(0, { $0 + (ImageSequence.gifFrames($1.data) ?? 1) }) <= ImageSequence.maximumItems else { throw countError }
        try checkBytes(sources.reduce(0) { $0 + $1.data.count })
        guard sources.reduce(0, { $0 + ImageSequence.pixels($1.data) }) <= ImageSequence.maximumPixels else {
            throw reader.fail("\(reader.name("items")) hold more than \(ImageSequence.maximumPixels >> 20) megapixels")
        }
        var items: [ImageSequence.Item] = []
        for (index, source) in sources.enumerated() {
            if ImageSequence.gifFrames(source.data) != nil {
                guard let frames = ImageSequence.items(ofGIF: source.data) else {
                    throw reader.fail("\(reader.name("items"))[\(index)].data is a GIF that could not be read")
                }
                items += frames.map { ImageSequence.Item(data: $0.data, duration: source.duration ?? $0.duration) }
            } else {
                items.append(ImageSequence.Item(data: source.data, duration: source.duration ?? ImageSequence.defaultDuration))
            }
        }
        try checkBytes(items.reduce(0) { $0 + $1.data.count })
        return ImageSequence(items: items, loop: try reader.bool("loop", default: !sources.contains { ImageSequence.playsOnce($0.data) }))
    }

    static func layoutGuide(_ reader: Reader) throws -> LayoutGuide {
        guard reader.value("type") != nil else { throw reader.fail("missing \(reader.name("type"))") }
        var guide = LayoutGuide(type: try reader.choice("type", default: .grid))
        if guide.type == .grid {
            try reader.checkKeys(["type", "size", "color", "visible"])
            guide.size = try reader.number("size", default: guide.size, min: 1)
        } else {
            try reader.checkKeys(["type", "count", "align", "width", "gutter", "margin", "color", "visible"])
            guide.count = try reader.integer("count", default: Double(guide.count), min: 1, max: Double(LayoutGuide.maximumCount))
            guide.align = try reader.choice("align", default: guide.align)
            if guide.align == .stretch, reader.value("width") != nil {
                throw reader.fail("\(reader.name("width")) only applies when align is start, center, or end")
            }
            guide.width = try reader.number("width", default: guide.width, min: 1)
            guide.gutter = try reader.number("gutter", default: guide.gutter, min: 0)
            guide.margin = try reader.number("margin", default: guide.margin, min: 0)
        }
        guide.color = try reader.color("color", default: guide.color)!
        guide.visible = try reader.bool("visible", default: true)
        return guide
    }

    static func layoutGuideObject(_ guide: LayoutGuide) -> [String: Any] {
        var object: [String: Any] = ["type": guide.type.rawValue, "color": guide.color.hex, "visible": guide.visible]
        if guide.type == .grid {
            object["size"] = guide.size
        } else {
            object["count"] = guide.count; object["align"] = guide.align.rawValue
            object["gutter"] = guide.gutter; object["margin"] = guide.margin
            if guide.align != .stretch { object["width"] = guide.width }
        }
        return object
    }

    static func isImage(_ data: Data) -> Bool {
        if let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 { return true }
        return isSVG(data)
    }

    /// Whether the data is well-formed XML whose root element is `svg`. ImageIO does not read SVG, and drawing it needs AppKit, so this
    /// only checks the structure: an SVG the system cannot draw passes and shows up blank.
    public static func isSVG(_ data: Data) -> Bool {
        let parser = XMLParser(data: data)
        // Reports the local name, so a root written as `<svg:svg xmlns:svg="…">` is recognized too.
        parser.shouldProcessNamespaces = true
        let root = RootElement()
        parser.delegate = root
        return parser.parse() && root.name == "svg"
    }

    private final class RootElement: NSObject, XMLParserDelegate {
        var name: String?
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            if name == nil { name = elementName }
        }
    }

    // MARK: Writing

    /// The JSON form of a node; default values are omitted. When `includeImageData` is false, image data is replaced by its byte count, for the Agent to read.
    public static func object(_ node: DesignNode, includeImageData: Bool, includeChildren: Bool = true) -> [String: Any] {
        var object: [String: Any] = ["id": node.id, "type": node.type.rawValue, "name": node.name,
                                     "x": node.x, "y": node.y, "width": node.width, "height": node.height]
        if !node.visible { object["visible"] = false }
        if node.locked { object["locked"] = true }
        if node.opacity != 1 { object["opacity"] = node.opacity }
        if let fill = node.fill { object["fill"] = fill.hex }
        if let stroke = node.stroke {
            var value: [String: Any] = ["color": stroke.color.hex, "width": stroke.width]
            if !stroke.dash.isEmpty { value["dash"] = stroke.dash }
            object["stroke"] = value
        }
        if node.type.hasCornerRadius, node.cornerRadius != 0 { object["cornerRadius"] = node.cornerRadius }
        if node.type == .frame, !node.clipsContent { object["clipsContent"] = false }
        if node.sizing != .fixed { object["sizing"] = ["horizontal": node.sizing.horizontal.rawValue, "vertical": node.sizing.vertical.rawValue] }
        if let text = node.text {
            var value: [String: Any] = ["content": text.content, "fontSize": text.fontSize, "fontWeight": text.fontWeight,
                                        "color": text.color.hex, "align": text.align.rawValue]
            if node.type != .shape { value["autoResize"] = text.autoResize.rawValue }
            if text.italic { value["italic"] = true }
            if text.underline { value["underline"] = true }
            if let family = text.fontFamily { value["fontFamily"] = family }
            if let lineHeight = text.lineHeight { value["lineHeight"] = lineHeight }
            if let sequence = text.sequence { value["sequence"] = ["items": sequence.items, "interval": sequence.interval, "loop": sequence.loop] }
            if let timer = text.timer {
                var object: [String: Any] = ["direction": timer.direction.rawValue, "from": timer.from, "format": timer.format.rawValue]
                if timer.start != .appear { object["start"] = timer.start.rawValue }
                value["timer"] = object
            }
            object["text"] = value
        }
        if let image = node.image {
            var value: [String: Any] = ["fit": image.fit.rawValue]
            if let sequence = image.sequence {
                // The first item is the still image, so it is not written twice.
                value["sequence"] = ["loop": sequence.loop, "items": sequence.items.enumerated().map { index, item -> [String: Any] in
                    ["data": includeImageData ? item.data.base64EncodedString() : placeholder(index, item), "duration": item.duration]
                }]
            } else {
                value["data"] = includeImageData ? image.data.base64EncodedString() : placeholder(image.data)
            }
            object["image"] = value
        }
        if let icon = node.icon { object["icon"] = ["name": icon.name, "color": icon.color.hex] }
        if let shape = node.shape {
            var value: [String: Any] = ["kind": shape.kind.rawValue]
            if shape.rotation != 0 { value["rotation"] = shape.rotation }
            object["shape"] = value
        }
        if let connector = node.connector { object["connector"] = connectorObject(connector) }
        if let table = node.table { object["table"] = entityTableObject(table) }
        if let layout = node.layout {
            object["layout"] = ["direction": layout.direction.rawValue, "spacing": layout.spacing,
                                "padding": ["top": layout.padding.top, "right": layout.padding.right,
                                            "bottom": layout.padding.bottom, "left": layout.padding.left],
                                "align": layout.align.rawValue, "crossAlign": layout.crossAlign.rawValue]
        }
        func transition(_ value: PrototypeTransition) -> [String: Any] {
            ["type": value.type.rawValue, "duration": value.duration, "easing": value.easing.rawValue]
        }
        let interactions = node.interactions.map { interaction -> [String: Any] in
            var value: [String: Any]
            switch interaction.action {
            case .navigate(let destination, let how):
                value = ["action": "navigate", "destination": destination, "transition": transition(how)]
            case .back: value = ["action": "back"]
            case .openOverlay(let destination, let overlay, let how):
                value = ["action": "open-overlay", "destination": destination, "position": overlay.position.rawValue,
                         "closeOnOutsideClick": overlay.closeOnOutsideClick, "transition": transition(how)]
                if let background = overlay.background { value["background"] = background.hex }
            case .closeOverlay: value = ["action": "close-overlay"]
            case .toggleVisibility(let targets): value = ["action": "toggle-visibility", "targets": targets]
            case .playAnimation(let targets): value = ["action": "play-animation", "targets": targets]
            case .timer(let what, let targets): value = ["action": what.rawValue, "targets": targets]
            }
            switch interaction.trigger {
            case .click: break
            case .delay(let seconds): value["trigger"] = "after-delay"; value["delay"] = seconds
            case .animationEnd(let layer): value["trigger"] = "animation-end"; value["layer"] = layer
            case .timerEnd(let layer): value["trigger"] = "timer-end"; value["layer"] = layer
            }
            return value
        }
        // One is written as an object, as files before version 12 have it.
        if !interactions.isEmpty { object["interaction"] = interactions.count == 1 ? interactions[0] : interactions }
        if node.scroll != .none { object["scroll"] = node.scroll.rawValue }
        if node.fixedOnScroll { object["fixedOnScroll"] = true }
        if node.component { object["component"] = true }
        if let instance = node.instance { object["instance"] = instance }
        if let source = node.source { object["source"] = source }
        if !node.overrides.isEmpty { object["overrides"] = node.overrides.sorted() }
        if let componentSet = node.componentSet { object["componentSet"] = componentSet }
        if let variant = node.variant { object["variant"] = variant }
        if let states = node.states {
            func style(_ value: LayerStyle) -> [String: Any] {
                var style: [String: Any] = [:]
                if let fill = value.fill { style["fill"] = fill.hex }
                if let opacity = value.opacity { style["opacity"] = opacity }
                return style
            }
            var value: [String: Any] = [:]
            if let hover = states.hover { value["hover"] = style(hover) }
            if let pressed = states.pressed { value["pressed"] = style(pressed) }
            object["states"] = value
        }
        if let animation = node.animation {
            var value: [String: Any] = ["type": animation.type.rawValue, "duration": animation.duration, "delay": animation.delay,
                                        "easing": animation.easing.rawValue, "repeat": animation.repeatCount.map { $0 as Any } ?? "infinite"]
            if animation.type == .slideIn { value["from"] = animation.from.rawValue; value["distance"] = animation.distance }
            if animation.type == .pulse { value["property"] = animation.property.rawValue }
            if animation.type == .progress {
                value["from"] = animation.from.rawValue
                value["startRatio"] = animation.startRatio
                value["endRatio"] = animation.endRatio
            }
            if animation.start != .appear { value["start"] = animation.start.rawValue }
            if animation.type == .move {
                value["direction"] = animation.direction.rawValue; value["distance"] = animation.distance; value["alternate"] = animation.alternate
            }
            object["animation"] = value
        }
        if let rotation = node.timerRotation { object["timerRotation"] = ["timer": rotation.timer, "secondsPerTurn": rotation.secondsPerTurn] }
        if let snapshot = node.versionSnapshot {
            var value: [String: Any] = ["frame": snapshot.frame, "createdAt": snapshot.timestamp]
            if !snapshot.note.isEmpty { value["note"] = snapshot.note }
            object["versionSnapshot"] = value
        }
        if !node.effects.isEmpty {
            object["effects"] = node.effects.map { effect -> [String: Any] in
                var value: [String: Any] = ["type": effect.type.rawValue]
                if !effect.visible { value["visible"] = false }
                if effect.type == .noise {
                    value["color"] = effect.color.hex; value["size"] = effect.size; value["density"] = effect.density; value["seed"] = effect.seed
                } else if effect.type == .transform3D {
                    value["rotateX"] = effect.rotateX; value["rotateY"] = effect.rotateY; value["translateZ"] = effect.translateZ
                } else if effect.type == .perspective {
                    value["distance"] = effect.distance; value["originX"] = effect.originX; value["originY"] = effect.originY
                } else if effect.type == .shader {
                    value["shader"] = effect.shader
                    value["params"] = effect.shaderParams.mapValues { parameter -> Any in
                        switch parameter {
                        case .number(let number): return number
                        case .color(let color): return color.hex
                        }
                    }
                    value["opacity"] = effect.opacity; value["blend"] = effect.blend.rawValue
                } else if effect.type == .texture {
                    let data = effect.texture ?? Data()
                    value["image"] = ["data": includeImageData ? data.base64EncodedString() : "<\(data.count) bytes>"]
                    value["size"] = effect.size; value["opacity"] = effect.opacity; value["blend"] = effect.blend.rawValue
                } else {
                    value["radius"] = effect.radius
                }
                if effect.type == .glass {
                    value["saturation"] = effect.saturation; value["tint"] = effect.color.hex; value["highlight"] = effect.highlight
                }
                if effect.type.isShadow {
                    value["color"] = effect.color.hex; value["x"] = effect.x; value["y"] = effect.y; value["spread"] = effect.spread
                }
                return value
            }
        }
        if !node.layoutGuides.isEmpty { object["layoutGuides"] = node.layoutGuides.map(layoutGuideObject) }
        if includeChildren, !node.children.isEmpty {
            object["children"] = node.children.map { self.object($0, includeImageData: includeImageData) }
        }
        return object
    }

    /// What the Agent reads instead of a still image's data.
    private static func placeholder(_ data: Data) -> String { "<\(data.count) bytes>" }

    /// What the Agent reads instead of an image sequence item's data.
    private static func placeholder(_ index: Int, _ item: ImageSequence.Item) -> String { "<image \(index + 1): \(item.data.count) bytes>" }

    // MARK: Patching

    /// Applies a partial field patch to a node: nested objects are merged field by field, and null clears a field; the whole node is validated again, and on failure the node is unchanged.
    public static func apply(_ changes: [String: Any], to node: inout DesignNode) throws {
        for key in ["id", "type", "children"] + componentKeys.sorted() where changes[key] != nil {
            throw DesignError("Layer \(node.id): cannot change \(key)")
        }
        if node.type == .connector {
            for key in ["width", "height"] where changes[key] != nil {
                throw DesignError("Layer \(node.id): \(key) of a connector follows its route; change its ends instead")
            }
            if (changes["connector"] as? [String: Any])?["route"] != nil { throw DesignError("Layer \(node.id): cannot change connector.route") }
        }
        var object = self.object(node, includeImageData: true, includeChildren: false)
        merge(node.type == .connector ? replacingAttachments(changes) : changes, into: &object)
        // Effects are replaced whole, and the Agent reads a texture's image as "<N bytes>" (see `object`), so a texture sent back
        // with that placeholder, at the place in the list where the same texture is, keeps its image.
        if var effects = object["effects"] as? [[String: Any]] {
            for index in effects.indices where index < node.effects.count {
                guard node.effects[index].type == .texture, let current = node.effects[index].texture,
                      effects[index]["type"] as? String == EffectType.texture.rawValue,
                      var image = effects[index]["image"] as? [String: Any], image["data"] as? String == "<\(current.count) bytes>" else { continue }
                image["data"] = current.base64EncodedString()
                effects[index]["image"] = image
            }
            object["effects"] = effects
        }
        if let patch = changes["image"] as? [String: Any], let current = node.image, var image = object["image"] as? [String: Any] {
            if patch["sequence"] is [String: Any], var sequence = image["sequence"] as? [String: Any],
               var items = sequence["items"] as? [[String: Any]] {
                // An item sent back as its placeholder keeps its image, wherever in the list it is now; so does the still image.
                let kept = current.sequence.map { Dictionary(uniqueKeysWithValues: $0.items.enumerated().map { (placeholder($0, $1), $1.data) }) }
                    ?? [placeholder(current.data): current.data]
                for index in items.indices {
                    if let text = items[index]["data"] as? String, let data = kept[text] { items[index]["data"] = data.base64EncodedString() }
                }
                sequence["items"] = items
                image["sequence"] = sequence
                // A still image gives way to the new sequence's first one.
                if patch["data"] == nil { image["data"] = nil }
            } else if image["sequence"] == nil, image["data"] == nil {
                // Without its sequence the layer shows the first image.
                image["data"] = current.data.base64EncodedString()
            }
            object["image"] = image
        }
        if changes["image"] != nil || changes["versionSnapshot"] != nil, object["versionSnapshot"] != nil,
           (object["image"] as? [String: Any])?["sequence"] != nil {
            throw DesignError("Layer \(node.id): a version snapshot does not support image.sequence")
        }
        var next = try self.node(from: object)
        // An entity table's height follows its row height, so a height on its own sets the row height.
        if let height = changes["height"], !(height is NSNull), (changes["table"] as? [String: Any])?["rowHeight"] == nil {
            try setTableHeight(&next)
        }
        // Unchanged images keep sharing their bytes with the undo history instead of the copies read back here.
        if next.image == node.image { next.image = node.image }
        next.children = node.children
        node = next
    }

    static func merge(_ changes: [String: Any], into object: inout [String: Any]) {
        for (key, value) in changes {
            if value is NSNull {
                object.removeValue(forKey: key)
            } else if nestedKeys.contains(key), let patch = value as? [String: Any], var current = object[key] as? [String: Any] {
                merge(patch, into: &current)
                object[key] = current
            } else {
                object[key] = value
            }
        }
    }
}
