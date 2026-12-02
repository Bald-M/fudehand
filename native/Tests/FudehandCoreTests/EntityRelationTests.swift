import Foundation
import Testing
@testable import FudehandCore

private let measure: TextMeasure = { _, _ in Size(width: 10, height: 10) }
private func point(_ x: Double, _ y: Double) -> Point { Point(x: x, y: y) }

private func failure(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch let error as DesignError { return error.message } catch { return "\(error)" }
}

private func table(_ id: String, x: Double) -> DesignNode {
    var node = DesignNode(id: id, type: .entityTable, x: x, width: 200, height: 112)
    node.table = EntityPreset.columns.table
    return node
}

/// Tables u (x 0–200) and o (x 400–600), rows at y 28–56, 56–84, 84–112, joined u.f1 → o.f2.
private func editor(side: ConnectorSide? = nil) -> DesignEditor {
    var line = DesignNode(id: "c", type: .connector)
    line.connector = DesignConnector(start: ConnectorEnd(attachment: .field("u", "f1", side), marker: .one, markerSize: 14),
                                     end: ConnectorEnd(attachment: .field("o", "f2", nil), marker: .many, markerSize: 14))
    return DesignEditor(document: DesignDocument(nodes: [table("u", x: 0), table("o", x: 400), line]), measure: measure)
}

private func ends(_ editor: DesignEditor) -> (Point, Point) {
    let node = editor.document.node("c")!, connector = node.connector!
    return (connector.start.point + point(node.x, node.y), connector.end.point + point(node.x, node.y))
}

@Test func fieldEndsFollowTheirRows() throws {
    var e = editor()
    #expect(ends(e) == (point(200, 42), point(400, 70)))
    try e.perform("Move") { try $0.update("o") { $0.x = 500; $0.y = 100 } }
    #expect(ends(e) == (point(200, 42), point(500, 170)))
    try e.perform("Resize") { try $0.update("o") { $0.setHeight(200) } }
    #expect(ends(e).1 == point(500, 225))
    try e.perform("Insert") { try $0.update("u") { $0.table?.insertField(at: 0) } }
    #expect(ends(e).0 == point(200, 70))
    try e.perform("Delete another") { try $0.update("o") { $0.table?.fields.removeAll { $0.id == "f1" } } }
    #expect(ends(e).1 == point(500, 175))
    try e.perform("Collapse") { try $0.update("o") { $0.table?.collapsed = true } }
    #expect(ends(e).1 == point(500, 125))
    try e.perform("Cross") { try $0.update("o") { $0.x = -500 } }
    #expect(ends(e).0.x == 0 && ends(e).1.x == -300)
}

@Test func fixedFieldSideStays() throws {
    var e = editor(side: .left)
    #expect(ends(e).0 == point(0, 42))
    try e.perform("Cross") { try $0.update("o") { $0.x = -500 } }
    #expect(ends(e).0 == point(0, 42))
}

@Test func deletingTheRowFreesTheEndInOneStep() throws {
    var e = editor()
    let before = e.document
    try e.perform("Delete Field") { try $0.update("u") { $0.table?.fields.removeAll { $0.id == "f1" } } }
    let connector = try #require(e.document.node("c")?.connector)
    #expect(connector.start.attachment == nil && connector.end.attachment == .field("o", "f2", nil))
    #expect(ends(e).0 == point(200, 42))
    e.undo()
    #expect(e.document == before && !e.canUndo)
    try e.perform("Delete Table") { try $0.delete(["u"]) }
    #expect(e.document.node("c")?.connector?.start.attachment == nil)
}

@Test func joiningTwoFieldsOfOneTableLeavesFromOneSide() {
    var line = DesignNode(id: "c", type: .connector)
    line.connector = DesignConnector(start: ConnectorEnd(attachment: .field("u", "f1", nil)), end: ConnectorEnd(attachment: .field("u", "f3", nil)))
    let e = DesignEditor(document: DesignDocument(nodes: [table("u", x: 0), line]), measure: measure)
    #expect(ends(e) == (point(200, 42), point(200, 98)))
    #expect((e.document.node("c")?.width ?? 0) > 0)
}

@Test func fieldEndsAndCardinalitiesRoundTrip() throws {
    var e = editor(side: .left)
    for marker in ConnectorMarker.cardinalities {
        try e.perform("Marker") { try $0.update("c") { $0.connector?.start.marker = marker } }
        let again = DesignEditor(document: try DesignDocument.decode(try e.document.encoded()), measure: measure).document
        #expect(again.node("c")?.connector?.start == e.document.node("c")?.connector?.start)
        #expect(again.node("c")?.connector?.end.attachment == .field("o", "f2", nil))
    }
}

@Test func fieldEndsAreValidated() throws {
    func parse(_ start: [String: Any]) throws { _ = try DesignJSON.node(from: ["id": "c", "type": "connector", "connector": ["start": start, "end": ["x": 1, "y": 1]]]) }
    #expect(failure { try parse(["field": "f1"]) } == "Layer c: connector.start.field needs connector.start.node")
    #expect(failure { try parse(["node": "u", "field": "f1", "side": "top"]) } == "Layer c: connector.start.side of an end on a field must be left or right; got top")
    #expect(failure { try parse(["node": "u", "field": "f1", "position": 0.5]) } == "Layer c: connector.start takes one of anchor, position, and field")
    var document = editor().document
    try document.update("c") { $0.connector?.start.attachment = .field("u", "nope", nil) }
    #expect(failure { try document.checkConnectors(["c"]) } == "Layer c: connector.start is attached to a field that does not exist: nope")
    document.nodes.append(DesignNode(id: "r", type: .rectangle))
    try document.update("c") { $0.connector?.start.attachment = .field("r", "f1", nil) }
    #expect(failure { try document.checkConnectors(["c"]) } == "Layer c: connector.start takes field only when node is an entity table; r is a rectangle")
}

@Test func patchingAnEndReplacesItsField() throws {
    var node = try #require(editor(side: .left).document.node("c"))
    func patch(_ start: [String: Any]) throws { try DesignJSON.apply(DesignJSON.replacingAttachments(["connector": ["start": start]]), to: &node) }
    try patch(["field": "f2"])
    #expect(node.connector?.start.attachment == .field("u", "f2", .left))
    try patch(["anchor": ["x": 0, "y": 0.5]])
    #expect(node.connector?.start.attachment == .fixed("u", point(0, 0.5)))
    try patch(["field": "f3"])
    #expect(node.connector?.start.attachment == .field("u", "f3", nil))
    try patch(["node": "o"])
    #expect(node.connector?.start.attachment == .smart("o"))
}

@Test func drawingBetweenTablesMakesARelationOnRows() throws {
    let document = DesignDocument(nodes: [table("u", x: 0), table("o", x: 400)])
    let index = DesignIndex(document)
    let points = ConnectorEditing.connectionPoints(of: "u", in: index, scale: 1)
    #expect(points.count == 2 + 2 * 3)
    #expect(points.contains { $0.point == point(212, 42) && $0.anchor == point(1, 42.0 / 112) })
    #expect(ConnectorEditing.connectionPoints(of: "u", in: index, scale: 0.4).count == 2)
    func drawn(to end: Point) throws -> DesignConnector {
        try #require(ConnectorEditing.applying(.connect("u", anchor: point(1, 42.0 / 112)), at: end, to: index, scale: 1, constrained: false, freely: false,
                                               newID: "n").node("n")?.connector)
    }
    let inside = try drawn(to: point(500, 70))
    #expect(inside.start.attachment == .field("u", "f1", .right) && inside.end.attachment == .field("o", "f2", nil))
    #expect(inside.routing == .orthogonal && inside.start.marker == .one && inside.end.marker == .many)
    #expect(try drawn(to: point(404, 100)).end.attachment == .field("o", "f3", .left))
    #expect(try drawn(to: point(500, 14)).end.attachment == .smart("o"))
    let free = try drawn(to: point(300, 300))
    #expect(free.end.attachment == nil && free.end.marker == .arrow)
}

@Test func connectionPointsStayInRangeOnFractionalGeometry() throws {
    var rectangle = DesignNode(id: "r", type: .rectangle, x: 3.7, y: -903.3, width: 200.1, height: 194.6)
    rectangle.fill = .white
    var u = table("u", x: 300.3)
    u.y = -903.3
    u.table?.rowHeight = 48.65
    let document = DesignEditor(document: DesignDocument(nodes: [rectangle, u]), measure: measure).document
    let index = DesignIndex(document)
    for id in ["r", "u"] {
        for place in ConnectorEditing.connectionPoints(of: id, in: index, scale: 1) {
            #expect((0...1).contains(place.anchor.x) && (0...1).contains(place.anchor.y))
        }
    }
    let bottom = try #require(ConnectorEditing.connectionPoints(of: "r", in: index, scale: 1).first { $0.anchor.y > 0.9 })
    let drawn = ConnectorEditing.applying(.connect("r", anchor: bottom.anchor), at: point(500, 500), to: index, scale: 1, constrained: false,
                                          freely: true, newID: "n")
    #expect(try DesignDocument.decode(drawn.encoded()).node("n") != nil)
}

@Test func endsDropOnRowsOfGroupedTables() {
    var group = DesignNode(id: "g", type: .group, width: 200, height: 112)
    group.children = [table("u", x: 0)]
    let index = DesignIndex(DesignDocument(nodes: [group]))
    #expect(ConnectorEditing.drop(at: point(100, 42), in: index, scale: 1, ignoring: nil, other: nil) == .field("u", "f1", nil))
    // Too narrow on screen to tell the sides from the middle.
    #expect(ConnectorEditing.drop(at: point(100, 42), in: index, scale: 0.1, ignoring: nil, other: nil) == .field("u", "f1", nil))
}

@Test func stackedTablesLeaveFromTheSameSide() throws {
    var e = editor()
    for x in [0.0, 1, -1] {
        try e.perform("Stack") { try $0.update("o") { $0.x = x; $0.y = 300 } }
        #expect(ends(e) == (point(200, 42), point(200 + x, 370)))
    }
}

@Test func relationsKeepADefaultStyleWithCardinalities() {
    var style = ConnectorStyle()
    #expect(style.entityRelation.startMarker == .one && style.entityRelation.endMarker == .many)
    style.endMarker = .zeroOrMany
    style.routing = .curved
    #expect(style.entityRelation == style)
}

@Test func createdRelationsTakeTheEntityStyle() {
    let document = DesignDocument(nodes: [table("u", x: 0), table("o", x: 400), DesignNode(id: "r", type: .rectangle)])
    func marker(_ end: String, _ target: String) -> String? {
        let object = DesignJSON.fillingConnectorStyle(["type": "connector", "connector": ["start": ["node": "u", "field": "f1"], "end": ["node": target]]], in: document)
        return ((object["connector"] as? [String: Any])?[end] as? [String: Any])?["marker"] as? String
    }
    #expect(marker("start", "o") == "er-one" && marker("end", "o") == "er-many")
    #expect(marker("end", "r") == "arrow")
}

@Test func cardinalitiesDrawDistinctSymbolsWithinTheMarker() {
    let connector = editor().document.node("c")!.connector!
    var seen: [[PathElement]] = []
    for marker in ConnectorMarker.cardinalities {
        var line = connector
        line.start.marker = marker
        let drawing = ConnectorPath.drawing(line, strokeWidth: 1)
        #expect(drawing.markers.count == 2 && !drawing.markers[0].filled)
        #expect(!seen.contains(drawing.markers[0].elements))
        seen.append(drawing.markers[0].elements)
        for case .move(let p) in drawing.markers[0].elements {
            #expect(hypot(p.x - line.geometry.route[0].x, p.y - line.geometry.route[0].y) <= 14.5)
        }
        // The two ends are drawn independently.
        #expect(drawing.markers[1] == ConnectorPath.drawing(connector, strokeWidth: 1).markers[1])
    }
}
