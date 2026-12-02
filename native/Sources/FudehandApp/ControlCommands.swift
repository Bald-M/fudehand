import FudehandCore
import Foundation

/// Control-channel commands are dispatched to the store on the main thread; the result is a dictionary that can be encoded as JSON. Agent edits share the undo history with manual edits.
extension FudehandStore {
    /// `caller` is the chat panel conversation whose Agent sent the command; nil for any other caller.
    func handleControl(_ command: ControlCommand, caller: UUID? = nil) async throws -> Any {
        switch command {
        case .getState:
            return controlState()
        case .getDocument:
            return ["format": DesignDocument.format, "version": DesignDocument.formatVersion,
                    "nodes": editor.document.nodes.map { DesignJSON.object($0, includeImageData: false) }]
                .merging(connectorDefaults()) { $1 }
        case .getNode(let id):
            return DesignJSON.object(try requireNode(id), includeImageData: false)
        case .createNode(let parent, let index, let object):
            var existing = editor.document.allIDs()
            let node = try DesignJSON.node(from: DesignDocument.assigningIDs(
                DesignJSON.fillingConnectorStyle(Self.sizeDefaults(object.value), in: editor.document), existing: &existing))
            try Self.refuseComponentFields(in: node)
            var icons: [String] = []
            DesignDocument(nodes: [node]).forEach { if let icon = $0.icon { icons.append(icon.name) } }
            try icons.forEach(requireIcon)
            try perform("Agent: Create Layers") { document in
                try document.insert(node, parent: parent, index: index)
                try Prototype.checkDestinations(of: node, in: document)
                try document.checkConnectors(Set(DesignDocument(nodes: [node]).allIDs()))
            }
            var ids: [String] = []
            DesignDocument(nodes: [node]).forEach { ids.append($0.id) }
            return ["id": node.id, "ids": ids, "node": DesignJSON.object(try requireNode(node.id), includeImageData: false)]
        case .updateNode(let id, let changes):
            // Only a name the update sets must exist: a layer opened from a file may name an icon this Mac lacks.
            if let name = (changes.value["icon"] as? [String: Any])?["name"] as? String { try requireIcon(name) }
            try perform("Agent: Update Layer") { document in
                try document.update(id) { try DesignJSON.apply(changes.value, to: &$0) }
                if changes.value["connector"] != nil { try document.checkConnectors([id]) }
                if changes.value["interaction"] != nil || changes.value["timerRotation"] != nil, let node = document.node(id) {
                    var shallow = node
                    shallow.children = []
                    if changes.value["interaction"] == nil { shallow.interactions = [] }
                    if changes.value["timerRotation"] == nil { shallow.timerRotation = nil }
                    try Prototype.checkDestinations(of: shallow, in: document)
                }
            }
            return DesignJSON.object(try requireNode(id), includeImageData: false)
        case .deleteNodes(let ids):
            try perform("Agent: Delete Layers") { try $0.delete(Set(ids)) }
            return ["deleted": ids]
        case .copyNodes(let ids, let cut):
            let copied = try copyLayers(Set(try colorLayers(ids)), cut: cut, step: "Agent: Cut Layers")
            return ["copied": copied, "cut": cut]
        case .paste:
            return try pastedResult(try pasteLayers(step: "Agent: Paste Layers"))
        case .duplicateNodes(let ids):
            return try pastedResult(try duplicateLayers(Set(try colorLayers(ids)), step: "Agent: Duplicate Layers"))
        case .createComponent(let id):
            return DesignJSON.object(try createComponent(id, step: "Agent: Create Component"), includeImageData: false)
        case .createInstance(let component, let parent, let index, let x, let y):
            let at = x == nil && y == nil ? nil : Point(x: x ?? 0, y: y ?? 0)
            let node = try createInstance(of: component, parent: parent, index: index, at: at, step: "Agent: Insert Component")
            return DesignJSON.object(node, includeImageData: false)
        case .listComponents:
            let sets = listComponentSets()
            let owner = Dictionary(sets.flatMap { set in set.variants.map { ($0.id, set.id) } }) { first, _ in first }
            return ["components": listComponents().map { entry in
                var item: [String: Any] = ["id": entry.component.id, "name": entry.component.name, "width": entry.component.width,
                                           "height": entry.component.height, "instances": entry.instances]
                if let set = owner[entry.component.id] { item["set"] = set }
                if let variant = entry.component.variant { item["variant"] = variant }
                return item
            }, "sets": sets.map { set in
                ["id": set.id, "name": set.name, "properties": set.properties, "variants": set.variants.map(\.id)] as [String: Any]
            }]
        case .combineAsVariants(let ids):
            return DesignJSON.object(try combineAsVariants(ids, step: "Agent: Combine as Variants"), includeImageData: false)
        case .setVariantProperties(let id, let properties, let rename):
            return DesignJSON.object(try setVariantProperties(id, properties, rename: rename, step: "Agent: Edit Variant Properties"),
                                     includeImageData: false)
        case .setVariant(let id, let values):
            return DesignJSON.object(try setVariant(id, values: values, step: "Agent: Edit Variant"), includeImageData: false)
        case .addVariant(let id):
            return DesignJSON.object(try addVariant(id, step: "Agent: Add Variant"), includeImageData: false)
        case .switchVariant(let ids, let values):
            return try pastedResult(try switchVariant(ids, values: values, step: "Agent: Switch Variant").map(\.id))
        case .resetOverrides(let id, let properties):
            return DesignJSON.object(try resetOverrides(id, properties: properties.map(Set.init), step: "Agent: Reset Overrides"), includeImageData: false)
        case .detachInstance(let ids):
            return try pastedResult(try detachInstances(Set(ids), step: "Agent: Detach Instance").map(\.id))
        case .splitConnector(let id, let node):
            let second = try insert(node, into: id, step: "Agent: Split Connector")
            return try pastedResult([id, second])
        case .setConnectorDefaults(let change, let jumps):
            let previous = connectorDefaults()
            let style = try change.map { try DesignJSON.connectorStyle($0.value, over: editor.document.connectorStyle) }
            try setConnectorDefaults(style: style, jumps: jumps, step: "Agent: Change Connector Defaults")
            return connectorDefaults().merging(["previous": previous]) { $1 }
        case .moveNode(let id, let parent, let index):
            try perform("Agent: Move Layer") { try $0.move(id, parent: parent, index: index) }
            return DesignJSON.object(try requireNode(id), includeImageData: false)
        case .select(let ids):
            for id in ids { _ = try requireNode(id) }
            setSelection(Set(ids))
            return controlState()
        case .undo:
            guard canUndo else { throw ControlCommandError("Nothing to undo") }
            undo()
            return controlState()
        case .redo:
            guard canRedo else { throw ControlCommandError("Nothing to redo") }
            redo()
            return controlState()
        case .newDocument(let discard):
            try requireDiscardable(discard)
            replace(DesignDocument(), url: nil)
            await editorPresented()
            return controlState()
        case .openDocument(let path, let discard):
            try requireDiscardable(discard)
            try await open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath)) { try requireDiscardable(discard); return true }
            await editorPresented()
            return controlState()
        case .saveDocument(let path):
            guard let url = path.map({ URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }) ?? fileURL else {
                throw ControlCommandError("The document has never been saved; provide path")
            }
            do { try write(to: url) } catch { throw ControlCommandError("Could not save: \(error.localizedDescription)") }
            return controlState()
        case .focusNodes(let ids):
            for id in ids { _ = try requireNode(id) }
            focus(ids)
            return controlState()
        case .setView(let change):
            for id in change.expand + change.collapse where try requireNode(id).children.isEmpty {
                throw ControlCommandError("Layer has no child layers to expand or collapse: \(id)")
            }
            let previous = viewState()
            if let tool = change.tool { self.tool = tool }
            if let inspector = change.inspector { showingInspector = inspector }
            if let tab = change.inspectorTab { inspectorTab = tab }
            if let tab = change.sidebarTab { sidebarTab = tab }
            for id in change.expand { setCollapsed(id, false) }
            for id in change.collapse { setCollapsed(id, true) }
            return ["previous": previous, "view": viewState()]
        case .fitAll:
            fitAll()
            return controlState()
        case .zoom(let scale):
            zoom(scale)
            return controlState()
        case .nodeSnapshot(let id, let scale):
            let node = try requireNode(id)
            let png = try DesignRenderer.snapshotPNG(node, scale: scale)
            return ["id": id, "mimeType": "image/png", "data": png.base64EncodedString(), "width": node.width, "height": node.height]
        case .saveVersionSnapshot(let frame, let note):
            let node = try saveVersionSnapshot(of: frame, note: note, step: "Agent: Save Version Snapshot")
            return versionSnapshotEntry(try requireNode(node.id))
        case .listVersionSnapshots(let frame):
            return ["snapshots": editor.document.versionSnapshots(of: frame).map(versionSnapshotEntry)]
        case .listShaders:
            return ShaderCatalog.object
        case .listShapes(let query):
            return ShapeKind.object(matching: query)
        case .listFonts:
            return ["fonts": fontFamilies.map { ["family": $0.name, "source": $0.imported ? "imported" : "system"] }]
        case .searchIcons(let query, let library, let limit):
            return ["icons": IconCatalog.shared.search(query, library: library, limit: limit)]
        case .findNodes(let query, let limit):
            let matches = findLayers(query)
            return ["total": matches.count, "matches": matches.prefix(limit).map {
                ["id": $0.id, "name": $0.name, "type": $0.type.rawValue, "field": $0.field.rawValue, "excerpt": $0.excerpt]
            }]
        case .listColors(let ids):
            return selectionColorsResult(try colorLayers(ids))
        case .replaceColor(let from, let to, let ids):
            let layers = try colorLayers(ids)
            let uses = SelectionColors.uses(of: from, under: Set(layers), in: editor.document)
            guard !uses.isEmpty else { throw ControlCommandError("None of these layers or their child layers uses \(from.hex)") }
            let replaced = try setColor(to, at: uses, "Agent: Replace Color")
            return selectionColorsResult(layers).merging(["replaced": replaced]) { $1 }
        case .getInterface, .updateInterface, .getModels, .updateModelProvider, .listModels, .setAPIKey, .deleteAPIKey, .getConnectors, .setConnector:
            return try await handleSettings(command)
        case .importFont(let path):
            do { return ["families": try importFonts([URL(fileURLWithPath: (path as NSString).expandingTildeInPath)])] }
            catch let error as FontImportError { throw ControlCommandError(error.english) }
        case .playPrototype(let frame):
            try playPrototype(from: frame)
            return prototypePlayback()
        case .getPrototypePlayback:
            return prototypePlayback()
        case .closePrototype:
            guard prototypeWindowOpen else { throw ControlCommandError("The prototype window is not open") }
            closePrototype()
            return prototypePlayback()
        case .showLaunchWindow:
            presentLaunch()
            return controlState()
        case .closeEditorWindow(let discard):
            _ = try closeEditor { try requireDiscardable(discard); return true }
            dismissEditor()
            return controlState()
        case .listRecents:
            return ["recents": recentsState()]
        case .openRecent(let path, let discard):
            let entry = try requireRecent(path)
            guard entry.available else {
                throw ControlCommandError("File not found: \(path) (deleted or moved); remove it from the list with app_remove_recent")
            }
            try await openFile(URL(fileURLWithPath: entry.path)) { try requireDiscardable(discard); return true }
            await editorPresented()
            return controlState()
        case .removeRecent(let path):
            let entry = try requireRecent(path)
            removeRecent(entry.path)
            return ["removed": [entry.path], "recents": recentsState()]
        case .clearRecents:
            let removed = recents.items.map(\.path)
            clearRecents()
            return ["removed": removed, "recents": recentsState()]
        case .listTemplates(let query):
            return ["templates": templates(matching: query ?? "").map {
                ["name": $0.name, "title": $0.title, "description": $0.description ?? NSNull()] as [String: Any]
            }]
        case .newDocumentFromTemplate(let name, let discard):
            guard let template = templates.first(where: { $0.name == name }) else {
                throw ControlCommandError("Template not found: \(name); available: "
                    + (templates.isEmpty ? "none" : templates.map(\.name).joined(separator: ", ")))
            }
            try newDocument(fromTemplate: template) { try requireDiscardable(discard); return true }
            await editorPresented()
            return controlState()
        case .exportHTML(let id, let directory):
            _ = try requireNode(id)
            let url = URL(fileURLWithPath: (directory as NSString).expandingTildeInPath)
            let result: DesignHTMLExport
            do { result = try exportHTML(id, to: url) } catch let error as HTMLExportError { throw ControlCommandError(error.english) }
            return ["id": id, "directory": url.path, "files": result.files.keys.sorted(), "assets": result.assets, "html": result.html]
        case .exportSQL(let dialect, let ids):
            for id in ids ?? [] { _ = try requireNode(id) }
            let schema = sqlSchema(ids.map(Set.init))
            guard !schema.tables.isEmpty else {
                throw ControlCommandError(ids == nil ? "The document has no entity tables" : "None of these layers is or contains an entity table")
            }
            let result = DesignSQL.generate(schema, dialect: dialect)
            return ["database": dialect.rawValue, "tables": schema.tables.filter { !$0.columns.isEmpty }.map(\.id), "sql": result.sql, "warnings": result.warnings.map(\.english)]
        case .listConversations, .getConversation, .openConversation, .newConversation, .closeConversation, .deleteConversation,
             .clearConversation, .sendMessage, .setMode, .runPlan, .stopReply, .regenerateReply, .editLastMessage, .answerQuestion, .compactConversation:
            return try handleChatControl(command, caller: caller)
        case .listAnnotations(let node):
            if let node { _ = try requireNode(node) }
            let annotations = node.map(editor.document.annotations(on:)) ?? editor.document.annotations
            return ["annotations": annotations.map(\.object)]
        case .addAnnotation(let node, let x, let y, let text, let replyTo):
            if let replyTo { return try replyToAnnotation(replyTo, text: text, by: .agent).object }
            return try addAnnotation(on: node!, x: x, y: y, text: text, by: .agent).object
        case .updateAnnotation(let id, let text):
            return try updateAnnotation(id, text: text, by: .agent).object
        case .deleteAnnotation(let id):
            try deleteAnnotation(id, by: .agent)
            return ["deleted": id]
        }
    }

    /// Waits until the editor window has opened, a turn after the document loads (#252), so the Agent's next command finds the
    /// window and its canvas. The run loop performs the block after the main-queue work under way, so the command resumes
    /// behind the window opening already queued and ahead of the work the new window queues.
    private func editorPresented() async {
        await withCheckedContinuation { done in RunLoop.main.perform(inModes: [.common]) { done.resume() } }
    }

    /// The entry for `path`, which may be spelled differently from the entry: entries are recorded with symlinks resolved.
    /// A file that no longer exists cannot be resolved itself, so its directory is resolved instead.
    private func requireRecent(_ path: String) throws -> RecentDocuments.Entry {
        let url = URL(fileURLWithPath: path)
        let spellings = [path, url.resolvingSymlinksInPath().path,
                         url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent).path]
        guard let entry = recentEntries.first(where: { spellings.contains($0.path) }) else {
            throw ControlCommandError("Not a recent file: \(path)")
        }
        return entry
    }

    private func recentsState() -> [[String: Any]] {
        let format = ISO8601DateFormatter()
        return recentEntries.map { entry in
            ["path": entry.path, "name": URL(fileURLWithPath: entry.path).deletingPathExtension().lastPathComponent,
             "openedAt": format.string(from: entry.openedAt), "available": entry.available]
        }
    }

    /// Whether the prototype window is open and the top-level frame it shows (null when closed, or when that frame was deleted).
    func prototypePlayback() -> [String: Any] {
        let frame = prototypeWindowOpen ? prototypeFrame.flatMap { Prototype.frame($0, in: editor.document) } : nil
        return ["open": prototypeWindowOpen, "frame": frame?.id ?? NSNull(), "name": frame?.name ?? NSNull()]
    }

    /// A version snapshot as the Agent reads it: the record, where the snapshot and its frame are on the canvas (absolute
    /// coordinates; `frameBounds` and `frameName` are null once the frame is deleted), and its opacity, for comparing the two.
    private func versionSnapshotEntry(_ node: DesignNode) -> [String: Any] {
        let document = editor.document
        func bounds(_ rect: Rect?) -> Any {
            rect.map { ["x": $0.x, "y": $0.y, "width": $0.width, "height": $0.height] as [String: Any] } ?? NSNull()
        }
        let snapshot = node.versionSnapshot!
        return ["id": node.id, "name": node.name, "frame": snapshot.frame, "frameName": document.node(snapshot.frame)?.name ?? NSNull(),
                "createdAt": snapshot.timestamp, "note": snapshot.note, "opacity": node.opacity,
                "bounds": bounds(document.worldRect(node.id)), "frameBounds": bounds(document.worldRect(snapshot.frame))]
    }

    /// What new connectors start with and how connectors cross those below them.
    private func connectorDefaults() -> [String: Any] {
        ["connectorStyle": DesignJSON.connectorStyleObject(editor.document.connectorStyle), "connectorJumps": editor.document.connectorJumps.rawValue]
    }

    private func requireNode(_ id: String) throws -> DesignNode {
        guard let node = editor.document.node(id) else { throw ControlCommandError("Layer not found: \(id)") }
        return node
    }

    /// Agent edits may only use icons that exist; the error lists similar names to try instead.
    private func requireIcon(_ name: String) throws {
        guard !IconCatalog.shared.exists(name) else { return }
        let similar = IconCatalog.shared.suggestions(for: name)
        throw ControlCommandError("Unknown icon \(name)" + (similar.isEmpty ? "" : "; similar: \(similar.joined(separator: ", "))"))
    }

    /// A new icon layer without a size is 24 × 24, the common icon size, and a new shape layer its kind's default size, rather
    /// than the 100 × 100 other layers get.
    nonisolated static func sizeDefaults(_ object: [String: Any]) -> [String: Any] {
        var object = object
        if object["type"] as? String == NodeType.icon.rawValue {
            for key in ["width", "height"] where object[key] == nil || object[key] is NSNull { object[key] = 24 }
        }
        if object["type"] as? String == NodeType.shape.rawValue,
           let kind = ((object["shape"] as? [String: Any])?["kind"] as? String).flatMap(ShapeKind.init) {
            if object["width"] == nil || object["width"] is NSNull { object["width"] = kind.defaultSize.width }
            if object["height"] == nil || object["height"] is NSNull { object["height"] = kind.defaultSize.height }
        }
        if let children = object["children"] as? [Any] { object["children"] = children.map { ($0 as? [String: Any]).map(sizeDefaults) ?? $0 } }
        return object
    }

    /// Files and the clipboard carry component fields, but a created layer may not: main components and instances are made with
    /// `design_create_component` and `design_create_instance`, which keep them consistent.
    nonisolated static func refuseComponentFields(in node: DesignNode) throws {
        var refusal: DesignError?
        DesignDocument(nodes: [node]).forEach { layer in
            guard refusal == nil else { return }
            let key = layer.component ? "component" : layer.instance != nil ? "instance" : layer.source != nil ? "source"
                : !layer.overrides.isEmpty ? "overrides" : layer.componentSet != nil ? "componentSet"
                : layer.variant != nil ? "variant" : nil
            if let key { refusal = DesignError("Layer \(layer.id): cannot set \(key)") }
        }
        if let refusal { throw refusal }
    }

    /// The new layers made by Paste or Duplicate, as `design_create_node` returns a layer.
    private func pastedResult(_ ids: [String]) throws -> [String: Any] {
        ["ids": ids, "nodes": try ids.map { DesignJSON.object(try requireNode($0), includeImageData: false) }]
    }

    /// The layers a command reads or changes (selection colors, copy, duplicate): those named, or else the selection.
    private func colorLayers(_ ids: [String]?) throws -> [String] {
        guard let ids else {
            guard !selection.isEmpty else { throw ControlCommandError("Nothing is selected; select layers or pass ids") }
            return selection.sorted()
        }
        for id in ids { _ = try requireNode(id) }
        return ids
    }

    private func selectionColorsResult(_ ids: [String]) -> [String: Any] {
        ["ids": ids, "colors": SelectionColors.collect(Set(ids), in: editor.document).map { ["color": $0.color.hex, "count": $0.count] }]
    }

    private func requireDiscardable(_ discard: Bool) throws {
        if isDirty, !discard { throw ControlCommandError("The current document has unsaved changes; save it first, or pass discard: true to discard them") }
    }

    func controlState() -> [String: Any] {
        let current = zoomIndicator.viewport
        return [
            "file": fileURL?.path ?? NSNull(),
            "name": title,
            "dirty": isDirty,
            "selection": selection.sorted(),
            "viewport": ["x": current.x, "y": current.y, "scale": current.scale],
            "view": viewState(),
            "canUndo": canUndo,
            "canRedo": canRedo,
            "nodeCount": editor.document.nodeCount,
            "nodes": editor.document.nodes.map { node -> [String: Any] in
                ["id": node.id, "type": node.type.rawValue, "name": node.name, "x": node.x, "y": node.y,
                 "width": node.width, "height": node.height, "children": node.children.count]
            },
        ]
    }

    /// The editor view outside the document: the canvas tool, the inspector, the left sidebar's tab, and the layers the layers panel collapses.
    func viewState() -> [String: Any] {
        ["tool": tool.rawValue, "inspector": showingInspector, "inspectorTab": inspectorTab.rawValue,
         "sidebarTab": sidebarTab.rawValue,
         "collapsed": collapsedLayers.filter { editor.document.node($0) != nil }.sorted()]
    }
}
