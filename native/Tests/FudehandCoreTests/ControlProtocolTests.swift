import Foundation
import Testing
import FudehandCore

private func parse(_ line: String) -> Result<ControlRequest, ControlFailure> {
    ControlProtocol.parse(Data(line.utf8))
}

private func object(_ data: Data) throws -> [String: Any] {
    #expect(data.last == UInt8(ascii: "\n"))
    #expect(!data.dropLast().contains(UInt8(ascii: "\n")))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Test func controlProtocolParsesEveryCommand() throws {
    let cases: [(String, ControlCommand)] = [
        (#"{"id":1,"command":"get_state"}"#, .getState),
        (#"{"id":2,"command":"get_document"}"#, .getDocument),
        (#"{"id":3,"command":"get_node","args":{"id":"card"}}"#, .getNode("card")),
        (#"{"id":4,"command":"create_node","args":{"node":{"type":"rectangle"}}}"#,
         .createNode(parent: nil, index: nil, node: JSONObject(["type": "rectangle"]))),
        (#"{"id":5,"command":"create_node","args":{"parent":"f","index":0,"node":{"type":"text"}}}"#,
         .createNode(parent: "f", index: 0, node: JSONObject(["type": "text"]))),
        (#"{"id":6,"command":"update_node","args":{"id":"a","changes":{"x":3}}}"#, .updateNode("a", changes: JSONObject(["x": 3]))),
        (#"{"id":7,"command":"delete_nodes","args":{"ids":["a","b"]}}"#, .deleteNodes(["a", "b"])),
        (#"{"id":1,"command":"split_connector","args":{"id":"c","node":"n"}}"#, .splitConnector("c", node: "n")),
        (#"{"id":1,"command":"set_connector_defaults","args":{"style":{"double":true},"jumps":"arc"}}"#,
         .setConnectorDefaults(style: JSONObject(["double": true]), jumps: .arc)),
        (#"{"id":1,"command":"set_connector_defaults","args":{"jumps":"none"}}"#, .setConnectorDefaults(style: nil, jumps: ConnectorJump.none)),
        (#"{"id":8,"command":"move_node","args":{"id":"a","parent":null}}"#, .moveNode("a", parent: nil, index: nil)),
        (#"{"id":9,"command":"move_node","args":{"id":"a","parent":"f","index":2}}"#, .moveNode("a", parent: "f", index: 2)),
        (#"{"id":10,"command":"select","args":{"ids":[]}}"#, .select([])),
        (#"{"id":11,"command":"undo"}"#, .undo),
        (#"{"id":12,"command":"redo"}"#, .redo),
        (#"{"id":13,"command":"new_document"}"#, .newDocument(discard: false)),
        (#"{"id":14,"command":"new_document","args":{"discard":true}}"#, .newDocument(discard: true)),
        (#"{"id":15,"command":"open_document","args":{"path":"/tmp/a.fudehand"}}"#, .openDocument("/tmp/a.fudehand", discard: false)),
        (#"{"id":16,"command":"save_document"}"#, .saveDocument(nil)),
        (#"{"id":17,"command":"save_document","args":{"path":"/tmp/b.fudehand"}}"#, .saveDocument("/tmp/b.fudehand")),
        (#"{"id":18,"command":"focus_node","args":{"id":"f"}}"#, .focusNodes(["f"])),
        (#"{"id":19,"command":"fit_all"}"#, .fitAll),
        (#"{"id":20,"command":"zoom","args":{"scale":0.5}}"#, .zoom(0.5)),
        (#"{"id":21,"command":"node_snapshot","args":{"id":"f"}}"#, .nodeSnapshot("f", scale: 2)),
        (#"{"id":22,"command":"node_snapshot","args":{"id":"f","scale":1}}"#, .nodeSnapshot("f", scale: 1)),
        (#"{"id":27,"command":"save_version_snapshot","args":{"frame":"f"}}"#, .saveVersionSnapshot(frame: "f", note: "")),
        (#"{"id":28,"command":"save_version_snapshot","args":{"frame":"f","note":"Before"}}"#, .saveVersionSnapshot(frame: "f", note: "Before")),
        (#"{"id":29,"command":"list_version_snapshots"}"#, .listVersionSnapshots(frame: nil)),
        (#"{"id":30,"command":"list_version_snapshots","args":{"frame":"f"}}"#, .listVersionSnapshots(frame: "f")),
        (#"{"id":23,"command":"list_fonts"}"#, .listFonts),
        (#"{"id":23,"command":"list_shaders"}"#, .listShaders),
        (#"{"id":24,"command":"import_font","args":{"path":"/tmp/a.ttf"}}"#, .importFont("/tmp/a.ttf")),
        (#"{"id":25,"command":"search_icons","args":{"query":"home"}}"#, .searchIcons(query: "home", library: nil, limit: 50)),
        (#"{"id":26,"command":"search_icons","args":{"query":"home","library":"material-rounded","limit":3}}"#,
         .searchIcons(query: "home", library: .materialRounded, limit: 3)),
        (#"{"id":27,"command":"find_nodes","args":{"query":"Buy"}}"#, .findNodes(query: "Buy", limit: 50)),
        (#"{"id":28,"command":"find_nodes","args":{"query":"Buy","limit":3}}"#, .findNodes(query: "Buy", limit: 3)),
        (#"{"id":27,"command":"copy_nodes"}"#, .copyNodes(ids: nil, cut: false)),
        (#"{"id":27,"command":"copy_nodes","args":{"ids":["a","b"],"cut":true}}"#, .copyNodes(ids: ["a", "b"], cut: true)),
        (#"{"id":27,"command":"paste"}"#, .paste),
        (#"{"id":27,"command":"duplicate_nodes"}"#, .duplicateNodes(ids: nil)),
        (#"{"id":27,"command":"duplicate_nodes","args":{"ids":["a"]}}"#, .duplicateNodes(ids: ["a"])),
        (#"{"id":27,"command":"create_component","args":{"id":"card"}}"#, .createComponent("card")),
        (#"{"id":27,"command":"create_instance","args":{"component":"card"}}"#,
         .createInstance(component: "card", parent: nil, index: nil, x: nil, y: nil)),
        (#"{"id":27,"command":"create_instance","args":{"component":"card","parent":"f","index":1,"x":4,"y":-2.5}}"#,
         .createInstance(component: "card", parent: "f", index: 1, x: 4, y: -2.5)),
        (#"{"id":27,"command":"list_components"}"#, .listComponents),
        (#"{"id":27,"command":"reset_overrides","args":{"id":"i"}}"#, .resetOverrides("i", properties: nil)),
        (#"{"id":27,"command":"reset_overrides","args":{"id":"i","properties":["fill","text.content"]}}"#,
         .resetOverrides("i", properties: ["fill", "text.content"])),
        (#"{"id":27,"command":"detach_instance","args":{"ids":["a","b"]}}"#, .detachInstance(["a", "b"])),
        (#"{"id":27,"command":"combine_as_variants","args":{"ids":["a","b"]}}"#, .combineAsVariants(["a", "b"])),
        (#"{"id":27,"command":"set_variant_properties","args":{"id":"s","properties":["State","Size"]}}"#,
         .setVariantProperties("s", properties: ["State", "Size"], rename: [:])),
        (#"{"id":27,"command":"set_variant_properties","args":{"id":"s","properties":["Mode"],"rename":{"State":"Mode"}}}"#,
         .setVariantProperties("s", properties: ["Mode"], rename: ["State": "Mode"])),
        (#"{"id":27,"command":"set_variant","args":{"id":"v","values":{"State":"Hover"}}}"#, .setVariant("v", values: ["State": "Hover"])),
        (#"{"id":27,"command":"add_variant","args":{"id":"v"}}"#, .addVariant("v")),
        (#"{"id":27,"command":"switch_variant","args":{"ids":["i"],"values":{"State":"Hover"}}}"#,
         .switchVariant(["i"], values: ["State": "Hover"])),
        (#"{"id":27,"command":"list_colors"}"#, .listColors(ids: nil)),
        (#"{"id":28,"command":"list_colors","args":{"ids":["f"]}}"#, .listColors(ids: ["f"])),
        (##"{"id":29,"command":"replace_color","args":{"from":"#FF0000","to":"#0000ff80"}}"##,
         .replaceColor(from: DesignColor(r: 1, g: 0, b: 0), to: try DesignColor(hex: "#0000FF80"), ids: nil)),
        (##"{"id":30,"command":"replace_color","args":{"from":"#FF0000","to":"#000000","ids":["a","b"]}}"##,
         .replaceColor(from: DesignColor(r: 1, g: 0, b: 0), to: .black, ids: ["a", "b"])),
        (#"{"id":27,"command":"show_launch_window"}"#, .showLaunchWindow),
        (#"{"id":27,"command":"close_editor_window"}"#, .closeEditorWindow(discard: false)),
        (#"{"id":27,"command":"close_editor_window","args":{"discard":true}}"#, .closeEditorWindow(discard: true)),
        (#"{"id":28,"command":"list_recents"}"#, .listRecents),
        (#"{"id":29,"command":"open_recent","args":{"path":"/tmp/a.fudehand"}}"#, .openRecent("/tmp/a.fudehand", discard: false)),
        (#"{"id":30,"command":"open_recent","args":{"path":"/tmp/a.fudehand","discard":true}}"#, .openRecent("/tmp/a.fudehand", discard: true)),
        (#"{"id":31,"command":"remove_recent","args":{"path":"/tmp/a.fudehand"}}"#, .removeRecent("/tmp/a.fudehand")),
        (#"{"id":32,"command":"clear_recents"}"#, .clearRecents),
        (#"{"id":33,"command":"list_templates"}"#, .listTemplates(query: nil)),
        (#"{"id":33,"command":"list_templates","args":{"query":"mind map"}}"#, .listTemplates(query: "mind map")),
        (#"{"id":33,"command":"list_templates","args":{"query":""}}"#, .listTemplates(query: "")),
        (#"{"id":34,"command":"new_document_from_template","args":{"name":"Mobile"}}"#, .newDocumentFromTemplate("Mobile", discard: false)),
        (#"{"id":35,"command":"new_document_from_template","args":{"name":"Mobile","discard":true}}"#, .newDocumentFromTemplate("Mobile", discard: true)),
        (#"{"id":36,"command":"export_html","args":{"id":"f","directory":"/tmp/out"}}"#, .exportHTML("f", directory: "/tmp/out")),
        (#"{"id":36,"command":"export_sql","args":{"database":"mysql"}}"#, .exportSQL(.mysql, ids: nil)),
        (#"{"id":36,"command":"export_sql","args":{"database":"oracle","ids":["t"]}}"#, .exportSQL(.oracle, ids: ["t"])),
        (#"{"id":36,"command":"play"}"#, .playPrototype(frame: nil)),
        (#"{"id":37,"command":"play","args":{"frame":"home"}}"#, .playPrototype(frame: "home")),
        (#"{"id":38,"command":"get_playback"}"#, .getPrototypePlayback),
        (#"{"id":39,"command":"close"}"#, .closePrototype),
        (#"{"id":27,"command":"get_interface"}"#, .getInterface),
        (#"{"id":28,"command":"update_interface","args":{"language":"zh-Hant"}}"#, .updateInterface(language: .zhHant, appearance: nil)),
        (#"{"id":29,"command":"update_interface","args":{"language":"en-GB","appearance":"dark"}}"#, .updateInterface(language: .enGB, appearance: .dark)),
        (#"{"id":30,"command":"get_models"}"#, .getModels),
        (#"{"id":31,"command":"update_model_provider","args":{"provider":"openai","model":""}}"#,
         .updateModelProvider("openai", model: "", baseUrl: nil, use: false)),
        (#"{"id":32,"command":"update_model_provider","args":{"provider":"openai","baseUrl":"https://x.test","use":true}}"#,
         .updateModelProvider("openai", model: nil, baseUrl: "https://x.test", use: true)),
        (#"{"id":33,"command":"list_models","args":{"provider":"deepseek"}}"#, .listModels("deepseek", baseUrl: nil)),
        (#"{"id":34,"command":"list_models","args":{"provider":"deepseek","baseUrl":""}}"#, .listModels("deepseek", baseUrl: "")),
        (#"{"id":35,"command":"set_api_key","args":{"provider":"anthropic","key":" sk-ant-1 "}}"#, .setAPIKey("anthropic", key: "sk-ant-1")),
        (#"{"id":36,"command":"delete_api_key","args":{"provider":"anthropic"}}"#, .deleteAPIKey("anthropic")),
        (#"{"id":37,"command":"get_connectors"}"#, .getConnectors),
        (#"{"id":38,"command":"set_connector","args":{"connector":"codex","connected":false}}"#, .setConnector(.codex, connected: false)),
        (#"{"id":39,"command":"set_connector","args":{"connector":"deepseek","connected":true}}"#, .setConnector(.deepseek, connected: true)),
        (#"{"id":40,"command":"focus_node","args":{"ids":["a","b"]}}"#, .focusNodes(["a", "b"])),
        (#"{"id":41,"command":"set_view","args":{"tool":"hand"}}"#, .setView(ViewChange(tool: .hand))),
        (#"{"id":42,"command":"set_view","args":{"inspector":false,"inspectorTab":"chat","sidebarTab":"shapes","expand":["a"],"collapse":["b"]}}"#,
         .setView(ViewChange(inspector: false, inspectorTab: .chat, sidebarTab: .shapes, expand: ["a"], collapse: ["b"]))),
        (#"{"id":42,"command":"list_shapes","args":{"query":"arrow"}}"#, .listShapes(query: "arrow")),
        (#"{"id":42,"command":"list_shapes"}"#, .listShapes(query: "")),
        (#"{"id":43,"command":"focus_node","args":{"id":null,"ids":["a"]}}"#, .focusNodes(["a"])),
        (#"{"id":44,"command":"set_view","args":{"tool":"text","expand":null,"collapse":null}}"#, .setView(ViewChange(tool: .text))),
        (#"{"id":27,"command":"list_annotations"}"#, .listAnnotations(node: nil)),
        (#"{"id":28,"command":"list_annotations","args":{"node":"f"}}"#, .listAnnotations(node: "f")),
        (#"{"id":29,"command":"add_annotation","args":{"node":"f","text":"Why?"}}"#,
         .addAnnotation(node: "f", x: nil, y: nil, text: "Why?", replyTo: nil)),
        (#"{"id":30,"command":"add_annotation","args":{"node":"f","x":12.5,"y":0,"text":"Why?"}}"#,
         .addAnnotation(node: "f", x: 12.5, y: 0, text: "Why?", replyTo: nil)),
        (#"{"id":31,"command":"add_annotation","args":{"replyTo":"n","text":"Because"}}"#,
         .addAnnotation(node: nil, x: nil, y: nil, text: "Because", replyTo: "n")),
        (#"{"id":34,"command":"add_annotation","args":{"replyTo":"n","x":null,"y":null,"text":"Because"}}"#,
         .addAnnotation(node: nil, x: nil, y: nil, text: "Because", replyTo: "n")),
        (#"{"id":32,"command":"update_annotation","args":{"id":"n","text":"Edited"}}"#, .updateAnnotation("n", text: "Edited")),
        (#"{"id":33,"command":"delete_annotation","args":{"id":"n"}}"#, .deleteAnnotation("n")),
    ]
    for (line, command) in cases {
        #expect(try parse(line).get().command == command)
    }
    #expect(try parse(#"{"id":"s","command":"fit_all"}"#).get().id == .string("s"))
    #expect(try parse(#"{"id":9,"command":"fit_all"}"#).get().id == .int(9))
    #expect(try parse(#"{"command":"fit_all"}"#).get().id == nil)
    #expect(try parse(#"{"id":1e300,"command":"fit_all"}"#).get().id == nil)
}

@Test func controlProtocolRejectsInvalidRequestsWithEnglishMessages() {
    let cases: [(String, String)] = [
        ("not json", "Request is not valid JSON"),
        ("[1,2]", "Request is not valid JSON"),
        (#"{"id":1}"#, "Missing argument: command"),
        (#"{"id":1,"command":3}"#, "Invalid argument type: command"),
        (#"{"id":1,"command":"select_project"}"#, "Unknown command: select_project"),
        (#"{"id":1,"command":"get_node"}"#, "Missing argument: id"),
        (#"{"id":1,"command":"get_node","args":{"id":7}}"#, "Invalid argument type: id"),
        (#"{"id":1,"command":"create_node","args":{}}"#, "Missing argument: node"),
        (#"{"id":1,"command":"create_node","args":{"node":[]}}"#, "Invalid argument type: node"),
        (#"{"id":1,"command":"create_node","args":{"node":{},"index":-1}}"#, "Invalid argument type: index"),
        (#"{"id":1,"command":"update_node","args":{"id":"a"}}"#, "Missing argument: changes"),
        (#"{"id":1,"command":"delete_nodes","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"delete_nodes","args":{"ids":[1]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"new_document","args":{"discard":"yes"}}"#, "Invalid argument type: discard"),
        (#"{"id":1,"command":"open_document","args":{}}"#, "Missing argument: path"),
        (#"{"id":1,"command":"open_recent","args":{}}"#, "Missing argument: path"),
        (#"{"id":1,"command":"open_recent","args":{"path":"/tmp/a.fudehand","discard":1}}"#, "Invalid argument type: discard"),
        (#"{"id":1,"command":"remove_recent","args":{"path":""}}"#, "Invalid argument type: path"),
        (#"{"id":1,"command":"list_templates","args":{"query":3}}"#, "Invalid argument type: query"),
        (#"{"id":1,"command":"new_document_from_template","args":{}}"#, "Missing argument: name"),
        (#"{"id":1,"command":"new_document_from_template","args":{"name":3}}"#, "Invalid argument type: name"),
        (#"{"id":1,"command":"import_font","args":{}}"#, "Missing argument: path"),
        (#"{"id":1,"command":"export_html","args":{"id":"f"}}"#, "Missing argument: directory"),
        (#"{"id":1,"command":"export_html","args":{"directory":"/tmp/out"}}"#, "Missing argument: id"),
        (#"{"id":1,"command":"export_sql"}"#, "Missing argument: database"),
        (#"{"id":1,"command":"export_sql","args":{"database":"sqlite"}}"#, "database must be one of mysql, postgresql, sqlserver, oracle; got sqlite"),
        (#"{"id":1,"command":"export_sql","args":{"database":"mysql","ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"play","args":{"frame":3}}"#, "Invalid argument type: frame"),
        (#"{"id":1,"command":"play","args":{"frame":""}}"#, "Invalid argument type: frame"),
        (#"{"id":1,"command":"zoom","args":{"scale":"big"}}"#, "Invalid argument type: scale"),
        (#"{"id":1,"command":"zoom","args":{"scale":0}}"#, "Invalid argument type: scale"),
        (#"{"id":1,"command":"zoom","args":{"scale":true}}"#, "Invalid argument type: scale"),
        (#"{"id":1,"command":"node_snapshot","args":{"id":"f","scale":5}}"#, "Invalid argument type: scale"),
        (#"{"id":1,"command":"fit_all","args":[]}"#, "Invalid argument type: args"),
        (#"{"id":1,"command":"save_version_snapshot","args":{}}"#, "Missing argument: frame"),
        (#"{"id":1,"command":"save_version_snapshot","args":{"frame":"f","note":3}}"#, "Invalid argument type: note"),
        (#"{"id":1,"command":"list_version_snapshots","args":{"frame":7}}"#, "Invalid argument type: frame"),
        (#"{"id":1,"command":"search_icons","args":{}}"#, "Missing argument: query"),
        (#"{"id":1,"command":"search_icons","args":{"query":"x","library":"fontawesome"}}"#,
         "library must be one of sf, material-outlined, material-rounded, material-sharp, weui, lucide; got fontawesome"),
        (#"{"id":1,"command":"search_icons","args":{"query":"x","limit":0}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"search_icons","args":{"query":"x","limit":201}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"search_icons","args":{"query":"x","limit":2.5}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"find_nodes","args":{}}"#, "Missing argument: query"),
        (#"{"id":1,"command":"find_nodes","args":{"query":"x","limit":0}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"find_nodes","args":{"query":"x","limit":501}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"find_nodes","args":{"query":"x","limit":2.5}}"#, "Invalid argument type: limit"),
        (#"{"id":1,"command":"copy_nodes","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"copy_nodes","args":{"cut":"yes"}}"#, "Invalid argument type: cut"),
        (#"{"id":1,"command":"duplicate_nodes","args":{"ids":"a"}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"create_component","args":{}}"#, "Missing argument: id"),
        (#"{"id":1,"command":"create_component","args":{"id":3}}"#, "Invalid argument type: id"),
        (#"{"id":1,"command":"create_instance","args":{}}"#, "Missing argument: component"),
        (#"{"id":1,"command":"create_instance","args":{"component":"c","index":-1}}"#, "Invalid argument type: index"),
        (#"{"id":1,"command":"create_instance","args":{"component":"c","x":"1"}}"#, "Invalid argument type: x"),
        (#"{"id":1,"command":"create_instance","args":{"component":"c","y":true}}"#, "Invalid argument type: y"),
        (#"{"id":1,"command":"reset_overrides","args":{}}"#, "Missing argument: id"),
        (#"{"id":1,"command":"reset_overrides","args":{"id":"i","properties":[]}}"#, "Invalid argument type: properties"),
        (#"{"id":1,"command":"reset_overrides","args":{"id":"i","properties":"fill"}}"#, "Invalid argument type: properties"),
        (#"{"id":1,"command":"detach_instance","args":{}}"#, "Missing argument: ids"),
        (#"{"id":1,"command":"detach_instance","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"combine_as_variants","args":{}}"#, "Missing argument: ids"),
        (#"{"id":1,"command":"combine_as_variants","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"set_variant_properties","args":{"id":"s"}}"#, "Missing argument: properties"),
        (#"{"id":1,"command":"set_variant_properties","args":{"id":"s","properties":"State"}}"#, "Invalid argument type: properties"),
        (#"{"id":1,"command":"set_variant_properties","args":{"id":"s","properties":[],"rename":["State"]}}"#, "Invalid argument type: rename"),
        (#"{"id":1,"command":"set_variant_properties","args":{"id":"s","properties":[],"rename":{"State":1}}}"#, "Invalid argument type: rename"),
        (#"{"id":1,"command":"set_variant","args":{"id":"v"}}"#, "Missing argument: values"),
        (#"{"id":1,"command":"set_variant","args":{"id":"v","values":{}}}"#, "Invalid argument type: values"),
        (#"{"id":1,"command":"set_variant","args":{"id":"v","values":{"State":3}}}"#, "Invalid argument type: values"),
        (#"{"id":1,"command":"add_variant","args":{}}"#, "Missing argument: id"),
        (#"{"id":1,"command":"switch_variant","args":{"values":{"A":"b"}}}"#, "Missing argument: ids"),
        (#"{"id":1,"command":"switch_variant","args":{"ids":["i"]}}"#, "Missing argument: values"),
        (#"{"id":1,"command":"switch_variant","args":{"ids":[],"values":{"A":"b"}}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"list_colors","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"list_colors","args":{"ids":"f"}}"#, "Invalid argument type: ids"),
        (##"{"id":1,"command":"replace_color","args":{"to":"#000000"}}"##, "Missing argument: from"),
        (##"{"id":1,"command":"replace_color","args":{"from":"#000000"}}"##, "Missing argument: to"),
        (##"{"id":1,"command":"replace_color","args":{"from":"red","to":"#000000"}}"##, "from: Color must be #RRGGBB or #RRGGBBAA: red"),
        (##"{"id":1,"command":"replace_color","args":{"from":"#000000","to":"#12345"}}"##, "to: Color must be #RRGGBB or #RRGGBBAA: #12345"),
        (#"{"id":1,"command":"update_interface","args":{}}"#, "Provide language, appearance, or both"),
        (#"{"id":1,"command":"update_interface","args":{"language":"fr"}}"#, "language must be one of en-US, en-GB, zh-Hans, zh-Hant; got fr"),
        (#"{"id":1,"command":"update_interface","args":{"appearance":"sepia"}}"#, "appearance must be one of system, light, dark; got sepia"),
        (#"{"id":1,"command":"update_model_provider","args":{"provider":"openai"}}"#, "Provide model, baseUrl, or use"),
        (#"{"id":1,"command":"update_model_provider","args":{"model":"x"}}"#, "Missing argument: provider"),
        (#"{"id":1,"command":"update_model_provider","args":{"provider":"openai","model":3}}"#, "Invalid argument type: model"),
        (#"{"id":1,"command":"update_model_provider","args":{"provider":"openai","use":"yes"}}"#, "Invalid argument type: use"),
        (#"{"id":1,"command":"list_models","args":{}}"#, "Missing argument: provider"),
        (#"{"id":1,"command":"set_api_key","args":{"provider":"openai"}}"#, "Missing argument: key"),
        (#"{"id":1,"command":"set_api_key","args":{"provider":"openai","key":"   "}}"#, "Invalid argument type: key"),
        (#"{"id":1,"command":"set_api_key","args":{"provider":"openai","key":12345}}"#, "Invalid argument type: key"),
        (#"{"id":1,"command":"delete_api_key","args":{}}"#, "Missing argument: provider"),
        (#"{"id":1,"command":"set_connector","args":{"connected":true}}"#, "Missing argument: connector"),
        (#"{"id":1,"command":"set_connector","args":{"connector":"cursor","connected":true}}"#, "connector must be one of claude, codex, deepseek; got cursor"),
        (#"{"id":1,"command":"set_connector","args":{"connector":"codex"}}"#, "Missing argument: connected"),
        (#"{"id":1,"command":"set_connector","args":{"connector":"codex","connected":1}}"#, "Invalid argument type: connected"),
        (#"{"id":1,"command":"focus_node","args":{}}"#, "Missing argument: id or ids"),
        (#"{"id":1,"command":"focus_node","args":{"ids":[]}}"#, "Invalid argument type: ids"),
        (#"{"id":1,"command":"focus_node","args":{"id":"a","ids":["b"]}}"#, "Pass either id or ids, not both"),
        (#"{"id":1,"command":"set_view","args":{}}"#, "Nothing to change: pass tool, inspector, inspectorTab, sidebarTab, expand, or collapse"),
        (#"{"id":1,"command":"split_connector","args":{"id":"c"}}"#, "Missing argument: node"),
        (#"{"id":1,"command":"set_connector_defaults","args":{}}"#, "Provide style, jumps, or both"),
        (#"{"id":1,"command":"set_connector_defaults","args":{"jumps":"hop"}}"#, "jumps must be one of none, arc, gap; got hop"),
        (#"{"id":1,"command":"set_view","args":{"tool":"pen"}}"#, "tool must be one of move, hand, frame, rectangle, ellipse, text, connector, annotate; got pen"),
        (#"{"id":1,"command":"set_view","args":{"inspector":"yes"}}"#, "Invalid argument type: inspector"),
        (#"{"id":1,"command":"set_view","args":{"inspectorTab":"layers"}}"#, "inspectorTab must be one of design, prototype, chat; got layers"),
        (#"{"id":1,"command":"set_view","args":{"expand":"a"}}"#, "Invalid argument type: expand"),
        (#"{"id":1,"command":"set_view","args":{"expand":["a"],"collapse":["a"]}}"#, "A layer cannot be both expanded and collapsed: a"),
        (#"{"id":1,"command":"add_annotation","args":{"text":"x"}}"#, "Missing argument: node (or replyTo to reply to an annotation)"),
        (#"{"id":1,"command":"add_annotation","args":{"node":"f"}}"#, "Missing argument: text"),
        (#"{"id":1,"command":"add_annotation","args":{"node":"f","x":"1","text":"x"}}"#, "Invalid argument type: x"),
        (#"{"id":1,"command":"add_annotation","args":{"replyTo":"n","node":"f","text":"x"}}"#,
         "A reply takes only replyTo and text; node, x, and y belong to a new annotation"),
        (#"{"id":1,"command":"update_annotation","args":{"id":"n"}}"#, "Missing argument: text"),
        (#"{"id":1,"command":"add_annotation","args":{"replyTo":"n","x":1,"text":"x"}}"#,
         "A reply takes only replyTo and text; node, x, and y belong to a new annotation"),
        (#"{"id":1,"command":"delete_annotation","args":{}}"#, "Missing argument: id"),
    ]
    for (line, message) in cases {
        guard case .failure(let failure) = parse(line) else { Issue.record("Should be rejected: \(line)"); continue }
        #expect(failure.message == message, "\(line)")
    }
    guard case .failure(let failure) = parse(#"{"id":4,"command":"nope"}"#) else { Issue.record("Should be rejected"); return }
    #expect(failure.id == .int(4))
}

@Test func controlProtocolEncodesSingleLineResponses() throws {
    let success = try object(ControlProtocol.success(id: .int(3), result: ["file": "a", "text": "a\nb"]))
    #expect(success["id"] as? Int == 3)
    #expect(success["ok"] as? Bool == true)
    #expect((success["result"] as? [String: Any])?["text"] as? String == "a\nb")
    let failure = try object(ControlProtocol.failure(id: .string("x"), message: "Unknown command: nope"))
    #expect(failure["id"] as? String == "x")
    #expect(failure["ok"] as? Bool == false)
    #expect(failure["error"] as? String == "Unknown command: nope")
    let anonymous = try object(ControlProtocol.failure(id: nil, message: "Request is not valid JSON"))
    #expect(anonymous["id"] is NSNull)
}

@Test func controlProtocolReadsTheLeadingIDOfATruncatedRequest() {
    func leadingID(_ text: String) -> ControlID? { ControlProtocol.leadingID(Data(text.utf8)) }
    #expect(leadingID(#"{"id":12,"command":"create_node","args":{"node":{"image":{"data":"AAAA"#) == .int(12))
    #expect(leadingID(#" { "id" : "a\"b" , "command":"create_"#) == .string("a\"b"))
    #expect(leadingID(#"{"command":"create_node","id":3,"args":{"#) == nil)
    #expect(leadingID(#"{"id":1"#) == nil)
    #expect(leadingID("oops") == nil)
}

@Test func controlProtocolParsesChatCommands() throws {
    let a = "8E0A1C2B-3D4E-4F50-8172-93A4B5C6D7E8"
    let id = UUID(uuidString: a)!
    let cases: [(String, ControlCommand)] = [
        (#"{"command":"list_conversations"}"#, .listConversations),
        (#"{"command":"get_conversation"}"#, .getConversation(nil)),
        (#"{"command":"get_conversation","args":{"id":"\#(a)"}}"#, .getConversation(id)),
        (#"{"command":"open_conversation","args":{"id":"\#(a)"}}"#, .openConversation(id)),
        (#"{"command":"new_conversation"}"#, .newConversation),
        (#"{"command":"close_conversation","args":{"id":"\#(a)"}}"#, .closeConversation(id)),
        (#"{"command":"delete_conversation","args":{"id":"\#(a)"}}"#, .deleteConversation(id)),
        (#"{"command":"clear_conversation"}"#, .clearConversation(nil)),
        (#"{"command":"send_message","args":{"text":"Make it blue"}}"#, .sendMessage(nil, text: "Make it blue", context: [], mode: nil)),
        (#"{"command":"send_message","args":{"id":"\#(a)","text":"Hi","context":["n1","n2"],"mode":"goal"}}"#,
         .sendMessage(id, text: "Hi", context: ["n1", "n2"], mode: .goal)),
        (#"{"command":"set_mode","args":{"mode":"plan"}}"#, .setMode(nil, mode: .plan)),
        (#"{"command":"set_mode","args":{"id":"\#(a)","mode":"none"}}"#, .setMode(id, mode: nil)),
        (#"{"command":"run_plan"}"#, .runPlan(nil, context: [])),
        (#"{"command":"run_plan","args":{"id":"\#(a)","context":["n1"]}}"#, .runPlan(id, context: ["n1"])),
        (#"{"command":"stop_reply"}"#, .stopReply(nil)),
        (#"{"command":"regenerate_reply","args":{"id":"\#(a)"}}"#, .regenerateReply(id)),
        (#"{"command":"edit_last_message","args":{"text":"Now red","context":["n1"]}}"#, .editLastMessage(nil, text: "Now red", context: ["n1"])),
        (#"{"command":"answer_question","args":{"text":"Dark"}}"#, .answerQuestion(nil, answer: "Dark")),
        (#"{"command":"answer_question","args":{"skip":true}}"#, .answerQuestion(nil, answer: nil)),
        (#"{"command":"compact_conversation"}"#, .compactConversation(nil)),
    ]
    for (line, command) in cases {
        #expect(try parse(line).get().command == command, "\(line)")
    }
    #expect(try parse(#"{"command":"stop_reply"}"#).get().caller == nil)
    #expect(try parse(#"{"command":"stop_reply","caller":"\#(a)"}"#).get().caller == id)
}

@Test func controlProtocolRejectsBadChatArguments() {
    let cases: [(String, String)] = [
        (#"{"command":"open_conversation"}"#, "Missing argument: id"),
        (#"{"command":"open_conversation","args":{"id":"tab-1"}}"#, "Invalid argument type: id"),
        (#"{"command":"get_conversation","args":{"id":3}}"#, "Invalid argument type: id"),
        (#"{"command":"send_message","args":{}}"#, "Missing argument: text"),
        (#"{"command":"send_message","args":{"text":"  "}}"#, "Invalid argument type: text"),
        (#"{"command":"send_message","args":{"text":"Hi","context":"n1"}}"#, "Invalid argument type: context"),
        (#"{"command":"send_message","args":{"text":"Hi","mode":"none"}}"#, "mode must be one of plan, goal; got none"),
        (#"{"command":"set_mode","args":{}}"#, "Missing argument: mode"),
        (#"{"command":"set_mode","args":{"mode":"build"}}"#, "mode must be one of plan, goal, none; got build"),
        (#"{"command":"edit_last_message","args":{}}"#, "Missing argument: text"),
        (#"{"command":"answer_question","args":{}}"#, "Provide either text or skip: true"),
        (#"{"command":"answer_question","args":{"text":"Dark","skip":true}}"#, "Provide either text or skip: true"),
        (#"{"command":"answer_question","args":{"skip":"yes"}}"#, "Invalid argument type: skip"),
        (#"{"command":"stop_reply","caller":"me"}"#, "Invalid argument type: caller"),
    ]
    for (line, message) in cases {
        guard case .failure(let failure) = parse(line) else { Issue.record("Should be rejected: \(line)"); continue }
        #expect(failure.message == message, "\(line)")
    }
}
