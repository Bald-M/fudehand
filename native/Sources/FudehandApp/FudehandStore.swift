import AppKit
import FudehandCore
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// The local source location that `pnpm build:native` writes into the app bundle; the chat panel uses it to find the harness and Node.
struct WorkspaceLocation: Decodable {
    let root: String
    let node: String?
    let path: String?
}

/// App state: the sole owner of the design document and the undo history; the canvas, the panels, and the control channel all modify the document through it.
@MainActor
final class FudehandStore: ObservableObject {
    private(set) var editor = DesignEditor(measure: TextMetrics.measure)
    /// The document the panels display, published apart from the store's own state: an edit then recomputes only the views
    /// that show the document, not every view that observes the store, the window toolbar among them (#228).
    let displayed = DisplayedDocument()
    /// The document the panels display; not updated during a continuous gesture such as a drag, and updated once when it ends.
    var document: DesignDocument { displayed.document }
    /// The lookup index of `document`, which the panels read: during a continuous gesture it lags `index` like `document` does.
    /// Panels look layers up here instead of searching the whole tree on every update (#227).
    var documentIndex: DesignIndex { displayed.index }
    /// The rows of the layers panel, updated with `document`.
    let layerOutline = LayerOutline()
    /// The selected layers, kept out of the store's published state: selecting in a large document then recomputes only the views
    /// that show the selection, not every view that observes the store (#142).
    let layerSelection = LayerSelection()
    /// The find bar (⌘F).
    let find = FindModel()
    var selection: Set<String> { layerSelection.ids }
    /// The layer under the pointer, shared by the canvas and the layers panel.
    let hover = LayerHover()
    /// The chosen field row of the selected entity table.
    @Published private(set) var selectedField: (table: String, field: String)?
    @Published var tool: CanvasTool = .move
    /// The annotation expanded on the canvas; set through `expandAnnotation`.
    @Published var annotation: AnnotationTarget?
    @Published private(set) var fileURL: URL?
    @Published private(set) var savedRevision = 0
    /// The editor's document differs from the last save. Updated on every document change, so views do not compare whole
    /// documents every time they are recomputed (#228).
    @Published private(set) var isDirty = false
    /// The content at the last save (or at New/Open); returning to it by dragging back or undoing is not an edit.
    private var savedDocument = DesignDocument()
    /// The most recent viewport request; pushed directly to the canvas, bypassing SwiftUI, so the panels are not recomputed on every zoom.
    private(set) var viewportRequest = ViewportRequest(viewport: Viewport(), animated: false, token: 0)
    @Published var inspectorTab: InspectorTab = .design
    @Published var showingInspector = true
    @Published var sidebarTab: SidebarTab = .layers
    /// The layers the layers panel shows collapsed; every other layer with child layers is expanded.
    @Published private(set) var collapsedLayers: Set<String> = []
    @Published var alert: String?
    /// The SQL preview on show; nil while it is closed.
    @Published var sqlExport: SQLExport?
    /// Where Copy and Cut put layers and Paste reads them; tests use a private pasteboard.
    var pasteboard = NSPasteboard.general
    /// What has been pasted since the last Copy or Cut: the pasteboard's change count then, the next paste's step (see
    /// `LayerClipboard.paste`), and the ids of the copies pasted so far.
    var clipboardPastes = (changeCount: -1, step: 1, pasted: Set<String>())
    @Published var theme: String {
        didSet { defaults.set(theme, forKey: "native.theme") }
    }
    /// UI language. Views that observe the store re-render on change; the rest read `\.locale`, which each window sets from here.
    @Published var language: AppLanguage {
        didSet {
            L10n.language = language
            language.save(in: defaults)
            // System-provided menu items follow this at the next launch.
            defaults.set(language.preferredLanguages(system: AppLanguage.systemLanguages), forKey: "AppleLanguages")
        }
    }
    let fontLibrary: FontLibrary
    /// The font families text layers can use: installed on the system or imported into the font library.
    @Published private(set) var fontFamilies: [FontFamily]
    let zoomIndicator = ZoomIndicator()
    let chat: ChatSession
    /// The directory holding the Node tools: the chat panel starts `scripts/agent-chat.mjs` from here and the MCP connectors register its
    /// `scripts/mcp-server.mjs`. The source checkout for a source build, otherwise the installed copy of the tools bundled with the App.
    /// Set by `bootstrap()`, or by a test.
    var toolsRoot: URL?
    private(set) var runtime: WorkspaceLocation?
    /// The model of the "MCP Connectors" window; the window may open before the main window, so the source location is read on demand.
    private(set) lazy var connectors: ConnectorsModel = {
        if toolsRoot == nil { bootstrap() }
        return ConnectorsModel(root: toolsRoot, runtime: runtime)
    }()
    private(set) var canvasSize = CGSize(width: 1000, height: 700)
    /// The most recent stable or requested viewport; the canvas owns the live viewport.
    private(set) var viewport = Viewport()
    weak var canvas: FudehandCanvasView?
    private var indexed: (revision: Int, index: DesignIndex)?
    /// The lookup index of the editor's current document, built once per document change and shared with the canvas.
    var index: DesignIndex {
        if let indexed, indexed.revision == editor.revision { return indexed.index }
        let index = DesignIndex(editor.document)
        indexed = (editor.revision, index)
        return index
    }
    private var inGesture = false
    /// The connector drag in progress: the document it began with, the id of the connector being drawn, and
    /// whether another edit was made during it.
    var connectorDrag: (start: DesignIndex, id: String, rebased: Bool)?
    /// The document was replaced while the editor window was not open: once the canvas appears, fit all at its actual size. The size changes a few times while the window opens,
    /// so this ends only after the size has been stable for a short while.
    private var fitWhenCanvasSized = false
    private var endFitWhenCanvasSized: DispatchWorkItem?
    private let defaults: UserDefaults
    /// The recently opened project files, shared by the launch window and the "Open Recent" menu.
    @Published private(set) var recents: RecentDocuments
    /// Shows the editor window and closes the launch window; registered by a view in a window after it gets the actions from the environment.
    var presentEditor: () -> Void = {}
    /// What the prototype window plays; set by Play Prototype.
    @Published private(set) var prototypeRequest: PrototypeRequest?
    /// Shows the prototype window; registered the same way as `presentEditor`.
    var presentPrototype: () -> Void = {}
    /// Closes the prototype window; registered the same way.
    var dismissPrototype: () -> Void = {}
    /// The frame the prototype window has on show, as reported by its stage; it may since have been deleted.
    let prototypeShown = PrototypeShown()
    var prototypeFrame: String? { prototypeShown.frame }
    /// Whether the prototype window is open; set by the window as it appears and disappears.
    var prototypeWindowOpen = false
    /// Shows the launch window, as Window › Launch Window does; registered the same way as `presentEditor`.
    var presentLaunch: () -> Void = {}
    /// Closes the editor window; registered the same way as `presentEditor`. Used only by the Agent: a person closes it
    /// with the close button or ⌘W, which asks `closeEditor` first.
    var dismissEditor: () -> Void = {}
    /// The templates offered in the launch window.
    let templates: [Template]

    /// Where chat conversations are saved, one directory per design document; nil keeps them in memory only.
    private let chatRoot: URL?

    /// `fontDirectory` is where imported font files are kept; nil uses them in place, until the App quits.
    /// `templateDirectory` holds the templates; by default the ones bundled with the App. `chat` and `connectors`
    /// replace the real ones (the chat session with its Keychain, the Agents' configuration) in tests.
    init(defaults: UserDefaults = .standard, chatRoot: URL? = nil, fontDirectory: URL? = nil,
         templateDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("Templates"), chat: ChatSession? = nil,
         connectors: ConnectorsModel? = nil) {
        self.defaults = defaults
        templates = Self.templates(in: templateDirectory)
        SystemSymbols.install()
        fontLibrary = FontLibrary(directory: fontDirectory)
        fontFamilies = fontLibrary.families()
        self.chatRoot = chatRoot
        // The App starts on an untitled document. What an earlier one left behind was never saved with a file: drop it.
        let unsaved = chatRoot.map { ChatHistory.unsaved(root: $0) }
        unsaved?.remove()
        self.chat = chat ?? ChatSession(history: unsaved)
        let stored = defaults.string(forKey: "native.theme") ?? "system"
        theme = ["light", "dark"].contains(stored) ? stored : "system"
        language = AppLanguage.saved(in: defaults)
        recents = RecentDocuments(data: defaults.data(forKey: Self.recentsKey))
        if let connectors { self.connectors = connectors }
    }

    /// The App-wide appearance for an Appearance setting; `nil` follows the system. Set on `NSApp` so windows and
    /// AppKit-presented UI (open and save panels, alerts, menus) all follow it.
    static func appearance(for theme: String?) -> NSAppearance? {
        switch theme {
        case "dark": NSAppearance(named: .darkAqua)
        case "light": NSAppearance(named: .aqua)
        default: nil
        }
    }
    var title: String { fileURL?.deletingPathExtension().lastPathComponent ?? L("Untitled") }
    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }

    /// Reads the source location written at build time, or installs the bundled tools when there is no source checkout; starts no child process.
    func bootstrap() {
        if let url = Bundle.main.url(forResource: "workspace", withExtension: "json"),
           let data = try? Data(contentsOf: url) { runtime = try? JSONDecoder().decode(WorkspaceLocation.self, from: data) }
        let args = CommandLine.arguments
        let argumentRoot = args.firstIndex(of: "--root").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        let candidates = [argumentRoot, runtime?.root, FileManager.default.currentDirectoryPath].compactMap { $0 }
        toolsRoot = candidates.map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("scripts/agent-chat.mjs").path) }
        if toolsRoot == nil, let bundled = Bundle.main.url(forResource: "Tools", withExtension: nil) {
            // Outside the bundle, at a path that stays the same when the App is moved, updated, or run from the disk image.
            let installed = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/fudehand/tools")
            do {
                try BundledTools.install(from: bundled, to: installed)
                toolsRoot = installed
            } catch {
                NSLog("Fudehand: cannot install the bundled tools to %@: %@", installed.path, error.localizedDescription)
            }
        }
    }

    // MARK: Document changes

    /// Syncs the canvas and the panels after the document changes.
    private func changed() {
        let index = self.index
        canvas?.show(index)
        if !selection.allSatisfy(index.contains) { setSelection(selection.filter(index.contains)) }
        if !inGesture { publish(index) }
        updateDirty()
        syncAnnotation()
    }

    /// Shows the editor's document in the panels.
    private func publish(_ index: DesignIndex) {
        displayed.show(index)
        layerOutline.update(index, collapsed: collapsedLayers)
        refreshFind()
    }

    /// Edits keep the parts of the document they leave alone shared with the saved document, so comparing the two is cheap.
    private func updateDirty() {
        let dirty = editor.revision != savedRevision && editor.document != savedDocument
        if dirty != isDirty { isDirty = dirty }
    }

    /// A change within the gesture in progress.
    func applyLive(_ change: (inout DesignDocument) -> Void) {
        editor.applyLive(change)
        changed()
    }

    /// Ends the gesture in progress with the document as it was when it began.
    func cancelGesture() {
        editor.cancelGesture()
        canvasEndGesture()
    }

    /// One undoable edit.
    func perform(_ name: String, coalescing: String? = nil, _ change: (inout DesignDocument) throws -> Void) throws {
        try editor.perform(name, coalescing: coalescing, change)
        changed()
        // Edits received during a drag (such as Agent commands) are also shown in the panels immediately.
        if inGesture { publish(index) }
    }

    /// An edit from a panel: shows the error on failure.
    func edit(_ name: String, coalescing: String? = nil, _ change: (inout DesignDocument) throws -> Void) {
        do { try perform(name, coalescing: coalescing, change) } catch { alert = error.localizedDescription }
    }

    func updateNode(_ id: String, _ name: String, coalescing: String? = nil, _ change: @escaping (inout DesignNode) throws -> Void) {
        edit(name, coalescing: coalescing.map { "\(id).\($0)" }) { try $0.update(id, change) }
    }

    /// Undo and redo first end the drag in progress on the canvas, so later drags do not stop being recorded.
    func undo() { canvas?.releaseHeldInput(); if editor.undo() { changed() } }
    func redo() { canvas?.releaseHeldInput(); if editor.redo() { changed() } }

    func setSelection(_ ids: Set<String>) {
        guard ids != selection else { return }
        layerSelection.ids = ids
        dropSelectedField()
        canvas?.setSelection(ids)
    }

    /// Hovering a layer row outlines the layer on the canvas.
    func setHover(_ id: String?) {
        canvasHover(id)
        canvas?.showHover(id)
    }

    func attach(_ canvas: FudehandCanvasView) {
        self.canvas = canvas
        // A new canvas (the editor window reopened) starts with every thread collapsed.
        if annotation != nil { annotation = nil }
        canvas.show(index)
        canvas.setSelection(selection)
    }

    /// The default appearance of a new layer.
    static func newNode(_ type: NodeType, id: String, rect: Rect, clicked: Bool) -> DesignNode {
        var node = DesignNode(id: id, type: type, x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        switch type {
        case .frame: node.fill = .white
        case .rectangle, .ellipse: node.fill = try? DesignColor(hex: "#D9D9D9")
        case .text: node.text = DesignText(content: L("Text"), fontSize: 16, autoResize: clicked ? .widthAndHeight : .height)
        case .image, .icon, .entityTable, .group, .shape, .connector: break
        }
        return node
    }

    /// Creates a layer at a canvas rectangle: when the start point falls inside a container shape, it is put into the innermost
    /// one; otherwise, inside a top-level frame that takes new layers (not an instance or a component set), into the topmost such
    /// frame.
    func create(_ type: NodeType, in rect: Rect, clicked: Bool) {
        let point = Point(x: rect.x, y: rect.y)
        let container = type == .frame ? nil : insertionParent(at: point) { $0.type == .shape }
        let parent = type == .frame ? nil : container ?? editor.document.nodes.last {
            $0.type == .frame && $0.instance == nil && $0.componentSet == nil && $0.visible && !$0.locked && $0.frame.contains(point)
        }?.id
        let origin = parent.flatMap(index.worldRect).map { Point(x: $0.x, y: $0.y) } ?? Point(x: 0, y: 0)
        let id = DesignDocument.newID(existing: editor.document.allIDs())
        let node = Self.newNode(type, id: id, rect: Rect(x: rect.x - origin.x, y: rect.y - origin.y, width: rect.width, height: rect.height),
                                clicked: clicked)
        edit("Create \(type.rawValue.capitalized)") { try $0.insert(node, parent: parent, index: nil) }
        if editor.document.node(id) != nil { setSelection([id]) }
        tool = .move
    }

    /// The innermost layer at a canvas point that takes new layers (a frame or a container shape) and is `allowed`.
    private func insertionParent(at point: Point, where allowed: (DesignNode) -> Bool = { _ in true }) -> String? {
        DesignHitTest.path(at: point, in: editor.document).last { id in
            editor.document.acceptsInsertedLayers(id) && editor.document.node(id).map(allowed) == true
        }
    }

    /// Inserts a shape from the shape library, at its default size: centered on a canvas point, inside the innermost frame or
    /// container there, or placed as Insert Image places an image when no point is given. Selects it.
    func insertShape(_ kind: ShapeKind, at point: Point? = nil) {
        let size = kind.defaultSize
        let place: (parent: String?, x: Double, y: Double)
        if let point {
            let parent = insertionParent(at: point)
            let origin = parent.flatMap(index.worldRect)
            place = (parent, point.x - size.width / 2 - (origin?.x ?? 0), point.y - size.height / 2 - (origin?.y ?? 0))
        } else {
            place = insertionPlacement(width: size.width, height: size.height)
        }
        let id = DesignDocument.newID(existing: editor.document.allIDs())
        var node = DesignNode(id: id, type: .shape, name: kind.title, x: place.x, y: place.y, width: size.width, height: size.height)
        node.shape = DesignShape(kind: kind)
        node.fill = .white
        node.stroke = DesignStroke(color: .black, width: 1)
        node.text = DesignText(content: "", fontSize: 14, align: .center, autoResize: .none)
        do {
            try perform("Insert Shape") { try $0.insert(node, parent: place.parent, index: nil) }
            setSelection([id])
        } catch {
            alert = error.localizedDescription
        }
    }

    /// Inserts an image file: into the selected frame, otherwise at the center of the viewport.
    func insertImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .svg, .gif]
        panel.title = L("Insert Image")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            guard let size = DesignRenderer.imageSize(data) else { throw DesignError(L("Could not read image: %@", url.lastPathComponent)) }
            let width = Double(size.width), height = Double(size.height)
            let place = insertionPlacement(width: width, height: height)
            let id = DesignDocument.newID(existing: editor.document.allIDs())
            var node = DesignNode(id: id, type: .image, name: url.deletingPathExtension().lastPathComponent,
                                  x: place.x, y: place.y, width: width, height: height)
            node.image = try Self.image(from: data)
            try perform("Insert Image") { try $0.insert(node, parent: place.parent, index: nil) }
            setSelection([id])
        } catch {
            alert = error.localizedDescription
        }
    }

    /// The image a chosen file becomes: an animated GIF an image sequence, anything else a still image.
    static func image(from data: Data) throws -> DesignImage {
        guard ImageSequence.isAnimatedGIF(data) else { return DesignImage(data: data) }
        return try sequence(of: [data], in: DesignNode(id: "image", type: .image)).image!
    }

    /// Replaces an image layer's picture, keeping its scaling.
    func replaceImage(_ id: String, with data: Data) {
        updateNode(id, "Replace Image") { node in
            let fit = node.image?.fit ?? .fill
            node.image = try Self.image(from: data)
            node.image?.fit = fit
        }
    }

    /// Adds images to the end of an image layer's image sequence, an animated GIF as its frames. A still image becomes the first item.
    func addSequenceImages(_ id: String, _ images: [Data]) {
        updateNode(id, "Add Images") { $0 = try Self.sequence(of: images, in: $0) }
    }

    /// `node` with `images` added to its image sequence through the one validation in `DesignJSON`. The images are known to be
    /// readable, so what it refuses is their number or size.
    private static func sequence(of images: [Data], in node: DesignNode) throws -> DesignNode {
        let kept = node.image.map { $0.sequence?.items ?? [ImageSequence.Item(data: $0.data)] } ?? []
        var items: [[String: Any]] = kept.map { ["data": $0.data.base64EncodedString(), "duration": $0.duration] }
        items += images.map { ["data": $0.base64EncodedString()] }
        var sequence: [String: Any] = ["items": items]
        if let loop = node.image?.sequence?.loop { sequence["loop"] = loop }
        var result = node
        if result.image == nil { result.image = DesignImage(data: images[0]) }
        do { try DesignJSON.apply(["image": ["sequence": sequence]], to: &result) } catch is DesignError {
            throw DesignError(L("An image sequence holds up to %d images, %d MB, and %d megapixels in total.", ImageSequence.maximumItems,
                                ImageSequence.maximumBytes >> 20, ImageSequence.maximumPixels >> 20))
        }
        return result
    }

    /// Inserts a 24 × 24 icon layer named after the icon, placed as Insert Image places an image, and selects it.
    func insertIcon(_ name: String) {
        let place = insertionPlacement(width: 24, height: 24)
        let id = DesignDocument.newID(existing: editor.document.allIDs())
        var node = DesignNode(id: id, type: .icon, name: IconLibrary.parse(name)?.name ?? name, x: place.x, y: place.y, width: 24, height: 24)
        node.icon = DesignIcon(name: name)
        do {
            try perform("Insert Icon") { try $0.insert(node, parent: place.parent, index: nil) }
            setSelection([id])
        } catch {
            alert = error.localizedDescription
        }
    }

    /// Inserts an entity table, placed as Insert Image places an image, and selects it.
    func insertEntityTable(_ preset: EntityPreset) {
        var table = preset.table
        table.headerFill = EntityTable.defaultHeaderFill
        let place = insertionPlacement(width: EntityTable.defaultWidth, height: table.height)
        let id = DesignDocument.newID(existing: editor.document.allIDs())
        var node = DesignNode(id: id, type: .entityTable, x: place.x, y: place.y, width: EntityTable.defaultWidth, height: table.height)
        node.table = table
        node.fill = .white
        node.stroke = DesignStroke(color: DesignColor(r: 0.6, g: 0.64, b: 0.7), width: 1)
        do {
            try perform("Insert Entity Table") { try $0.insert(node, parent: place.parent, index: nil) }
            setSelection([id])
        } catch {
            alert = error.localizedDescription
        }
    }

    /// Chooses a field row of an entity table (nil for none); it is shown on the canvas and in the properties panel.
    func selectField(_ table: String, _ field: String?) {
        let next = field.map { (table: table, field: $0) }
        guard next?.table != selectedField?.table || next?.field != selectedField?.field else { return }
        selectedField = next
        canvas?.refreshOverlay()
    }

    /// A chosen field row stays chosen only while its table is the one selected layer.
    private func dropSelectedField() {
        if let field = selectedField, selection != [field.table] { selectField(field.table, nil) }
    }

    /// Inserts an empty field row, as one undo step, and chooses it.
    func insertField(in table: String, at row: Int) {
        var id: String?
        updateNode(table, "Insert Field") { id = $0.table?.insertField(at: row) }
        if let id { selectField(table, id) }
    }

    func deleteField(_ field: String, in table: String) {
        updateNode(table, "Delete Field") { $0.table?.fields.removeAll { $0.id == field } }
        selectField(table, nil)
    }

    func canvasSelectField(_ table: String, _ field: String?) { selectField(table, field) }

    var canvasSelectedField: (table: String, field: String)? { selectedField }

    func canvasEditCell(_ table: String, _ cell: EntityTable.Cell, _ text: String) {
        switch cell {
        case .title:
            let name = text.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { updateNode(table, "Rename Layer") { $0.name = name } }
        case .field(let id, let column):
            updateNode(table, "Edit Field") { $0.table?.setText(text, id, column) }
        }
    }

    /// Swaps an icon layer's icon, keeping its position, size, and color. A layer still named after the old icon is renamed
    /// after the new one; a name the person chose stays.
    func replaceIcon(_ id: String, with name: String) {
        updateNode(id, "Replace Icon") { node in
            let shortName = { (full: String) in IconLibrary.parse(full)?.name ?? full }
            if let old = node.icon?.name, node.name == shortName(old) { node.name = shortName(name) }
            node.icon?.name = name
        }
    }

    /// Changes a selection color: sets `color` on the given uses (the fills, strokes, text colors, and icon colors that held
    /// one color of the selection) as one undo step, and returns how many properties changed.
    @discardableResult
    func setColor(_ color: DesignColor, at uses: [ColorUse], _ name: String = "Change Selection Color", coalescing: String? = nil) throws -> Int {
        var changed = 0
        try perform(name, coalescing: coalescing) { changed = SelectionColors.set(color, at: uses, in: &$0) }
        return changed
    }

    // MARK: Version snapshots

    /// Saves a version snapshot of a frame: renders the frame as it looks now into a read-only top-level image layer placed beside
    /// it, as one undo step named `step`. The menu, the properties panel, and the Agent all save through here.
    @discardableResult
    func saveVersionSnapshot(of frameID: String, note: String = "", step: String = "Save Version Snapshot") throws -> DesignNode {
        let document = editor.document
        guard let frame = document.node(frameID) else { throw DesignError("Layer not found: \(frameID)") }
        guard frame.type == .frame else {
            throw DesignError("Layer \(frameID) is a \(frame.type.rawValue), not a frame; only frames have version snapshots")
        }
        // The longest side is capped at the canvas's bitmap limit, so a very large frame is rendered at a lower scale.
        let scale = min(VersionSnapshot.scale, VersionSnapshot.maximumPixels / max(frame.width, frame.height, 1))
        let png = try DesignRenderer.snapshotPNG(frame, scale: scale)
        let id = DesignDocument.newID(existing: document.allIDs())
        guard let node = VersionSnapshot.layer(id: id, of: frame, png: png, in: document, note: note) else {
            throw DesignError("Layer not found: \(frameID)")
        }
        try perform(step) { try $0.insert(node, parent: nil, index: nil) }
        return node
    }

    /// Saves a version snapshot of the one selected frame and selects the snapshot, so its note can be written next.
    func saveVersionSnapshotOfSelection() {
        guard selection.count == 1, let id = selection.first, editor.document.node(id)?.type == .frame else {
            alert = L("Select one frame to save a version snapshot.")
            return
        }
        do { setSelection([try saveVersionSnapshot(of: id).id]) } catch { alert = error.localizedDescription }
    }

    /// Lays a version snapshot over its frame at half opacity to compare the two, or puts it back beside the frame at full opacity.
    /// Does nothing when the snapshot's frame has been deleted.
    func compareVersionSnapshot(_ id: String, overlay: Bool) {
        let document = editor.document
        guard let frame = document.node(id)?.versionSnapshot?.frame, let rect = document.worldRect(frame),
              let target = overlay ? Point(x: rect.x, y: rect.y) : VersionSnapshot.besidePosition(of: frame, excluding: id, in: document)
        else { return }
        // A snapshot moved into another layer keeps coordinates relative to that layer.
        let origin = (document.parentID(of: id) ?? nil).flatMap { document.worldRect($0) }
        updateNode(id, overlay ? "Overlay Snapshot on Frame" : "Place Snapshot Beside Frame") { node in
            node.x = target.x - (origin?.x ?? 0)
            node.y = target.y - (origin?.y ?? 0)
            node.opacity = overlay ? 0.5 : 1
        }
    }

    /// Where an inserted layer goes: at the origin of the one selected frame or container shape, otherwise centered in the viewport at the top level.
    func insertionPlacement(width: Double, height: Double) -> (parent: String?, x: Double, y: Double) {
        if selection.count == 1, let id = selection.first, editor.document.acceptsInsertedLayers(id) { return (id, 0, 0) }
        let center = CanvasGeometry.screenToWorld(Point(x: canvasSize.width / 2, y: canvasSize.height / 2), viewport: viewport)
        return (nil, center.x - width / 2, center.y - height / 2)
    }

    // MARK: Prototype

    /// The frame Play Prototype starts from: the top-level frame holding the selection, otherwise the first top-level frame.
    var prototypeStart: String? { Prototype.startFrame(in: editor.document, selection: selection) }

    func playPrototype() {
        do { try playPrototype(from: nil) } catch { alert = L("Add a frame to play the prototype.") }
    }

    /// Opens the prototype window and plays from top-level frame `frame`, or from `prototypeStart` when nil; playing again
    /// restarts. Throws, in English, when there is no such frame to play.
    func playPrototype(from frame: String?) throws {
        guard let start = frame ?? prototypeStart else { throw ControlCommandError("The document has no top-level frame to play; add a frame first") }
        guard Prototype.frame(start, in: editor.document) != nil else {
            throw ControlCommandError(editor.document.node(start) == nil ? "Layer not found: \(start)" : "Layer \(start) is not a top-level frame")
        }
        prototypeRequest = PrototypeRequest(start: start, token: (prototypeRequest?.token ?? 0) + 1)
        prototypeShown.frame = start
        prototypeWindowOpen = true
        presentPrototype()
    }

    /// The prototype window's stage moved to frame `id`.
    func prototypeMoved(to id: String) {
        if prototypeShown.frame != id { prototypeShown.frame = id }
    }

    func closePrototype() {
        prototypeWindowOpen = false
        dismissPrototype()
    }

    // MARK: Fonts

    /// Imports font files into the font library and returns their font families. Text layers already set to one of them are measured and drawn with it at once.
    @discardableResult
    func importFonts(_ urls: [URL]) throws -> [String] {
        // Files imported before one fails stay imported.
        defer {
            fontFamilies = fontLibrary.families()
            TextMetrics.resetCache()
            canvas?.fontsChanged()
            editor.layOutAgain()
            changed()
        }
        return try urls.flatMap(fontLibrary.importFont)
    }

    func importFontFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = FontLibrary.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.title = L("Import Font")
        guard panel.runModal() == .OK else { return }
        do { try importFonts(panel.urls) } catch { alert = error.localizedDescription }
    }

    // MARK: Find

    /// The layers whose text content or name contains the query, for the find bar and the `find_nodes` command.
    func findLayers(_ query: String) -> [DesignFind.Match] { DesignFind.matches(in: editor.document, query: query) }

    // MARK: Viewport

    private func request(_ next: Viewport, animated: Bool) {
        viewport = next
        zoomIndicator.update(next)
        viewportRequest = ViewportRequest(viewport: next, animated: animated, token: viewportRequest.token + 1)
        canvas?.update(viewportRequest: viewportRequest, tool: tool)
    }

    private var canvasExtent: Size { Size(width: canvasSize.width, height: canvasSize.height) }

    func fitAll(animated: Bool = true) {
        let rects = editor.document.nodes.filter(\.visible).map(\.frame)
        request(rects.isEmpty ? Viewport() : CanvasGeometry.fitRects(rects, size: canvasExtent, padding: 64), animated: animated)
    }

    func focus(_ id: String) { focus([id]) }

    /// Moves and zooms the viewport to fit the given layers.
    func focus(_ ids: [String]) {
        let rects = ids.compactMap { editor.document.worldRect($0) }
        guard !rects.isEmpty else { return }
        request(CanvasGeometry.fitRects(rects, size: canvasExtent, padding: 40), animated: true)
    }

    func zoomToSelection() {
        guard !selection.isEmpty else { fitAll(); return }
        focus(Array(selection))
    }

    /// Collapses or expands a layer's child layers in the layers panel.
    func setCollapsed(_ id: String, _ collapsed: Bool) {
        if collapsed { collapsedLayers.insert(id) } else { collapsedLayers.remove(id) }
        layerOutline.update(documentIndex, collapsed: collapsedLayers)
    }

    func zoom(_ scale: Double) {
        request(CanvasGeometry.zoomAt(viewport, point: Point(x: canvasSize.width / 2, y: canvasSize.height / 2), scale: scale), animated: true)
    }
    func zoomIn() { zoom(viewport.scale * 1.2) }
    func zoomOut() { zoom(viewport.scale / 1.2) }

    // MARK: Files

    /// Asks when there are unsaved changes: Save, Don't Save, or Cancel. Returns whether it is OK to continue.
    func confirmDiscard() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = L("Do you want to save the changes made to “%@”?", title)
        alert.informativeText = L("Your changes will be lost if you don’t save them.")
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        alert.addButton(withTitle: L("Don’t Save"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func newDocument() {
        guard confirmDiscard() else { return }
        replace(DesignDocument(), url: nil)
    }

    func openDocument() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.contentType]
        panel.title = L("Open Project File")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Ask only after the file is chosen: the Agent may have modified the document while choosing.
        guard confirmDiscard() else { return }
        opening = Task { do { try await open(url, discarding: confirmDiscard) } catch { alert = error.localizedDescription } }
    }

    /// The open last started from the UI (the Open panel, Finder, recent files); tests wait for it.
    private(set) var opening: Task<Void, Never>?
    /// Counts opens and every other choice of what the editor shows, so an open shows its file only when nothing was chosen
    /// since; tests wait for an open to start.
    private(set) var openRequest = 0

    /// Reads and validates a project file away from the main thread, which a large file would hold for hundreds of
    /// milliseconds (#248); on failure the current document is unchanged. The caller has already decided the current
    /// document may be replaced; when it was edited while the file was read, `discarding` decides again. An open
    /// superseded while its file was read, by a later open, a new document, a template, or closing the editor window, does nothing.
    func open(_ url: URL, discarding: () throws -> Bool) async throws {
        openRequest += 1
        let request = openRequest, revision = editor.revision
        let document = try await Task.detached(priority: .userInitiated) {
            let data: Data
            do { data = try Data(contentsOf: url) } catch { throw DesignError(L("Could not read file: %@", url.lastPathComponent)) }
            return try DesignDocument.decode(data)
        }.value
        guard request == openRequest else { return }
        if editor.revision != revision { guard try discarding() else { return } }
        replace(document, url: url)
    }

    /// The conversations of the project file at `url`, or of the document without a file. The file is identified by its canonical
    /// path, so a symlink to it or another spelling of its name on a case-insensitive volume finds the same conversations.
    private func chatHistory(for url: URL?) -> ChatHistory? {
        guard let chatRoot else { return nil }
        guard let url else { return .unsaved(root: chatRoot) }
        let path = (try? url.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? url.resolvingSymlinksInPath().path
        return .document(path: path, root: chatRoot)
    }

    /// Replaces the current document and enters the editor window; New, Open, templates, and Agent commands all go through here.
    func replace(_ next: DesignDocument, url: URL?) {
        load(next, url: url)
        presentEditor()
    }

    /// The editor window is closing. `discarding` decides whether unsaved changes may be dropped (the UI asks in an alert, the
    /// Agent passes `discard`); when they may, the prototype window closes, the store holds a new empty document, and the
    /// launch window shows. Returns whether the editor window may close.
    func closeEditor(discarding: () throws -> Bool) rethrows -> Bool {
        guard try !isDirty || discarding() else { return false }
        if prototypeWindowOpen { closePrototype() }
        load(DesignDocument(), url: nil)
        presentLaunch()
        return true
    }

    private func load(_ next: DesignDocument, url: URL?) {
        openRequest += 1
        canvas?.releaseHeldInput()
        expandAnnotation(nil)
        // The previous document's SVG images and rasters are not kept for the next one.
        SVGCache.removeAll()
        TextMetrics.prewarm(next.nodes)
        editor.replace(next)
        inGesture = false
        collapsedLayers = []
        sqlExport = nil
        chat.show(chatHistory(for: url), fresh: url == nil)
        fileURL = url
        savedRevision = editor.revision
        savedDocument = editor.document
        setSelection([])
        canvas?.documentLoaded()
        changed()
        fitAll(animated: false)
        if canvas == nil { fitWhenCanvasSized = true }
        if let url { recordRecent(url) }
    }

    // MARK: Recent documents

    private static let recentsKey = "native.recentDocuments"

    private func recordRecent(_ url: URL) {
        // Resolve symlinks, matching how openFromSystem identifies "the current file", so the same file does not appear twice.
        updateRecents { $0.record(url.resolvingSymlinksInPath().path, at: Date()) }
    }

    func removeRecent(_ path: String) { updateRecents { $0.remove(path) } }
    func clearRecents() { updateRecents { $0.clear() } }

    private func updateRecents(_ change: (inout RecentDocuments) -> Void) {
        change(&recents)
        defaults.set(recents.encoded(), forKey: Self.recentsKey)
    }

    var recentEntries: [RecentDocuments.Entry] {
        recents.entries { FileManager.default.fileExists(atPath: $0) }
    }

    /// Opens a recent entry; when the file no longer exists, says so and offers to remove it from the list, leaving the current document unchanged.
    func openRecent(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else {
            let alert = NSAlert()
            alert.messageText = L("“%@” cannot be found", URL(fileURLWithPath: path).lastPathComponent)
            alert.informativeText = L("The file may have been deleted or moved.")
            alert.addButton(withTitle: L("Remove from List"))
            alert.addButton(withTitle: L("Cancel"))
            if alert.runModal() == .alertFirstButtonReturn { removeRecent(path) }
            return
        }
        openFromSystem(URL(fileURLWithPath: path))
    }

    // MARK: Templates

    struct Template: Identifiable, Equatable {
        let url: URL
        var id: URL { url }
        var name: String { url.deletingPathExtension().lastPathComponent }
        /// The file name (US English) is the string-table key, so bundled templates show in the UI language;
        /// a template without an entry shows its file name.
        var title: String { L(name) }
        var description: String? { TemplateCatalog.description(of: name) }
    }

    /// The templates the launch window's search and the Agent's `list_templates` show; a blank query shows all.
    func templates(matching query: String) -> [Template] {
        templates.filter { TemplateCatalog.matches($0.name, query: query) }
    }

    static func templates(in directory: URL?) -> [Template] {
        guard let directory,
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension.lowercased() == DesignDocument.fileExtension }
            .map(Template.init)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// New from a template: produces an untitled document not associated with the template file, asking for a location on save.
    func newDocument(fromTemplate template: Template) {
        do { try newDocument(fromTemplate: template, discarding: confirmDiscard) } catch { alert = error.localizedDescription }
    }

    /// `discarding` decides whether unsaved changes may be dropped (the UI asks in an alert, the Agent passes `discard`).
    func newDocument(fromTemplate template: Template, discarding: () throws -> Bool) throws {
        guard try discarding() else { return }
        try openTemplate(template.url)
    }

    func openTemplate(_ url: URL) throws {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw DesignError(L("Could not read template: %@", url.lastPathComponent)) }
        replace(try DesignDocument.decode(data), url: nil)
    }

    /// Saves to the current file; asks for a location when never saved. Returns whether it was saved.
    @discardableResult
    func save() -> Bool {
        guard let fileURL else { return saveAs() }
        do { try write(to: fileURL); return true } catch { alert = error.localizedDescription; return false }
    }

    @discardableResult
    func saveAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.contentType]
        panel.nameFieldStringValue = "\(title).\(DesignDocument.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do { try write(to: url); return true } catch { alert = error.localizedDescription; return false }
    }

    func write(to url: URL) throws {
        try editor.document.encoded().write(to: url, options: .atomic)
        if let history = chatHistory(for: url) { chat.rebind(to: history, moving: fileURL == nil) }
        fileURL = url
        savedRevision = editor.revision
        savedDocument = editor.document
        updateDirty()
        recordRecent(url)
    }

    /// Export as HTML for the selected layer: asks for an empty folder, then writes the page and its assets there.
    func exportHTMLWithPanel() {
        guard selection.count == 1, let id = selection.first else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.title = L("Export as HTML")
        panel.message = L("Choose an empty folder for the page and its images and icons.")
        panel.prompt = L("Export")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try exportHTML(id, to: url) } catch { alert = error.localizedDescription }
    }

    /// Writes layer `id` as `index.html` and its assets into `directory`, which is created when missing and must otherwise be
    /// empty, so an export never replaces files. The document is not changed.
    @discardableResult
    func exportHTML(_ id: String, to directory: URL) throws -> DesignHTMLExport {
        guard let node = editor.document.node(id) else { throw DesignError("Layer not found: \(id)") }
        let files = FileManager.default
        var isDirectory: ObjCBool = false
        if files.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw HTMLExportError(reason: .notADirectory, path: directory.path) }
            guard let entries = try? files.contentsOfDirectory(atPath: directory.path) else {
                throw HTMLExportError(reason: .unwritable, path: directory.path)
            }
            guard entries.allSatisfy({ $0 == ".DS_Store" }) else { throw HTMLExportError(reason: .notEmpty, path: directory.path) }
        }
        var missingIcon: String?
        let result: DesignHTMLExport
        do {
            result = try DesignHTML.export(node, iconArtwork: { name in
                let artwork = DesignHTML.bundledIcon(name) ?? MainActor.assumeIsolated { IconLayer.png(name) }.map { ($0, "png") }
                if artwork == nil { missingIcon = name }
                return artwork
            }, lineHeight: TextMetrics.naturalLineHeight)
        } catch {
            if let missingIcon { throw HTMLExportError(reason: .missingIcon, path: missingIcon) }
            throw error
        }
        do {
            for (path, data) in result.files {
                let url = directory.appendingPathComponent(path)
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .withoutOverwriting)
            }
        } catch {
            throw HTMLExportError(reason: .unwritable, path: directory.path)
        }
        return result
    }

    /// The uniform type identifier of project files, exported in Info.plist (extension .fudehand, conforming to public.data and public.content).
    /// It does not conform to public.json: Finder would then draw the file's JSON text as its thumbnail instead of the Fudehand document icon (#254).
    /// The exported type must be used: a dynamic type synthesized ad hoc from the extension differs from the type the system gives the file, and the open panel would treat the file as not selectable (#50).
    static let contentTypeIdentifier = "local.fudehand.design"

    static var contentType: UTType {
        UTType(exportedAs: contentTypeIdentifier, conformingTo: .data)
    }

    /// A project file passed by a Finder double-click or "Open With": asks first when there are unsaved changes, and shows the reason when it cannot be opened.
    func openFromSystem(_ url: URL) {
        opening = Task { do { try await openFile(url, discarding: confirmDiscard) } catch { alert = error.localizedDescription } }
    }

    /// Opens a project file from Finder or the recent files. The current file with no unsaved changes is only shown again; otherwise
    /// `discarding` decides whether unsaved changes may be dropped (the UI asks in an alert, the Agent passes `discard`).
    func openFile(_ url: URL, discarding: () throws -> Bool) async throws {
        let current = url.resolvingSymlinksInPath() == fileURL?.resolvingSymlinksInPath()
        guard !current || isDirty else { openRequest += 1; recordRecent(url); presentEditor(); return }
        guard try discarding() else { return }
        try await open(url, discarding: discarding)
    }

    func shutdown() async { await chat.shutdown() }
}

/// See `FudehandStore.displayed`.
final class DisplayedDocument: ObservableObject {
    @Published fileprivate(set) var document = DesignDocument()
    fileprivate(set) var index = DesignIndex()

    fileprivate func show(_ next: DesignIndex) {
        index = next
        document = next.document
    }
}

/// Kept out of the store's published state so pointer movement redraws only the layer rows that observe it.
final class LayerHover: ObservableObject {
    @Published var id: String?
}

/// Kept out of the store's published state so a selection change redraws only the layer rows and the inspector that observe it.
final class LayerSelection: ObservableObject {
    @Published fileprivate(set) var ids: Set<String> = []
}

/// Kept out of the store's published state so moving through the prototype redraws only the prototype window.
final class PrototypeShown: ObservableObject {
    @Published fileprivate(set) var frame: String?
}

// MARK: Canvas

extension FudehandStore: CanvasHost {
    func canvasSelect(_ ids: Set<String>) {
        guard layerSelection.ids != ids else { return }
        layerSelection.ids = ids
        dropSelectedField()
    }

    func canvasHover(_ id: String?) { if hover.id != id { hover.id = id } }

    func canvasBeginGesture(_ name: String) {
        editor.beginGesture(name)
        inGesture = true
    }

    /// When the selection contains both a parent layer and its children, only the outermost layers are moved; the children move with their parent.
    private func outermost(_ ids: Set<String>, in index: DesignIndex) -> Set<String> {
        ids.filter { id in !index.ancestry(of: id).dropLast().contains(where: ids.contains) }
    }

    func canvasMove(_ origins: [String: Point]) {
        let index = self.index
        let roots = outermost(Set(origins.keys), in: index)
        let editorStart = editor.gestureStart
        editor.applyLive { document in
            // The roots are not nested in each other, so moving one leaves the others' indexed rectangles and paths valid.
            for (id, target) in origins where roots.contains(id) {
                guard let current = index.worldRect(id), let path = index.indexPath(of: id) else { continue }
                if index.node(id)?.type == .connector, let start = editorStart, let node = start.node(id), let rect = start.worldRect(id) {
                    // Rerouting moves a connector's corner while it is dragged, so it is moved from where the drag began.
                    document.update(at: path) {
                        $0 = node
                        $0.x += target.x - rect.x
                        $0.y += target.y - rect.y
                    }
                    continue
                }
                document.update(at: path) { $0.x += target.x - current.x; $0.y += target.y - current.y }
            }
        }
        changed()
    }

    func canvasResize(_ id: String, to rect: Rect) {
        let index = self.index
        editor.applyLive { document in
            guard let current = index.worldRect(id), let path = index.indexPath(of: id) else { return }
            document.update(at: path) { node in
                let widthChanged = rect.width != current.width, heightChanged = rect.height != current.height
                node.x += rect.x - current.x
                node.y += rect.y - current.y
                node.width = rect.width
                node.setHeight(rect.height)
                // A row height at its limit stops the dragged edge, not the opposite one.
                if rect.y != current.y { node.y += rect.height - node.height }
                if widthChanged { node.sizing.horizontal = .fixed }
                if heightChanged { node.sizing.vertical = .fixed }
                if node.type == .text {
                    if heightChanged { node.text?.autoResize = .none }
                    else if widthChanged, node.text?.autoResize == .widthAndHeight { node.text?.autoResize = .height }
                }
            }
        }
        changed()
    }

    func canvasDropShape(_ kind: ShapeKind, at point: Point) { insertShape(kind, at: point) }

    func canvasEndGesture() {
        connectorDrag = nil
        editor.endGesture()
        inGesture = false
        changed()
    }

    func canvasCreate(_ type: NodeType, in rect: Rect, clicked: Bool) {
        create(type, in: rect, clicked: clicked)
    }

    func canvasNudge(_ ids: Set<String>, by delta: Point) {
        let index = self.index
        let movable = outermost(ids, in: index).filter { id in
            guard let node = index.node(id), !node.locked, let parent = index.parentID(of: id) else { return false }
            return parent.flatMap { index.node($0)?.layout } == nil
        }
        guard !movable.isEmpty else { return }
        // The index describes the document the edit starts from, and moving layers leaves every index path valid (#228).
        let paths = movable.compactMap(index.indexPath)
        edit("Move Layers") { document in
            for path in paths { document.update(at: path) { $0.x += delta.x; $0.y += delta.y } }
        }
    }

    func canvasDelete(_ ids: Set<String>) {
        guard !hasLayersInsideInstance(ids) else { return }
        edit("Delete Layers") { try $0.delete(ids) }
        setSelection([])
    }

    func canvasToolChanged(_ tool: CanvasTool) { self.tool = tool }

    func canvasCommand(_ command: CanvasCommand) {
        switch command {
        case .fitAll: fitAll()
        case .zoomToSelection: zoomToSelection()
        case .actualSize: zoom(1)
        }
    }

    func canvasFocus(_ id: String) { focus(id) }

    func canvasViewportSettled(_ settled: Viewport) {
        viewport = settled
        zoomIndicator.update(settled)
    }

    func canvasSizeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        canvasSize = size
        if fitWhenCanvasSized {
            fitAll(animated: false)
            endFitWhenCanvasSized?.cancel()
            let end = DispatchWorkItem { [weak self] in self?.fitWhenCanvasSized = false }
            endFitWhenCanvasSized = end
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: end)
        }
    }
}

/// Why Export as HTML wrote nothing; `localizedDescription` is for the UI, `english` for the control channel.
struct HTMLExportError: LocalizedError, Equatable {
    enum Reason { case notADirectory, notEmpty, unwritable, missingIcon }
    let reason: Reason
    /// The directory, or for `missingIcon` the icon name.
    let path: String

    var english: String {
        switch reason {
        case .notADirectory: return "Not a directory: \(path)"
        case .notEmpty: return "Directory is not empty: \(path)"
        case .unwritable: return "Could not write to \(path)"
        case .missingIcon: return "No artwork for icon \(path)"
        }
    }

    var errorDescription: String? {
        switch reason {
        case .notADirectory: return L("Not a folder: %@", path)
        case .notEmpty: return L("The folder is not empty: %@", path)
        case .unwritable: return L("Could not write to %@", path)
        case .missingIcon: return L("No artwork for icon %@", path)
        }
    }
}
