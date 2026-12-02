import Foundation
import Testing
@testable import FudehandCore

private func tableNode(_ fields: [String: Any] = [:], table: [String: Any] = [:]) throws -> DesignNode {
    try DesignJSON.node(from: ["id": "t", "type": "entity-table", "table": table].merging(fields) { $1 })
}

private func failure(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch let error as DesignError { return error.message } catch { return "\(error)" }
}

private let measure: TextMeasure = { _, _ in Size(width: 10, height: 10) }

private func sample(_ preset: EntityPreset = .columns) -> DesignNode {
    var node = DesignNode(id: "t", type: .entityTable, name: "User", x: 10, y: 20, width: 240, height: 112)
    node.table = preset.table
    return node
}

@Test func entityTableRoundTripsThroughFile() throws {
    var node = sample()
    node.table?.collapsed = true
    node.table?.showKeys = false
    node.table?.headerFill = .white
    node.table?.rowHeight = 30
    let again = try DesignDocument.decode(try DesignDocument(nodes: [node]).encoded())
    #expect(again.nodes == [node])
}

@Test func entityTableDefaultsAndRowIDs() throws {
    let table = try #require(try tableNode(table: ["fields": [["name": "id", "key": "pk"], ["id": "x", "name": "n"]]]).table)
    #expect(table.rowHeight == EntityTable.defaultRowHeight && !table.collapsed && table.showKeys && table.showTypes)
    #expect(table.fields.map(\.name) == ["id", "n"])
    #expect(table.fields[0].key == .primary && !table.fields[0].id.isEmpty && table.fields[1].id == "x")
}

@Test func entityTableValidates() {
    #expect(failure { _ = try DesignJSON.node(from: ["id": "t", "type": "entity-table"]) } == "Layer t: entity-table layer is missing table")
    #expect(failure { _ = try tableNode(table: ["fields": [["id": "a", "name": "x"], ["id": "a", "name": "y"]]]) } == "Layer t: duplicate field id a")
    #expect(failure { _ = try tableNode(table: ["fields": [["id": "a"]]]) } == "Layer t: missing table.fields[0].name")
    #expect(failure { _ = try tableNode(table: ["fields": [["name": "x", "key": "uk"]]]) } == "Layer t: table.fields[0].key must be one of none, pk, fk; got uk")
    #expect(failure { _ = try tableNode(table: ["fields": [["name": "x", "size": 1]]]) } == "Layer t: unsupported field table.fields[0].size")
    #expect(failure { _ = try tableNode(table: ["collapsed": 1]) } == "Layer t: table.collapsed must be true or false")
    #expect(failure { _ = try tableNode(table: ["rowHeight": 5]) } == "Layer t: table.rowHeight must not be less than 12")
    #expect(failure { _ = try tableNode(table: ["fields": "x"]) } == "Layer t: table.fields must be an array of objects")
    #expect(failure { _ = try tableNode(table: ["fields": Array(repeating: ["name": "x"], count: 201)]) } == "Layer t: table.fields must hold at most 200 fields")
    #expect(failure { _ = try tableNode(["children": []]) } == "Layer t: entity-table does not support children")
    #expect(failure { _ = try DesignJSON.node(from: ["id": "r", "type": "rectangle", "table": [:]]) } == "Layer r: rectangle does not support table")
}

@Test func entityTablePresetsChooseColumns() {
    #expect(EntityPreset.plain.table.columns(width: 240).map(\.column) == [.name])
    #expect(EntityPreset.keys.table.columns(width: 240).map(\.column) == [.key, .name])
    #expect(EntityPreset.types.table.columns(width: 240).map(\.column) == [.name, .type])
    let columns = EntityPreset.columns.table.columns(width: 240)
    #expect(columns.map(\.column) == [.key, .name, .type])
    #expect(columns.map(\.x) == [0, 40, 160] && columns.map(\.width) == [40, 120, 80])
}

@Test func entityTableHeightFollowsRows() {
    var nodes = [sample()]
    nodes[0].height = 5
    DesignLayout.apply(to: &nodes, measure: measure)
    #expect(nodes[0].height == 28 * 4)
    nodes[0].table?.collapsed = true
    DesignLayout.apply(to: &nodes, measure: measure)
    #expect(nodes[0].height == 28)
    nodes[0].table?.collapsed = false
    DesignLayout.apply(to: &nodes, measure: measure)
    #expect(nodes[0].height == 28 * 4)
}

@Test func entityTableResizesRowsEvenly() {
    var node = sample()
    node.setHeight(200)
    #expect(node.table?.rowHeight == 50 && node.height == 200)
    #expect(node.table?.rowRect("f2", width: 240) == Rect(x: 0, y: 100, width: 240, height: 50))
    node.setHeight(1)
    #expect(node.table?.rowHeight == 12 && node.height == 48)
}

@Test func entityTableIgnoresVerticalFillAndStretch() {
    var frame = DesignNode(id: "f", type: .frame, width: 500, height: 400)
    frame.layout = AutoLayout(direction: .horizontal, crossAlign: .stretch)
    var table = sample()
    table.sizing.vertical = .fill
    frame.children = [table]
    var nodes = [frame]
    DesignLayout.apply(to: &nodes, measure: measure)
    #expect(nodes[0].children[0].height == 112)
    nodes[0].layout = AutoLayout(direction: .vertical, crossAlign: .stretch)
    DesignLayout.apply(to: &nodes, measure: measure)
    #expect(nodes[0].children[0].height == 112 && nodes[0].children[0].width == 500)
}

@Test func entityTableFindsCells() {
    let table = EntityPreset.columns.table
    #expect(table.cell(at: Point(x: 100, y: 10), width: 240) == .title)
    #expect(table.cell(at: Point(x: 10, y: 30), width: 240) == .field("f1", .key))
    #expect(table.cell(at: Point(x: 239, y: 112), width: 240) == .field("f3", .type))
    #expect(table.cell(at: Point(x: 241, y: 10), width: 240) == nil)
    #expect(table.rect(.field("f2", .name), width: 240) == Rect(x: 40, y: 56, width: 120, height: 28))
    var collapsed = table
    collapsed.collapsed = true
    #expect(collapsed.cell(at: Point(x: 10, y: 28), width: 240) == .title)
    #expect(collapsed.rowRect("f1", width: 240) == nil)
}

@Test func entityTableMovesBetweenCells() {
    let table = EntityPreset.columns.table
    #expect(table.cell(after: .title, width: 240) == .field("f1", .key))
    #expect(table.cell(after: .field("f1", .type), width: 240) == .field("f2", .key))
    #expect(table.cell(after: .field("f1", .key), backward: true, width: 240) == .title)
    #expect(table.cell(after: .field("f3", .type), width: 240) == nil)
    #expect(table.cell(after: .field("f1", .type), down: true, width: 240) == .field("f2", .type))
    #expect(table.cell(after: .field("f3", .name), down: true, width: 240) == nil)
    #expect(EntityPreset.plain.table.cell(after: .field("f1", .name), width: 240) == .field("f2", .name))
}

@Test func entityTableEditsFields() throws {
    var table = EntityPreset.columns.table
    table.setText("fk", "f2", .key)
    table.setText("nonsense", "f1", .key)
    table.setText("email", "f2", .name)
    #expect(table.fields[1] == EntityField(id: "f2", key: .foreign, name: "email", type: "varchar(255)"))
    #expect(table.fields[0].key == .primary)
    let inserted = table.insertField(at: 1)
    let id = try #require(inserted)
    #expect(table.fields.map(\.id) == ["f1", id, "f2", "f3"])
    table.setFieldCount(2)
    #expect(table.fields.map(\.id) == ["f1", id])
    table.setFieldCount(500)
    #expect(table.fields.count == 200 && Set(table.fields.map(\.id)).count == 200)
    let refused = table.insertField(at: 0)
    #expect(refused == nil)
}

@Test func entityTablePatchesAndUndoes() throws {
    var editor = DesignEditor(document: DesignDocument(nodes: [sample()]), measure: measure)
    let before = editor.document
    try editor.perform("Insert Field") { try $0.update("t") { $0.table?.insertField(at: 0) } }
    #expect(editor.document.nodes[0].height == 28 * 5)
    editor.undo()
    #expect(editor.document == before && !editor.canUndo)
    try editor.perform("Patch") { try $0.update("t") { try DesignJSON.apply(["table": ["showTypes": false]], to: &$0) } }
    #expect(editor.document.nodes[0].table?.fields.count == 3 && editor.document.nodes[0].table?.showTypes == false)
    try editor.perform("Height") { try $0.update("t") { try DesignJSON.apply(["height": 80], to: &$0) } }
    #expect(editor.document.nodes[0].table?.rowHeight == 20 && editor.document.nodes[0].height == 80)
}

@Test func entityTableColorsAndFind() throws {
    var node = sample()
    node.table?.headerFill = try DesignColor(hex: "#112233")
    let document = DesignDocument(nodes: [node])
    #expect(SelectionColors.collect(["t"], in: document).map(\.color.hex) == ["#000000", "#112233"])
    #expect(DesignFind.matches(in: document, query: "varchar").map(\.id) == ["t"])
}

@Test func entityTableExportsHTML() throws {
    var node = sample()
    node.table?.stripeFill = try DesignColor(hex: "#EEEEEE")
    let html = try DesignHTML.export(node, iconArtwork: { _ in nil }).html
    #expect(html.contains("<div>User</div>") && html.contains(">varchar(255)</div>") && html.contains("#EEEEEE"))
    #expect(!html.contains("border-right"))
    node.stroke = DesignStroke(color: .black, width: 1)
    node.sizing.vertical = .fill
    var frame = DesignNode(id: "f", type: .frame, width: 500, height: 400)
    frame.layout = AutoLayout(direction: .vertical)
    frame.children = [node]
    let nested = try DesignHTML.export(frame, iconArtwork: { _ in nil }).html
    #expect(nested.contains("border-right") && nested.contains("height: 112px") && !nested.contains("flex: 1 1 0"))
}

@Test func entityTableHeightSetsRowHeight() throws {
    let fields = [["name": "a"], ["name": "b"], ["name": "c"]]
    #expect(try tableNode(["height": 200], table: ["fields": fields]).table?.rowHeight == 50)
    #expect(try tableNode(["height": 200], table: ["fields": fields, "rowHeight": 30]).table?.rowHeight == 30)
    #expect(failure { _ = try tableNode(["height": 5000], table: ["fields": fields]) }
            == "Layer t: height must be from 48 to 800 for this table (row height 12–200)")
}
