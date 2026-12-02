import AppKit
import Testing
@testable import FudehandApp
@testable import FudehandCore

@MainActor private func makeStore() -> FudehandStore {
    FudehandStore(defaults: UserDefaults(suiteName: "fudehand-tests-\(UUID().uuidString)")!)
}

private func document() -> DesignDocument {
    var node = DesignNode(id: "t", type: .entityTable, name: "User", x: 100, y: 100, width: 240, height: 112)
    node.table = EntityPreset.columns.table
    node.fill = .white
    return DesignDocument(nodes: [node])
}

@MainActor @Suite struct EntityTableAppTests {
    @Test func insertsPresetSelected() {
        let store = makeStore()
        store.insertEntityTable(.keys)
        let node = store.editor.document.nodes[0]
        #expect(node.type == .entityTable && store.selection == [node.id] && node.height == 112)
        #expect(node.table?.showKeys == true && node.table?.showTypes == false)
        store.undo()
        #expect(store.editor.document.nodes.isEmpty && !store.canUndo)
    }

    @Test func fieldEditsAreOneStepEach() throws {
        let store = makeStore()
        store.replace(document(), url: nil)
        store.setSelection(["t"])
        store.insertField(in: "t", at: 1)
        let added = try #require(store.selectedField?.field)
        #expect(store.editor.document.nodes[0].table?.fields[1].id == added)
        store.canvasEditCell("t", .field(added, .name), "email")
        #expect(store.editor.undoName == "Edit Field")
        store.deleteField(added, in: "t")
        #expect(store.selectedField == nil && store.editor.document.nodes[0].table?.fields.count == 3)
        store.undo(); store.undo(); store.undo()
        #expect(store.editor.document == document() && !store.canUndo)
        store.selectField("t", "f1")
        store.setSelection([])
        #expect(store.selectedField == nil)
        store.setSelection(["t"])
        store.selectField("t", "f1")
        store.canvasSelect([])
        #expect(store.selectedField == nil)
    }

    @Test func resizeKeepsRowsEven() {
        let store = makeStore()
        store.replace(document(), url: nil)
        store.canvasResize("t", to: Rect(x: 100, y: 100, width: 300, height: 200))
        #expect(store.editor.document.nodes[0].table?.rowHeight == 50)
        // Dragging the top edge past the lowest row height leaves the bottom edge where it was.
        store.canvasResize("t", to: Rect(x: 100, y: 290, width: 300, height: 10))
        #expect(store.editor.document.nodes[0].frame == Rect(x: 100, y: 252, width: 300, height: 48))
    }

    @Test func agentCreatesAndEditsFields() async throws {
        let store = makeStore()
        let created = try await store.handleControl(.createNode(parent: nil, index: nil, node: JSONObject([
            "type": "entity-table", "name": "Order", "width": 240,
            "table": ["fields": [["name": "id", "key": "pk", "type": "int"], ["name": "user_id", "key": "fk"]]]])))
        let id = try #require((created as? [String: Any])?["id"] as? String)
        let first = try #require(store.editor.document.node(id)?.table?.fields[0])
        #expect(store.editor.document.node(id)?.height == 84)
        _ = try await store.handleControl(.updateNode(id, changes: JSONObject(["table": ["collapsed": true, "fields": [
            ["id": first.id, "name": "order_id", "key": "pk"], ["name": "total", "type": "decimal"]]]])))
        let table = try #require(store.editor.document.node(id)?.table)
        #expect(table.fields.map(\.name) == ["order_id", "total"] && table.fields[0].id == first.id && table.collapsed)
        #expect(store.editor.undoName == "Agent: Update Layer")
        store.undo()
        #expect(store.editor.document.node(id)?.table?.fields.map(\.name) == ["id", "user_id"])
    }

    @Test func doubleClickEditsCellsWithTabAndReturn() throws {
        let harness = CanvasHarness(document: document())
        let canvas = harness.canvas
        harness.store.setSelection(["t"])
        canvas.editCell(of: "t", at: Point(x: 150, y: 140))
        let editor = try #require(canvas.cellEditor)
        #expect(editor.cell == .field("f1", .name) && editor.field.stringValue == "id")
        #expect(canvas.hitTest(NSPoint(x: editor.field.frame.midX, y: canvas.bounds.height - editor.field.frame.midY)) !== canvas)
        editor.field.stringValue = "uid"
        func command(_ selector: Selector) { _ = editor.control(editor.field, textView: NSTextView(), doCommandBy: selector) }
        command(#selector(NSResponder.insertTab(_:)))
        #expect(editor.cell == .field("f1", .type))
        command(#selector(NSResponder.insertNewline(_:)))
        #expect(editor.cell == .field("f2", .type) && harness.store.selectedField?.field == "f2")
        editor.field.stringValue = "dropped"
        command(#selector(NSResponder.cancelOperation(_:)))
        #expect(canvas.cellEditor == nil)
        #expect(harness.store.editor.document.nodes[0].table?.fields.map(\.name) == ["uid", "name", "created_at"])
        #expect(harness.store.editor.document.nodes[0].table?.fields[1].type == "varchar(255)")
        harness.store.undo()
        #expect(harness.store.editor.document == document())
    }

    @Test func deletingTheRowEndsItsEditor() {
        let harness = CanvasHarness(document: document())
        harness.store.setSelection(["t"])
        harness.canvas.editCell(of: "t", at: Point(x: 150, y: 140))
        harness.store.deleteField("f1", in: "t")
        #expect(harness.canvas.cellEditor == nil)
    }

    @Test func drawsTitleBarAndStripes() throws {
        var node = document().nodes[0]
        node.table?.headerFill = DesignColor(r: 1, g: 0, b: 0)
        node.table?.stripeFill = DesignColor(r: 0, g: 0, b: 1)
        let image = try DesignRenderer.image(of: node, in: CGRect(x: 0, y: 0, width: 240, height: 112), scale: 1)
        var bytes = [UInt8](repeating: 0, count: 240 * 112 * 4)
        let context = try #require(CGContext(data: &bytes, width: 240, height: 112, bitsPerComponent: 8, bytesPerRow: 240 * 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 240, height: 112))
        func color(_ x: Int, _ y: Int) -> [UInt8] { Array(bytes[(y * 240 + x) * 4 ..< (y * 240 + x) * 4 + 3]) }
        #expect(color(2, 4) == [255, 0, 0])
        #expect(color(2, 32) == [255, 255, 255])
        #expect(color(2, 60) == [0, 0, 255])
        #expect(color(2, 108) == [255, 255, 255])
    }

    @Test func redrawsAtTheNewScaleAfterZooming() throws {
        let renderer = DesignRenderer()
        renderer.contentsScale = 1
        renderer.sync(document().nodes)
        let layer = try #require(renderer.layer(for: "t"))
        layer.displayIfNeeded()
        renderer.contentsScale = 4
        #expect(layer.needsDisplay() && layer.contentsScale == 4)
    }

    @Test func movingToAnotherFieldCommitsAndKeepsItsFocus() throws {
        let harness = CanvasHarness(document: document())
        let other = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 22))
        harness.canvas.addSubview(other)
        harness.store.setSelection(["t"])
        harness.canvas.editCell(of: "t", at: Point(x: 150, y: 140))
        let editor = try #require(harness.canvas.cellEditor)
        editor.field.currentEditor()?.string = "uid"
        harness.window.makeFirstResponder(other)
        #expect(harness.canvas.cellEditor == nil)
        #expect(other.currentEditor() != nil)
        #expect(harness.store.editor.document.nodes[0].table?.fields[0].name == "uid")
    }
}
