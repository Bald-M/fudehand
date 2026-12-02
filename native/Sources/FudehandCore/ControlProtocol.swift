import Foundation

/// Control-channel commands: an external process reads and edits the design document in the running App over a local Unix socket.
public enum ControlCommand: Equatable, Sendable {
    case getState
    case getDocument
    case getNode(String)
    case createNode(parent: String?, index: Int?, node: JSONObject)
    case updateNode(String, changes: JSONObject)
    case deleteNodes([String])
    /// Copies layers (the selection when `ids` is nil) to the pasteboard; `cut` also deletes them.
    case copyNodes(ids: [String]?, cut: Bool)
    /// Pastes the layers on the pasteboard, as Edit › Paste does with the current selection.
    case paste
    /// Duplicates layers (the selection when `ids` is nil).
    case duplicateNodes(ids: [String]?)
    /// Turns a layer into a main component.
    case createComponent(String)
    /// Inserts an instance of a main component; a nil `x` or `y` with no `parent` places it as an inserted layer is placed.
    case createInstance(component: String, parent: String?, index: Int?, x: Double?, y: Double?)
    case listComponents
    /// Resets overrides of a layer inside an instance: the named properties, or all of them when nil.
    case resetOverrides(String, properties: [String]?)
    case detachInstance([String])
    /// Wraps main components in a new component set, each becoming a variant.
    case combineAsVariants([String])
    /// Sets a component set's variant property names in order; `rename` maps current names to new ones.
    case setVariantProperties(String, properties: [String], rename: [String: String])
    /// Sets some of a variant's values.
    case setVariant(String, values: [String: String])
    /// Copies a variant (or a component set's last variant) into its set.
    case addVariant(String)
    /// Switches instances to the variant that has the given values (the others they already have are kept where they can be).
    case switchVariant([String], values: [String: String])
    /// Inserts a layer into a connector, which is split in two.
    case splitConnector(String, node: String)
    /// Sets fields of the document's connector style, its line jumps, or both.
    case setConnectorDefaults(style: JSONObject?, jumps: ConnectorJump?)
    case moveNode(String, parent: String?, index: Int?)
    case select([String])
    case undo
    case redo
    case newDocument(discard: Bool)
    case openDocument(String, discard: Bool)
    case saveDocument(String?)
    case focusNodes([String])
    case fitAll
    case zoom(Double)
    case nodeSnapshot(String, scale: Double)
    case saveVersionSnapshot(frame: String, note: String)
    case listVersionSnapshots(frame: String?)
    case listFonts
    /// The built-in shaders a shader effect can draw, with their parameters (`ShaderCatalog`).
    case listShaders
    case listShapes(query: String)
    case importFont(String)
    case searchIcons(query: String, library: IconLibrary?, limit: Int)
    /// Layers whose text content or name contains the query (`DesignFind`), at most `limit` of them.
    case findNodes(query: String, limit: Int)
    /// Selection colors of the given layers, or of the selection when `ids` is nil.
    case listColors(ids: [String]?)
    case replaceColor(from: DesignColor, to: DesignColor, ids: [String]?)
    /// Opens the prototype window from `frame` (a top-level frame), or, when nil, where Play Prototype starts.
    case playPrototype(frame: String?)
    case getPrototypePlayback
    case closePrototype
    case showLaunchWindow
    /// Closes the editor window as its close button does, returning to the launch window with a new empty document.
    case closeEditorWindow(discard: Bool)
    case listRecents
    case openRecent(String, discard: Bool)
    case removeRecent(String)
    case clearRecents
    case listTemplates(query: String?)
    case newDocumentFromTemplate(String, discard: Bool)
    case exportHTML(String, directory: String)
    /// `ids` nil means the selection, or the whole document when the selection holds no entity table.
    case exportSQL(SQLDialect, ids: [String]?)
    // Chat panel conversations. A nil conversation means the selected one.
    case listConversations
    case getConversation(UUID?)
    case openConversation(UUID)
    case newConversation
    case closeConversation(UUID)
    case deleteConversation(UUID)
    case clearConversation(UUID?)
    /// `context` holds layer ids; `mode` switches the conversation first, nil keeps its mode.
    case sendMessage(UUID?, text: String, context: [String], mode: ChatMode?)
    /// A nil mode leaves plan or goal mode.
    case setMode(UUID?, mode: ChatMode?)
    /// Confirms the plan made in plan mode, as Run Plan does.
    case runPlan(UUID?, context: [String])
    case stopReply(UUID?)
    case regenerateReply(UUID?)
    case editLastMessage(UUID?, text: String, context: [String])
    /// A nil answer skips the question.
    case answerQuestion(UUID?, answer: String?)
    case compactConversation(UUID?)
    case getInterface
    case updateInterface(language: AppLanguage?, appearance: Appearance?)
    case getModels
    case updateModelProvider(String, model: String?, baseUrl: String?, use: Bool)
    case listModels(String, baseUrl: String?)
    case setAPIKey(String, key: String)
    case deleteAPIKey(String)
    case getConnectors
    case setConnector(AgentConnector, connected: Bool)
    case setView(ViewChange)
    /// All annotations, or those on one layer.
    case listAnnotations(node: String?)
    /// Pins a new annotation to a layer (`x` and `y` relative to the layer; nil means its center), or replies to one when `replyTo` is set.
    case addAnnotation(node: String?, x: Double?, y: Double?, text: String, replyTo: String?)
    case updateAnnotation(String, text: String)
    case deleteAnnotation(String)
}

/// The inspector's tabs: the properties panel, the prototype settings, and the chat panel.
public enum InspectorTab: String, CaseIterable, Sendable { case design, prototype, chat }

/// The left sidebar's tabs: the layers panel and the shape library.
public enum SidebarTab: String, CaseIterable, Sendable { case layers, shapes }

/// A change to the editor view, outside the design document: the canvas tool, the inspector, the sidebar's tab, and which layers the layers panel collapses.
/// A nil field is left as it is.
public struct ViewChange: Equatable, Sendable {
    public var tool: CanvasTool?
    public var inspector: Bool?
    public var inspectorTab: InspectorTab?
    public var sidebarTab: SidebarTab?
    public var expand: [String]
    public var collapse: [String]

    public init(tool: CanvasTool? = nil, inspector: Bool? = nil, inspectorTab: InspectorTab? = nil, sidebarTab: SidebarTab? = nil, expand: [String] = [], collapse: [String] = []) {
        self.tool = tool; self.inspector = inspector; self.inspectorTab = inspectorTab; self.sidebarTab = sidebarTab; self.expand = expand; self.collapse = collapse
    }
}

/// The App's appearance setting; raw values are what is saved.
public enum Appearance: String, CaseIterable, Sendable {
    case system, light, dark
}

/// A JSON object carried as is (a layer definition or a field patch), validated by `DesignJSON`.
public struct JSONObject: Equatable, @unchecked Sendable {
    public let value: [String: Any]
    public init(_ value: [String: Any]) { self.value = value }
    public static func == (a: JSONObject, b: JSONObject) -> Bool { NSDictionary(dictionary: a.value).isEqual(to: b.value) }
}

/// The request id is echoed back as is, so the caller can match the response.
public enum ControlID: Equatable, Sendable {
    case int(Int)
    case string(String)

    var json: Any {
        switch self {
        case .int(let value): return value
        case .string(let value): return value
        }
    }
}

public struct ControlRequest: Equatable, Sendable {
    public let id: ControlID?
    public let command: ControlCommand
    /// The chat panel conversation whose Agent sent the request; nil for any other caller.
    public let caller: UUID?
}

public struct ControlFailure: Error, Equatable, Sendable {
    public let id: ControlID?
    public let message: String

    public init(id: ControlID?, message: String) {
        self.id = id; self.message = message
    }
}

/// Line-delimited JSON: request `{"id":1,"command":"focus_node","args":{"id":"home"}}`,
/// response `{"id":1,"ok":true,"result":…}` or `{"id":1,"ok":false,"error":"…"}`.
/// A request from the in-App Agent also carries `"caller"`, the id of its conversation, so a command cannot stop, delete, or
/// reconfigure the conversation that sent it.
public enum ControlProtocol {
    public static func parse(_ line: Data) -> Result<ControlRequest, ControlFailure> {
        guard let object = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else {
            return .failure(ControlFailure(id: nil, message: "Request is not valid JSON"))
        }
        let id: ControlID? = (object["id"] as? String).map(ControlID.string) ?? integer(object["id"]).map(ControlID.int)
        do {
            var caller: UUID?
            if let value = object["caller"], !(value is NSNull) {
                guard let text = value as? String, let uuid = UUID(uuidString: text) else { throw Message(text: "Invalid argument type: caller") }
                caller = uuid
            }
            return .success(ControlRequest(id: id, command: try command(object), caller: caller))
        } catch let message as Message {
            return .failure(ControlFailure(id: id, message: message.text))
        } catch {
            return .failure(ControlFailure(id: id, message: "\(error)"))
        }
    }

    public static func success(id: ControlID?, result: Any) -> Data {
        line(["id": id?.json ?? NSNull(), "ok": true, "result": result])
    }

    public static func failure(id: ControlID?, message: String) -> Data {
        line(["id": id?.json ?? NSNull(), "ok": false, "error": message])
    }

    /// The id of a request whose line was cut short, readable only when `id` is the first key (as the Node client writes it).
    public static func leadingID(_ head: Data) -> ControlID? {
        let text = String(decoding: head, as: UTF8.self)
        let pattern = #"^\s*\{\s*"id"\s*:\s*(-?\d+|"(?:[^"\\]|\\.)*")\s*,"#
        guard let range = text.range(of: pattern, options: .regularExpression),
              let literal = text[range].range(of: #"(-?\d+|"(?:[^"\\]|\\.)*")\s*,$"#, options: .regularExpression),
              let value = try? JSONSerialization.jsonObject(with: Data(text[literal].dropLast().utf8), options: .fragmentsAllowed)
        else { return nil }
        return (value as? String).map(ControlID.string) ?? integer(value).map(ControlID.int)
    }

    private struct Message: Error { let text: String }

    private static func command(_ object: [String: Any]) throws -> ControlCommand {
        guard let name = object["command"] else { throw Message(text: "Missing argument: command") }
        guard let name = name as? String else { throw Message(text: "Invalid argument type: command") }
        let args: [String: Any]
        switch object["args"] {
        case nil, is NSNull: args = [:]
        case let value as [String: Any]: args = value
        default: throw Message(text: "Invalid argument type: args")
        }
        func string(_ key: String) throws -> String {
            guard let value = args[key] else { throw Message(text: "Missing argument: \(key)") }
            guard let text = value as? String, !text.isEmpty else { throw Message(text: "Invalid argument type: \(key)") }
            return text
        }
        func jsonObject(_ key: String) throws -> JSONObject {
            guard let value = args[key] else { throw Message(text: "Missing argument: \(key)") }
            guard let dictionary = value as? [String: Any] else { throw Message(text: "Invalid argument type: \(key)") }
            return JSONObject(dictionary)
        }
        func optionalString(_ key: String) throws -> String? {
            switch args[key] {
            case nil, is NSNull: return nil
            default: return try string(key)
            }
        }
        func optionalIndex(_ key: String) throws -> Int? {
            switch args[key] {
            case nil, is NSNull: return nil
            case let value:
                guard let index = integer(value), index >= 0 else { throw Message(text: "Invalid argument type: \(key)") }
                return index
            }
        }
        func strings(_ key: String) throws -> [String] {
            guard let value = args[key] else { throw Message(text: "Missing argument: \(key)") }
            guard let list = value as? [Any], list.allSatisfy({ ($0 as? String)?.isEmpty == false }) else {
                throw Message(text: "Invalid argument type: \(key)")
            }
            return list.map { $0 as! String }
        }
        /// A string-to-string object; `allowEmpty` false rejects `{}`.
        func stringMap(_ key: String, allowEmpty: Bool) throws -> [String: String] {
            guard let value = args[key] else { throw Message(text: "Missing argument: \(key)") }
            guard let object = value as? [String: Any], allowEmpty || !object.isEmpty else { throw Message(text: "Invalid argument type: \(key)") }
            var map: [String: String] = [:]
            for (name, item) in object {
                guard let text = item as? String else { throw Message(text: "Invalid argument type: \(key)") }
                map[name] = text
            }
            return map
        }
        func flag(_ key: String) throws -> Bool {
            guard let value = args[key], !(value is NSNull) else { return false }
            guard let number = value as? NSNumber, isBool(number) else { throw Message(text: "Invalid argument type: \(key)") }
            return number.boolValue
        }
        func conversation(_ key: String = "id") throws -> UUID {
            guard let uuid = UUID(uuidString: try string(key)) else { throw Message(text: "Invalid argument type: \(key)") }
            return uuid
        }
        func optionalConversation() throws -> UUID? {
            switch args["id"] {
            case nil, is NSNull: return nil
            default: return try conversation()
            }
        }
        func layerIDs() throws -> [String] {
            switch args["context"] {
            case nil, is NSNull: return []
            default: return try strings("context")
            }
        }
        func message() throws -> String {
            let text = try string("text")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Message(text: "Invalid argument type: text") }
            return text
        }
        func chatMode(allowingNone: Bool) throws -> ChatMode? {
            let name = try string("mode")
            if allowingNone, name == "none" { return nil }
            guard let mode = ChatMode(rawValue: name) else {
                throw Message(text: "mode must be one of plan, goal\(allowingNone ? ", none" : ""); got \(name)")
            }
            return mode
        }
        /// A string that may be empty (an empty model or base URL means the default); nil when absent.
        func optionalText(_ key: String) throws -> String? {
            switch args[key] {
            case nil, is NSNull: return nil
            case let text as String: return text
            default: throw Message(text: "Invalid argument type: \(key)")
            }
        }
        func choice<T: RawRepresentable & CaseIterable>(_ key: String, _ type: T.Type) throws -> T? where T.RawValue == String {
            guard let name = try optionalString(key) else { return nil }
            guard let value = T(rawValue: name) else {
                throw Message(text: "\(key) must be one of \(T.allCases.map(\.rawValue).joined(separator: ", ")); got \(name)")
            }
            return value
        }
        func required<T>(_ key: String, _ value: T?) throws -> T {
            guard let value else { throw Message(text: "Missing argument: \(key)") }
            return value
        }
        func positive(_ key: String, default fallback: Double? = nil) throws -> Double {
            guard let value = args[key], !(value is NSNull) else {
                if let fallback { return fallback }
                throw Message(text: "Missing argument: \(key)")
            }
            guard let number = value as? NSNumber, !isBool(number), number.doubleValue.isFinite, number.doubleValue > 0 else {
                throw Message(text: "Invalid argument type: \(key)")
            }
            return number.doubleValue
        }
        func color(_ key: String) throws -> DesignColor {
            let hex = try string(key)
            do { return try DesignColor(hex: hex) } catch let error as DesignError { throw Message(text: "\(key): \(error.message)") }
        }
        /// Layer ids that default to the selection when omitted; an explicit empty list names no layers and is rejected.
        func layers() throws -> [String]? {
            switch args["ids"] {
            case nil, is NSNull: return nil
            default:
                let ids = try strings("ids")
                guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
                return ids
            }
        }
        func optionalNumber(_ key: String) throws -> Double? {
            guard let value = args[key], !(value is NSNull) else { return nil }
            guard let number = value as? NSNumber, !isBool(number), number.doubleValue.isFinite else {
                throw Message(text: "Invalid argument type: \(key)")
            }
            return number.doubleValue
        }
        switch name {
        case "get_state": return .getState
        case "get_document": return .getDocument
        case "get_node": return .getNode(try string("id"))
        case "create_node": return .createNode(parent: try optionalString("parent"), index: try optionalIndex("index"), node: try jsonObject("node"))
        case "update_node": return .updateNode(try string("id"), changes: try jsonObject("changes"))
        case "delete_nodes":
            let ids = try strings("ids")
            guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
            return .deleteNodes(ids)
        case "copy_nodes": return .copyNodes(ids: try layers(), cut: try flag("cut"))
        case "paste": return .paste
        case "duplicate_nodes": return .duplicateNodes(ids: try layers())
        case "create_component": return .createComponent(try string("id"))
        case "create_instance":
            return .createInstance(component: try string("component"), parent: try optionalString("parent"), index: try optionalIndex("index"),
                                   x: try optionalNumber("x"), y: try optionalNumber("y"))
        case "list_components": return .listComponents
        case "reset_overrides":
            var properties: [String]?
            if !(args["properties"] == nil || args["properties"] is NSNull) {
                properties = try strings("properties")
                guard properties?.isEmpty == false else { throw Message(text: "Invalid argument type: properties") }
            }
            return .resetOverrides(try string("id"), properties: properties)
        case "detach_instance":
            let ids = try strings("ids")
            guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
            return .detachInstance(ids)
        case "combine_as_variants":
            let ids = try strings("ids")
            guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
            return .combineAsVariants(ids)
        case "set_variant_properties":
            let rename = args["rename"] == nil || args["rename"] is NSNull ? [:] : try stringMap("rename", allowEmpty: true)
            return .setVariantProperties(try string("id"), properties: try strings("properties"), rename: rename)
        case "set_variant": return .setVariant(try string("id"), values: try stringMap("values", allowEmpty: false))
        case "add_variant": return .addVariant(try string("id"))
        case "switch_variant":
            let ids = try strings("ids")
            guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
            return .switchVariant(ids, values: try stringMap("values", allowEmpty: false))
        case "split_connector": return .splitConnector(try string("id"), node: try string("node"))
        case "set_connector_defaults":
            let style = args["style"] == nil || args["style"] is NSNull ? nil : try jsonObject("style")
            let jumps = try choice("jumps", ConnectorJump.self)
            guard style != nil || jumps != nil else { throw Message(text: "Provide style, jumps, or both") }
            return .setConnectorDefaults(style: style, jumps: jumps)
        case "move_node": return .moveNode(try string("id"), parent: try optionalString("parent"), index: try optionalIndex("index"))
        case "select": return .select(try strings("ids"))
        case "undo": return .undo
        case "redo": return .redo
        case "new_document": return .newDocument(discard: try flag("discard"))
        case "open_document": return .openDocument(try string("path"), discard: try flag("discard"))
        case "save_document": return .saveDocument(try optionalString("path"))
        case "focus_node":
            let present = { (key: String) in args[key].map { !($0 is NSNull) } ?? false }
            switch (present("id") ? args["id"] : nil, present("ids") ? args["ids"] : nil) {
            case (nil, nil): throw Message(text: "Missing argument: id or ids")
            case (_?, _?): throw Message(text: "Pass either id or ids, not both")
            case (_?, nil): return .focusNodes([try string("id")])
            case (nil, _?):
                let ids = try strings("ids")
                guard !ids.isEmpty else { throw Message(text: "Invalid argument type: ids") }
                return .focusNodes(ids)
            }
        case "fit_all": return .fitAll
        case "zoom": return .zoom(try positive("scale"))
        case "node_snapshot":
            let scale = try positive("scale", default: 2)
            guard scale <= 4 else { throw Message(text: "Invalid argument type: scale") }
            return .nodeSnapshot(try string("id"), scale: scale)
        case "save_version_snapshot":
            let note: String
            switch args["note"] {
            case nil, is NSNull: note = ""
            case let text as String: note = text
            default: throw Message(text: "Invalid argument type: note")
            }
            return .saveVersionSnapshot(frame: try string("frame"), note: note)
        case "list_version_snapshots": return .listVersionSnapshots(frame: try optionalString("frame"))
        case "list_fonts": return .listFonts
        case "list_shaders": return .listShaders
        case "list_shapes": return .listShapes(query: try optionalString("query") ?? "")
        case "import_font": return .importFont(try string("path"))
        case "search_icons":
            var library: IconLibrary?
            if let name = try optionalString("library") {
                guard let value = IconLibrary(rawValue: name) else {
                    throw Message(text: "library must be one of \(IconLibrary.allCases.map(\.rawValue).joined(separator: ", ")); got \(name)")
                }
                library = value
            }
            let limit = try positive("limit", default: 50)
            guard limit <= 200, limit == limit.rounded() else { throw Message(text: "Invalid argument type: limit") }
            return .searchIcons(query: try string("query"), library: library, limit: Int(limit))
        case "find_nodes":
            let limit = try positive("limit", default: 50)
            guard limit <= 500, limit == limit.rounded() else { throw Message(text: "Invalid argument type: limit") }
            return .findNodes(query: try string("query"), limit: Int(limit))
        case "list_colors": return .listColors(ids: try layers())
        case "replace_color": return .replaceColor(from: try color("from"), to: try color("to"), ids: try layers())
        case "play": return .playPrototype(frame: try optionalString("frame"))
        case "get_playback": return .getPrototypePlayback
        case "close": return .closePrototype
        case "show_launch_window": return .showLaunchWindow
        case "close_editor_window": return .closeEditorWindow(discard: try flag("discard"))
        case "list_recents": return .listRecents
        case "open_recent": return .openRecent(try string("path"), discard: try flag("discard"))
        case "remove_recent": return .removeRecent(try string("path"))
        case "clear_recents": return .clearRecents
        case "list_templates":
            // As in the launch window's search, an empty query lists every template.
            return .listTemplates(query: args["query"] as? String == "" ? "" : try optionalString("query"))
        case "new_document_from_template": return .newDocumentFromTemplate(try string("name"), discard: try flag("discard"))
        case "export_html": return .exportHTML(try string("id"), directory: try string("directory"))
        case "export_sql":
            let name = try string("database")
            guard let dialect = SQLDialect(rawValue: name) else {
                throw Message(text: "database must be one of \(SQLDialect.allCases.map(\.rawValue).joined(separator: ", ")); got \(name)")
            }
            return .exportSQL(dialect, ids: try layers())
        case "list_conversations": return .listConversations
        case "get_conversation": return .getConversation(try optionalConversation())
        case "open_conversation": return .openConversation(try conversation())
        case "new_conversation": return .newConversation
        case "close_conversation": return .closeConversation(try conversation())
        case "delete_conversation": return .deleteConversation(try conversation())
        case "clear_conversation": return .clearConversation(try optionalConversation())
        case "send_message":
            let mode = args["mode"] == nil || args["mode"] is NSNull ? nil : try chatMode(allowingNone: false)
            return .sendMessage(try optionalConversation(), text: try message(), context: try layerIDs(), mode: mode)
        case "set_mode": return .setMode(try optionalConversation(), mode: try chatMode(allowingNone: true))
        case "run_plan": return .runPlan(try optionalConversation(), context: try layerIDs())
        case "stop_reply": return .stopReply(try optionalConversation())
        case "regenerate_reply": return .regenerateReply(try optionalConversation())
        case "edit_last_message": return .editLastMessage(try optionalConversation(), text: try message(), context: try layerIDs())
        case "answer_question":
            let skip = try flag("skip")
            let text = args["text"] == nil || args["text"] is NSNull ? nil : try message()
            guard skip != (text != nil) else { throw Message(text: "Provide either text or skip: true") }
            return .answerQuestion(try optionalConversation(), answer: text)
        case "compact_conversation": return .compactConversation(try optionalConversation())
        case "get_interface": return .getInterface
        case "update_interface":
            let language = try choice("language", AppLanguage.self), appearance = try choice("appearance", Appearance.self)
            guard language != nil || appearance != nil else { throw Message(text: "Provide language, appearance, or both") }
            return .updateInterface(language: language, appearance: appearance)
        case "get_models": return .getModels
        case "update_model_provider":
            let provider = try string("provider")
            let model = try optionalText("model"), baseUrl = try optionalText("baseUrl"), use = try flag("use")
            guard model != nil || baseUrl != nil || use else { throw Message(text: "Provide model, baseUrl, or use") }
            return .updateModelProvider(provider, model: model, baseUrl: baseUrl, use: use)
        case "list_models": return .listModels(try string("provider"), baseUrl: try optionalText("baseUrl"))
        case "set_api_key":
            // The message never repeats the value: it may be a key.
            guard let key = args["key"] as? String, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw Message(text: args["key"] == nil ? "Missing argument: key" : "Invalid argument type: key")
            }
            return .setAPIKey(try string("provider"), key: key.trimmingCharacters(in: .whitespacesAndNewlines))
        case "delete_api_key": return .deleteAPIKey(try string("provider"))
        case "get_connectors": return .getConnectors
        case "set_connector":
            let connector = try required("connector", try choice("connector", AgentConnector.self))
            guard args["connected"] != nil, !(args["connected"] is NSNull) else { throw Message(text: "Missing argument: connected") }
            return .setConnector(connector, connected: try flag("connected"))
        case "set_view":
            func choice<T: RawRepresentable & CaseIterable>(_ key: String, _ type: T.Type) throws -> T? where T.RawValue == String {
                guard let name = try optionalString(key) else { return nil }
                guard let value = T(rawValue: name) else {
                    throw Message(text: "\(key) must be one of \(T.allCases.map(\.rawValue).joined(separator: ", ")); got \(name)")
                }
                return value
            }
            var change = ViewChange(tool: try choice("tool", CanvasTool.self), inspectorTab: try choice("inspectorTab", InspectorTab.self),
                                    sidebarTab: try choice("sidebarTab", SidebarTab.self))
            if args["inspector"] != nil, !(args["inspector"] is NSNull) { change.inspector = try flag("inspector") }
            for key in ["expand", "collapse"] where !(args[key] == nil || args[key] is NSNull) {
                if key == "expand" { change.expand = try strings(key) } else { change.collapse = try strings(key) }
            }
            guard change != ViewChange() else { throw Message(text: "Nothing to change: pass tool, inspector, inspectorTab, sidebarTab, expand, or collapse") }
            if let both = change.expand.first(where: change.collapse.contains) {
                throw Message(text: "A layer cannot be both expanded and collapsed: \(both)")
            }
            return .setView(change)
        case "list_annotations": return .listAnnotations(node: try optionalString("node"))
        case "add_annotation":
            let replyTo = try optionalString("replyTo")
            let node = try optionalString("node")
            let x = try optionalNumber("x"), y = try optionalNumber("y")
            if replyTo == nil, node == nil { throw Message(text: "Missing argument: node (or replyTo to reply to an annotation)") }
            if replyTo != nil, node != nil || x != nil || y != nil {
                throw Message(text: "A reply takes only replyTo and text; node, x, and y belong to a new annotation")
            }
            return .addAnnotation(node: node, x: x, y: y, text: try string("text"), replyTo: replyTo)
        case "update_annotation": return .updateAnnotation(try string("id"), text: try string("text"))
        case "delete_annotation": return .deleteAnnotation(try string("id"))
        default: throw Message(text: "Unknown command: \(name)")
        }
    }

    private static func isBool(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, !isBool(number) else { return nil }
        return Int(exactly: number.doubleValue)
    }

    private static func line(_ object: [String: Any]) -> Data {
        // JSONSerialization escapes newlines inside strings, so each response stays on one line.
        var data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(#"{"ok":false,"error":"Response could not be encoded"}"#.utf8)
        data.append(UInt8(ascii: "\n"))
        return data
    }
}
