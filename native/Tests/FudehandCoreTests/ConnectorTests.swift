import Foundation
import Testing
@testable import FudehandCore

private func rect(_ id: String, _ x: Double, _ y: Double, _ width: Double = 100, _ height: Double = 100) -> DesignNode {
    DesignNode(id: id, type: .rectangle, x: x, y: y, width: width, height: height)
}

private func line(_ id: String, _ start: ConnectorAttachment?, _ end: ConnectorAttachment?, _ routing: ConnectorRouting = .orthogonal) -> DesignNode {
    var node = DesignNode(id: id, type: .connector, width: 0, height: 0)
    node.stroke = DesignStroke(color: .black, width: 1)
    var connector = DesignConnector(start: ConnectorEnd(attachment: start), end: ConnectorEnd(point: Point(x: 100, y: 0), attachment: end))
    connector.routing = routing
    node.connector = connector
    return node
}

private func editor(_ nodes: [DesignNode]) -> DesignEditor { DesignEditor(document: DesignDocument(nodes: nodes), measure: fakeMeasure) }

private func route(_ id: String, _ document: DesignDocument) -> [Point] {
    guard let node = document.node(id), let rect = document.worldRect(id) else { return [] }
    return (node.connector?.geometry.route ?? []).map { Point(x: rect.x + $0.x, y: rect.y + $0.y) }
}

private func points(_ values: (Double, Double)...) -> [Point] { values.map { Point(x: $0.0, y: $0.1) } }

private func isOrthogonal(_ points: [Point]) -> Bool { zip(points, points.dropFirst()).allSatisfy { $0.x == $1.x || $0.y == $1.y } }

// MARK: Model

private func connectorObject(_ connector: [String: Any]) -> [String: Any] { ["id": "c", "type": "connector", "connector": connector] }
private let ends: [String: Any] = ["start": ["x": 0, "y": 0], "end": ["x": 10, "y": 20]]

@Test func connectorRoundTripsThroughJSON() throws {
    var node = line("c", .fixed("a", Point(x: 0.25, y: 1)), .line("d", 0.4), .curved)
    node.connector?.waypoints = points((1, 2), (3, 4))
    node.connector?.dash = [4, 2]
    node.connector?.isDouble = true
    node.connector?.cornerRadius = 6
    node.connector?.jump = .gap
    node.connector?.labels = [ConnectorLabel(text: "1:n", position: 0.2, placement: .left, fontSize: 14, color: .white)]
    node.connector?.start.marker = .diamond
    node.connector?.end.markerSize = 20
    node.connector?.geometry.route = points((0, 0), (10, 10), (20, 20), (30, 30))
    #expect(try DesignJSON.node(from: DesignJSON.object(node, includeImageData: true)) == node)
    var free = line("c", nil, .smart("a"))
    free.connector?.start.side = .top
    #expect(try DesignJSON.node(from: DesignJSON.object(free, includeImageData: true)) == free)
}

private let badConnectors: [(String, String)] = [
    (#"{"start": {"x": 0}}"#, "missing connector.end"),
    (#"{"start": {"node": "a", "anchor": {"x": 0.5, "y": 2}}, "end": {}}"#, "connector.start.anchor.y must not be greater than 1"),
    (#"{"start": {"node": "a", "anchor": {"x": 0, "y": 0}, "position": 0.5}, "end": {}}"#, "connector.start takes anchor or position, not both"),
    (#"{"start": {"position": 0.5}, "end": {}}"#, "connector.start.position needs connector.start.node"),
    (#"{"start": {"node": "a", "side": "top"}, "end": {}}"#, "connector.start.side is only for a free end or an end on a field"),
    (#"{"start": {"marker": "star"}, "end": {}}"#, "connector.start.marker must be one of none, arrow, hollow-arrow, circle, square, diamond, er-one, er-many, er-only-one, er-zero-or-one, er-one-or-many, er-zero-or-many; got star"),
    (#"{"start": {"markerSize": 0}, "end": {}}"#, "connector.start.markerSize must not be less than 1"),
    (#"{"start": {}, "end": {}, "routing": "zigzag"}"#, "connector.routing must be one of straight, orthogonal, curved; got zigzag"),
    (#"{"start": {}, "end": {}, "dash": [0, 0]}"#, "connector.dash must be an array of at most 16 non-negative numbers that are not all 0"),
    (#"{"start": {}, "end": {}, "labels": [{"position": 0.5}]}"#, "missing connector.labels[0].text"),
    (#"{"start": {}, "end": {}, "waypoints": [{"x": 1}]}"#, "missing connector.waypoints[0].y"),
    (#"{"start": {}, "end": {}, "jump": "hop"}"#, "connector.jump must be one of none, arc, gap; got hop"),
]

@Test(arguments: badConnectors.indices)
func connectorFieldsAreValidated(_ number: Int) throws {
    let (json, message) = badConnectors[number]
    let connector = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
    #expect(throws: DesignError("Layer c: \(message)")) { try DesignJSON.node(from: connectorObject(connector)) }
}

@Test func connectorsHaveNoFillEffectsOrChildren() throws {
    for (key, value) in [("fill", "#FFFFFF"), ("effects", [] as [Any]), ("children", [] as [Any]), ("cornerRadius", 3)] as [(String, Any)] {
        var object = connectorObject(ends)
        object[key] = value
        #expect(throws: DesignError("Layer c: connector does not support \(key)")) { try DesignJSON.node(from: object) }
    }
    #expect(throws: DesignError("Layer c: connector layer is missing connector")) { try DesignJSON.node(from: ["id": "c", "type": "connector"]) }
    #expect(throws: DesignError("Layer r: rectangle does not support connector")) {
        try DesignJSON.node(from: ["id": "r", "type": "rectangle", "connector": ends])
    }
}

@Test func updatingAConnectorMergesEndsAndRefusesDerivedFields() throws {
    var node = line("c", .smart("a"), .smart("b"))
    try DesignJSON.apply(["connector": ["end": ["marker": "circle"], "routing": "curved"]], to: &node)
    #expect(node.connector?.end.marker == .circle && node.connector?.end.attachment == .smart("b") && node.connector?.routing == .curved)
    try DesignJSON.apply(["connector": ["start": ["node": NSNull(), "x": 5, "y": 6]]], to: &node)
    #expect(node.connector?.start.attachment == nil && node.connector?.start.point == Point(x: 5, y: 6))
    #expect(throws: DesignError("Layer c: width of a connector follows its route; change its ends instead")) { try DesignJSON.apply(["width": 5], to: &node) }
    #expect(throws: DesignError("Layer c: cannot change connector.route")) { try DesignJSON.apply(["connector": ["route": [] as [Any]]], to: &node) }
}

@Test func documentKeepsConnectorSettingsAndOpensOlderFiles() throws {
    var document = DesignDocument(nodes: [rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))])
    document.connectorJumps = .arc
    document.connectorStyle.stroke.width = 3
    document.connectorStyle.endMarker = .diamond
    let saved = DesignEditor(document: document, measure: fakeMeasure).document
    let opened = DesignEditor(document: try DesignDocument.decode(saved.encoded()), measure: fakeMeasure).document
    #expect(opened == saved)
    let old = Data(#"{"format":"fudehand.design","version":11,"nodes":[{"id":"a","type":"rectangle"}]}"#.utf8)
    #expect(try DesignDocument.decode(old).connectorStyle == ConnectorStyle())
}

@Test func agentConnectorsTakeTheDocumentsStyle() throws {
    var style = ConnectorStyle()
    style.routing = .curved
    style.startMarker = .circle
    let object = DesignJSON.fillingConnectorStyle(connectorObject(["start": [:], "end": ["marker": "none"]]), style)
    let node = try DesignJSON.node(from: object)
    #expect(node.connector?.routing == .curved && node.connector?.start.marker == .circle && node.connector?.end.marker == ConnectorMarker.none)
    #expect(node.stroke == style.stroke)
}

// MARK: Routing

@Test func tidyingDropsDuplicatesAndMiddlePoints() {
    #expect(ConnectorRouter.tidied(points((0, 0), (0, 0), (5, 0), (10, 0), (10, 0), (10, 5), (10, 9))) == points((0, 0), (10, 0), (10, 9)))
    #expect(ConnectorRouter.tidied(points((3, 3), (3, 3))) == points((3, 3), (3, 3)))
    // A spike that runs out and straight back.
    #expect(ConnectorRouter.tidied(points((0, 0), (10, 0), (4, 0), (4, 8))) == points((0, 0), (4, 0), (4, 8)))
}

@Test func smartEndsFollowTheLayersPositions() throws {
    var e = editor([rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))])
    #expect(route("c", e.document) == points((100, 50), (300, 50)))
    e.applyLive { try? $0.update("b") { $0.x = 0; $0.y = 400 } }
    #expect(route("c", e.document) == points((50, 100), (50, 400)))
    e.applyLive { try? $0.update("b") { $0.x = -300; $0.y = 0 } }
    #expect(route("c", e.document) == points((0, 50), (-200, 50)))
    e.applyLive { try? $0.update("b") { $0.x = 300; $0.y = 60 } }
    #expect(route("c", e.document) == points((100, 50), (200, 50), (200, 110), (300, 110)))
    let node = e.document.node("c")!
    #expect(node.frame == Rect(x: 100, y: 50, width: 200, height: 60))
}

@Test func fixedEndsKeepTheirPlaceWhenTheLayerIsResized() throws {
    var e = editor([rect("a", 0, 0), rect("b", 400, 0), line("c", .fixed("a", Point(x: 1, y: 0.25)), .smart("b"), .straight)])
    #expect(route("c", e.document)[0] == Point(x: 100, y: 25))
    e.applyLive { try? $0.update("a") { $0.width = 200; $0.height = 400 } }
    #expect(route("c", e.document)[0] == Point(x: 200, y: 100))
}

@Test func orthogonalRoutesGoAroundLayersOfTheSameFrame() throws {
    let blocked = [rect("a", 0, 0), rect("wall", 150, -100, 100, 300), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))]
    let path = route("c", editor(blocked).document)
    #expect(isOrthogonal(path) && path.first == Point(x: 100, y: 50) && path.last == Point(x: 300, y: 50))
    #expect(!ConnectorRouter.hits(path, [Rect(x: 140.01, y: -109.99, width: 119.98, height: 319.98)]))
    // Straight through once the wall is hidden, or is inside another frame.
    var hidden = blocked
    hidden[1].visible = false
    #expect(route("c", editor(hidden).document) == points((100, 50), (300, 50)))
    var inFrame = DesignNode(id: "f", type: .frame, x: 1000, y: 0, width: 500, height: 500)
    inFrame.children = [line("d", .smart("a"), .smart("b"))]
    #expect(route("d", editor([blocked[0], blocked[1], blocked[2], inFrame]).document) == points((100, 50), (300, 50)))
    // Every way blocked is no reason to hang: a plain line through.
    let shut = (0..<60).map { rect("w\($0)", 150, Double($0) * 90 - 2700, 100, 120) }
    let through = route("c", editor([blocked[0], blocked[2]] + shut + [blocked[3]]).document)
    #expect(through.first == Point(x: 100, y: 50) && through.last == Point(x: 300, y: 50))
}

@Test func orthogonalRoutesLeaveTheirLayersOutward() throws {
    // b is left of a's right side, which a fixed end leaves from.
    let document = editor([rect("a", 0, 0), rect("b", -300, 0), line("c", .fixed("a", Point(x: 1, y: 0.5)), .smart("b"))]).document
    let path = route("c", document)
    #expect(path[1].x >= 110 && isOrthogonal(path))
    #expect(!ConnectorRouter.hits(path, [Rect(x: 0, y: 0, width: 100, height: 100), Rect(x: -300, y: 0, width: 100, height: 100)]))
    let loop = route("c", editor([rect("a", 0, 0), line("c", .smart("a"), .smart("a"))]).document)
    #expect(loop == points((100, 50), (120, 50), (120, 120), (50, 120), (50, 100)))
}

@Test func orthogonalRoutesPassThroughTheirWaypoints() throws {
    var c = line("c", .smart("a"), .smart("b"))
    c.connector?.waypoints = points((250, 50), (250, 400))
    let document = editor([rect("a", 0, 0), rect("b", 400, 350), c]).document
    #expect(route("c", document) == points((100, 50), (250, 50), (250, 400), (400, 400)))
    var moved = editor([rect("a", 0, -80), rect("b", 400, 350), c])
    #expect(route("c", moved.document) == points((100, -30), (250, -30), (250, 400), (400, 400)))
    moved.applyLive { try? $0.update("c") { $0.connector?.waypoints = [] } }
    #expect(isOrthogonal(route("c", moved.document)))
}

@Test func coincidentAndEmptyTargetsGiveFinitePoints() throws {
    for routing in ConnectorRouting.allCases {
        for nodes in [[rect("a", 0, 0, 0, 0), rect("b", 0, 0, 0, 0)], [rect("a", 0, 0), rect("b", 0, 0)], [rect("a", 0, 0, 500, 500), rect("b", 100, 100, 50, 50)]] {
            let document = editor(nodes + [line("c", .smart("a"), .smart("b"), routing)]).document
            let path = route("c", document)
            #expect(path.count >= 2 && path.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            let drawing = ConnectorPath.drawing(document.node("c")!.connector!, strokeWidth: 1)
            #expect(drawing.lines.isEmpty == false)
        }
    }
}

@Test func curvedRoutesAreCubicSegmentsLeavingTheirSides() throws {
    var c = line("c", .smart("a"), .smart("b"), .curved)
    #expect(route("c", editor([rect("a", 0, 0), rect("b", 300, 0), c]).document) == points((100, 50), (200, 50), (200, 50), (300, 50)))
    c.connector?.waypoints = points((200, 200))
    let path = route("c", editor([rect("a", 0, 0), rect("b", 300, 0), c]).document)
    #expect(path.count == 7 && path[3] == Point(x: 200, y: 200))
}

// MARK: Sync

@Test func endsOnConnectorsFollowThem() throws {
    // d is drawn before the connector it ends on.
    var e = editor([rect("a", 0, 0), rect("b", 300, 0), rect("x", 150, 300), line("d", .smart("x"), .line("c", 0.5)), line("c", .smart("a"), .smart("b"))])
    #expect(route("d", e.document) == points((200, 300), (200, 50)))
    e.applyLive { try? $0.update("b") { $0.x = 500 } }
    #expect(route("d", e.document).last == Point(x: 300, y: 50))
    // Two connectors on each other are free where they are.
    let cycle = editor([line("p", nil, .line("q", 0.5)), line("q", nil, .line("p", 0.5))]).document
    #expect(cycle.node("p")?.connector?.end.attachment == nil || cycle.node("q")?.connector?.end.attachment == nil)
}

@Test func deletedTargetsFreeTheEndInTheSameStep() throws {
    var e = editor([rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))])
    let before = route("c", e.document)
    try e.perform("Delete") { try $0.delete(["b"]) }
    #expect(e.document.node("c")?.connector?.end.attachment == nil && route("c", e.document) == before)
    #expect(e.undo() && e.document.node("c")?.connector?.end.attachment == .smart("b"))
    e.applyLive { try? $0.update("b") { $0.y = 200 } }
    #expect(route("c", e.document).last?.y == 250)
}

@Test func anEditThatChangesNothingIsNoStep() throws {
    var e = editor([rect("a", 0.1, 0.7, 33.3, 41.7), rect("b", 300.3, 17.9), line("c", .smart("a"), .smart("b")), line("d", nil, .line("c", 0.3), .curved)])
    let start = e.document
    try e.perform("Nothing") { try $0.update("a") { $0.width = 33.3 } }
    #expect(!e.canUndo && e.document == start)
    try e.perform("Move") { try $0.update("a") { $0.x += 10.1 } }
    try e.perform("Back") { try $0.update("a") { $0.x -= 10.1 } }
    #expect(zip(route("c", e.document), route("c", start)).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1e-5 })
}

@Test func movingAConnectorMovesItsFreeEndsAndWaypoints() throws {
    var c = line("c", nil, nil, .straight)
    c.connector?.waypoints = points((50, 50))
    var e = editor([c])
    e.applyLive { try? $0.update("c") { $0.x += 10; $0.y += 20 } }
    #expect(route("c", e.document) == points((10, 20), (60, 70), (110, 20)))
}

@Test func connectorsTakeNoPartInAutoLayout() throws {
    var frame = DesignNode(id: "f", type: .frame)
    frame.layout = AutoLayout(direction: .horizontal, spacing: 40)
    frame.sizing = Sizing(horizontal: .hug, vertical: .hug)
    frame.children = [rect("a", 0, 0), line("c", .smart("a"), .smart("b")), rect("b", 0, 0)]
    let document = editor([frame]).document
    #expect(document.node("f")?.width == 240 && document.node("b")?.x == 140)
    #expect(route("c", document) == points((100, 50), (140, 50)))
}

@Test func groupsHoldTheirConnectors() throws {
    var group = DesignNode(id: "g", type: .group, x: 50, y: 50)
    group.children = [rect("a", 0, 0), line("c", .smart("a"), .smart("far"))]
    var e = editor([group, rect("far", 500, 50)])
    #expect(route("c", e.document) == points((150, 100), (500, 100)))
    #expect(e.document.node("g")?.width == 450)
    e.applyLive { try? $0.update("far") { $0.x = 700 } }
    #expect(e.document.node("g")?.width == 650 && route("c", e.document).last == Point(x: 700, y: 100))
    let settled = e.document
    e.applyLive { try? $0.update("far") { $0.name = "Far" } }
    #expect(e.document.node("g") == settled.node("g"))
}

@Test func instancesConnectTheirOwnLayers() throws {
    var main = DesignNode(id: "m", type: .frame, width: 400, height: 100)
    main.component = true
    main.children = [rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))]
    var e = editor([main])
    var existing = e.document.allIDs()
    var copy = ComponentSync.makeInstance(of: e.document.node("m")!, existing: &existing)
    copy.y = 500
    try e.perform("Insert") { try $0.insert(copy, parent: nil, index: nil) }
    let instance = e.document.node(copy.id)!
    let own = instance.children[2].id
    #expect(e.document.node(own)?.connector?.start.attachment == .smart(instance.children[0].id))
    #expect(route(own, e.document) == points((100, 550), (300, 550)))
    try e.perform("Move in Main") { try $0.update("b") { $0.y = 60 } }
    #expect(route(own, e.document).last == Point(x: 300, y: 610))
    #expect(e.document.node(own)?.overrides == [])
    // Moving a layer in the instance reroutes it without overriding the connector.
    try e.perform("Move in Instance") { try $0.update(instance.children[1].id) { $0.x = 340 } }
    #expect(route(own, e.document).last?.x == 340)
    #expect(e.document.node(own)?.overrides == [])
    let opened = DesignEditor(document: try DesignDocument.decode(e.document.encoded()), measure: fakeMeasure).document
    #expect(opened == e.document)
}

@Test func pasteKeepsThePath() throws {
    let wall = rect("wall", 150, -20, 50, 200)
    let e = editor([rect("a", 0, 0), wall, rect("b", 300, 0), line("c", .smart("a"), .smart("b"))])
    let original = route("c", e.document)
    func pasted(_ ids: Set<String>, _ document: DesignDocument) throws -> (DesignEditor, [String]) {
        var target = DesignEditor(document: document, measure: fakeMeasure)
        let clip = try LayerClipboard(data: LayerClipboard(copying: ids, from: e.document).data())
        var roots: [String] = []
        try target.perform("Paste") { roots = try clip.paste(into: &$0, frame: nil, visible: nil, step: 1, related: []) }
        return (target, roots)
    }
    func shifted(_ points: [Point]) -> [Point] { points.map { Point(x: $0.x - 10, y: $0.y - 10) } }
    func same(_ a: [Point], _ b: [Point]) -> Bool { a.count == b.count && zip(a, b).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1e-6 } }
    // Alone: both ends are free, the path is kept.
    let (alone, ids) = try pasted(["c"], e.document)
    #expect(alone.document.node(ids[0])?.connector?.start.attachment == nil)
    #expect(same(shifted(route(ids[0], alone.document)), original))
    // With its layers, beside the originals and into an empty document: attached to the copies.
    let (together, copies) = try pasted(["a", "b", "c", "wall"], e.document)
    let copy = copies.last!
    #expect(together.document.node(copy)?.connector?.start.attachment == .smart(copies[0]))
    #expect(same(shifted(route(copy, together.document)), original))
    #expect(same(route("c", together.document), original))
    let (elsewhere, others) = try pasted(["a", "b", "c", "wall"], DesignDocument())
    #expect(same(shifted(route(others.last!, elsewhere.document)), original))
}

@Test func labelsAndJumpsAreWorkedOut() throws {
    var upright = line("v", nil, nil, .straight)
    upright.connector?.start.point = Point(x: 50, y: -100)
    upright.connector?.end.point = Point(x: 50, y: 100)
    var across = line("h", nil, nil, .straight)
    across.connector?.start.point = Point(x: 0, y: 0)
    across.connector?.end.point = Point(x: 100, y: 0)
    across.connector?.labels = [ConnectorLabel(text: "ab", position: 0.25, placement: .left)]
    var e = editor([upright, across])
    #expect(e.document.node("h")?.connector?.geometry.jumps == [])
    e.applyLive { $0.connectorJumps = .arc }
    let h = e.document.node("h")!.connector!
    #expect(h.geometry.jumps == points((50, 0)) && h.geometry.jump == .arc)
    #expect(e.document.node("v")?.connector?.geometry.jumps == [])
    let frame = h.geometry.labelFrames[0]
    #expect(frame.midX == 25 && frame.maxY < 0)
    e.applyLive { try? $0.update("h") { $0.connector?.jump = ConnectorJump.none } }
    #expect(e.document.node("h")?.connector?.geometry.jumps == [])
}

@Test func agentAttachmentsAreChecked() throws {
    let nodes = [rect("a", 0, 0), line("c", .smart("a"), nil), line("d", .line("c", 0.5), nil)]
    try DesignDocument(nodes: nodes).checkConnectors(["c", "d"])
    func message(_ c: DesignNode) -> String? {
        do { try DesignDocument(nodes: [nodes[0], c, nodes[2]]).checkConnectors(["c"]); return nil } catch { return error.localizedDescription }
    }
    #expect(message(line("c", .smart("zz"), nil)) == "Layer c: connector.start is attached to a layer that does not exist: zz")
    #expect(message(line("c", nil, .line("c", 0.5))) == "Layer c: connector.end cannot be attached to the connector itself")
    #expect(message(line("c", .line("a", 0.5), nil)) == "Layer c: connector.start takes position only when node is a connector; a is a rectangle")
    #expect(message(line("c", .smart("d"), nil)) == "Layer c: connector.start needs position, because d is a connector")
    #expect(message(line("c", .line("d", 0.5), nil)) == "Layer c: connectors cannot be attached to each other in a cycle")
}

// MARK: Path

@Test func placesAlongALine() {
    let path = points((0, 0), (10, 0), (10, 10))
    #expect(ConnectorPath.place(at: 0.75, on: path).point == Point(x: 10, y: 5))
    #expect(ConnectorPath.place(at: 2, on: path).point == Point(x: 10, y: 10))
    let near = ConnectorPath.nearest(Point(x: 13, y: 5), on: path)
    #expect(near.distance == 3 && near.position == 0.75 && near.segment == 1)
}

@Test func drawingRoundsCornersTrimsMarkersAndDoubles() {
    var c = DesignConnector(start: ConnectorEnd(), end: ConnectorEnd(marker: .hollowArrow, markerSize: 10))
    c.routing = .orthogonal
    c.geometry.route = points((0, 0), (50, 0), (50, 50))
    c.start.marker = .none
    var drawing = ConnectorPath.drawing(c, strokeWidth: 2)
    #expect(drawing.lines == [.move(Point(x: 0, y: 0)), .line(Point(x: 50, y: 0)), .line(Point(x: 50, y: 40))])
    #expect(drawing.markers.count == 1 && drawing.markers[0].filled == false && drawing.markers[0].elements[0] == .move(Point(x: 50, y: 50)))
    c.cornerRadius = 100
    c.end.marker = .none
    drawing = ConnectorPath.drawing(c, strokeWidth: 2)
    #expect(drawing.lines[1] == .line(Point(x: 25, y: 0)))
    if case .cubic(_, _, let to) = drawing.lines[2] { #expect(to == Point(x: 50, y: 25)) } else { Issue.record("no rounded corner") }
    c.cornerRadius = 0
    c.isDouble = true
    drawing = ConnectorPath.drawing(c, strokeWidth: 2)
    #expect(drawing.lines.filter { if case .move = $0 { return true } else { return false } }.count == 2)
    #expect(drawing.lines[0] == .move(Point(x: 0, y: -2)) && drawing.lines[1] == .line(Point(x: 52, y: -2)))
    c.isDouble = false
    c.geometry.jumps = points((25, 0))
    c.geometry.jump = .gap
    #expect(ConnectorPath.drawing(c, strokeWidth: 2).lines[1...2] == [.line(Point(x: 19, y: 0)), .move(Point(x: 31, y: 0))])
}

@Test func connectorsAreHitOnTheirLineAndLabels() throws {
    var c = line("c", .smart("a"), .smart("b"))
    c.connector?.labels = [ConnectorLabel(text: "name", placement: .left)]
    let document = editor([rect("a", 0, 0), rect("b", 300, 200), c]).document
    #expect(DesignHitTest.path(at: Point(x: 202, y: 120), in: document) == ["c"])
    #expect(DesignHitTest.path(at: Point(x: 150, y: 150), in: document) == [])
    let frame = document.node("c")!.connector!.geometry.labelFrames[0], origin = document.worldRect("c")!
    #expect(DesignHitTest.path(at: Point(x: origin.x + frame.midX, y: origin.y + frame.midY), in: document) == ["c"])
    #expect(document.node("c")!.paintBounds!.maxX >= frame.maxX)
}

@Test func reattachingAnEndNeedsNoClearing() throws {
    var node = line("c", .fixed("a", Point(x: 1, y: 0.5)), nil)
    node.connector?.end.side = .left
    try DesignJSON.apply(["connector": ["end": ["node": "b"], "start": ["node": "x", "position": 0.5]]], to: &node)
    #expect(node.connector?.end.attachment == .smart("b") && node.connector?.start.attachment == .line("x", 0.5))
    try DesignJSON.apply(["connector": ["start": ["node": NSNull()]]], to: &node)
    #expect(node.connector?.start.attachment == nil)
}

@Test func addedVariantsConnectTheirOwnLayers() throws {
    var main = DesignNode(id: "m", type: .frame, width: 400, height: 100)
    main.component = true
    main.variant = ["State": "One"]
    main.children = [rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))]
    var set = DesignNode(id: "s", type: .frame, width: 500, height: 200)
    set.componentSet = ["State"]
    set.children = [main]
    var e = editor([set])
    var added = ""
    try e.perform("Add Variant") { added = try ComponentVariants.addVariant(from: "m", in: &$0) }
    let copy = e.document.node(added)!
    #expect(copy.children[2].connector?.start.attachment == .smart(copy.children[0].id))
    // An instance switched to it keeps its own layers connected.
    var existing = e.document.allIDs()
    let instance = ComponentSync.makeInstance(of: e.document.node("m")!, existing: &existing)
    try e.perform("Insert") { try $0.insert(instance, parent: nil, index: nil) }
    let value = copy.variant!["State"]!
    try e.perform("Switch") { try ComponentVariants.switchInstances([instance.id], to: ["State": value], in: &$0) }
    let switched = e.document.node(instance.id)!
    #expect(switched.children[2].connector?.start.attachment == .smart(switched.children[0].id))
    #expect(switched.children[2].connector?.end.attachment == .smart(switched.children[1].id) && switched.children[2].overrides.isEmpty)
}

@Test func aStraightCopyKeepsItsPathBesideALayerInItsWay() throws {
    // Just far enough below the original, and in the way of the copy 10 points further down.
    let e = editor([rect("a", 0, 0), rect("wall", 150, 65, 100, 50), rect("b", 300, 0), line("c", .smart("a"), .smart("b"))])
    var target = DesignEditor(document: e.document, measure: fakeMeasure)
    let clip = try LayerClipboard(copying: ["c"], from: e.document)
    var ids: [String] = []
    try target.perform("Paste") { ids = try clip.paste(into: &$0, frame: nil, visible: nil, step: 1, related: []) }
    #expect(route(ids[0], target.document).allSatisfy { abs($0.y - 60) < 1e-6 })
}

@Test func linesGoAroundTheLayersOfGroups() {
    var group = DesignNode(id: "g", type: .group, x: 150, y: -50)
    group.children = [rect("g1", 0, 0, 100, 60), rect("g2", 0, 140, 100, 60)]
    // Between the group's layers, not around the group.
    #expect(route("c", editor([rect("a", 0, 0), group, rect("b", 300, 0), line("c", .smart("a"), .smart("b"))]).document) == points((100, 50), (300, 50)))
}

private func lane(_ id: String, _ x: Double, _ children: [DesignNode]) -> DesignNode {
    var node = DesignNode(id: id, type: .shape, x: x, y: 0, width: 200, height: 600)
    node.shape = DesignShape(kind: .swimlaneVertical)
    node.children = children
    return node
}

@Test func linesInAContainerGoAroundItsOtherLayers() {
    var frame = DesignNode(id: "f", type: .frame, x: 1000, y: 500, width: 600, height: 600)
    frame.children = [lane("l", 100, [rect("a", 50, 50), rect("b", 50, 250), rect("e", 50, 450), line("c", .smart("a"), .smart("e"))])]
    let path = route("c", editor([frame]).document)
    #expect(isOrthogonal(path) && path.first == Point(x: 1200, y: 650) && path.last == Point(x: 1200, y: 950))
    #expect(!ConnectorRouter.hits(path, [Rect(x: 1140.01, y: 740.01, width: 119.98, height: 119.98)]))
}

@Test func linesAcrossContainersGoAroundTheirLayersOnly() {
    func path(_ steps: [DesignNode]) -> [Point] {
        route("c", editor([lane("l1", 0, [rect("a", 50, 250)]), lane("l2", 200, steps), lane("l3", 400, [rect("b", 50, 250)]),
                           line("c", .smart("a"), .smart("b"))]).document)
    }
    // Straight through the lane between, unless one of its layers is in the way.
    #expect(path([rect("x", 50, 50)]) == points((150, 300), (450, 300)))
    let around = path([rect("x", 50, 250)])
    #expect(isOrthogonal(around) && around.first == Point(x: 150, y: 300) && around.last == Point(x: 450, y: 300))
    #expect(!ConnectorRouter.hits(around, [Rect(x: 240.01, y: 240.01, width: 119.98, height: 119.98)]))
    // Not around the whole lane.
    #expect(around.allSatisfy { $0.y > 0 && $0.y < 600 })
}

@Test func endsOnCurvesAndDuplicateWaypointsAreFinite() {
    var curve = line("c", .smart("a"), .smart("b"), .curved)
    curve.connector?.waypoints = points((200, 200), (200, 200))
    let document = editor([rect("a", 0, 0), rect("b", 300, 0), curve, line("d", nil, .line("c", 0.5))]).document
    #expect(route("c", document).count == 7)
    #expect(route("d", document).allSatisfy { $0.x.isFinite && $0.y.isFinite })
}

@Test func orthogonalCrossingsJumpWithAnArc() {
    var upright = line("v", nil, nil)
    upright.connector?.start.point = Point(x: 50, y: -100)
    upright.connector?.end.point = Point(x: 50, y: 100)
    var across = line("h", nil, nil)
    across.connector?.jump = .arc
    var e = editor([upright, across])
    let connector = e.document.node("h")!.connector!
    #expect(connector.geometry.jumps == points((50, 0)))
    #expect(ConnectorPath.drawing(connector, strokeWidth: 1).lines.contains { if case .cubic = $0 { return true } else { return false } })
    try? e.perform("Hide") { try $0.update("v") { $0.visible = false } }
    #expect(e.document.node("h")?.connector?.geometry.jumps == [])
}

@Test func anInstancesOwnBendsSurviveEditsOfTheMainComponent() throws {
    var main = DesignNode(id: "m", type: .frame, width: 400, height: 100)
    main.component = true
    main.children = [rect("a", 0, 0), rect("b", 300, 0), line("c", .smart("a"), .smart("b"), .straight)]
    var e = editor([main])
    var existing = e.document.allIDs()
    let instance = ComponentSync.makeInstance(of: e.document.node("m")!, existing: &existing)
    try e.perform("Insert") { try $0.insert(instance, parent: nil, index: nil) }
    let own = instance.children[2].id
    try e.perform("Bend") { try $0.update(own) { $0.connector?.waypoints = points((100, -40)) } }
    let bent = route(own, e.document)
    #expect(bent[1] == Point(x: 200, y: 10) && e.document.node(own)?.overrides == ["connector"])
    try e.perform("Edit Main") { try $0.update("a") { $0.opacity = 0.5 } }
    #expect(route(own, e.document) == bent)
    #expect(route(own, DesignEditor(document: try DesignDocument.decode(e.document.encoded()), measure: fakeMeasure).document) == bent)
}

@Test func connectorsAttachedToGroupsSettleInOneEdit() throws {
    var group = DesignNode(id: "g", type: .group)
    group.children = [rect("a", 0, 0), line("c", .smart("a"), .smart("far"))]
    var e = editor([group, rect("far", 400, 0), rect("x", 0, 400), line("d", .smart("x"), .smart("g")), line("own", nil, nil)])
    try e.perform("Move") { try $0.update("far") { $0.x = 900; $0.y = 300 } }
    let settled = e.document
    try e.perform("Nothing") { try $0.update("x") { $0.name = "x2" } }
    try e.perform("Nothing") { try $0.update("x") { $0.name = settled.node("x")!.name } }
    #expect(e.document == settled)
    // A connector cannot be attached to a group it is in.
    #expect(throws: DesignError("Layer c: connector.end cannot be attached to a group the connector is in: g")) {
        var document = e.document
        try document.update("c") { $0.connector?.end.attachment = .smart("g") }
        try document.checkConnectors(["c"])
    }
}

@Test func aCrowdOfObstaclesFallsBackToThePlainLine() {
    let crowd = (0..<400).map { rect("w\($0)", 150 + Double($0 % 20) * 37, Double($0 / 20) * 41 - 400, 25, 30) }
    let clock = ContinuousClock()
    var path: [Point] = []
    let time = clock.measure { path = route("c", editor([rect("a", 0, 0), rect("b", 1000, 100)] + crowd + [line("c", .smart("a"), .smart("b"))]).document) }
    #expect(path.first == Point(x: 100, y: 50) && path.last == Point(x: 1000, y: 150))
    #expect(time < .seconds(5))
}

@Test func farApartTargetsStillMakeAReadableFile() throws {
    let document = editor([rect("a", -900_000, 0), rect("b", 900_000, 0), line("c", .smart("a"), .smart("b"))]).document
    #expect(throws: Never.self) { try DesignDocument.decode(document.encoded()) }
}

@Test func playbackClicksPassBesideConnectors() {
    var frame = DesignNode(id: "f", type: .frame, width: 400, height: 400)
    var button = rect("button", 150, 150)
    button.interactions = [DesignInteraction(.back)]
    var diagonal = line("c", nil, nil, .straight)
    diagonal.connector?.end.point = Point(x: 400, y: 400)
    frame.children = [button, diagonal]
    let laidOut = editor([frame]).document.node("f")!
    #expect(Prototype.responder(in: laidOut, at: Point(x: 240, y: 160))?.id == "button")
    #expect(Prototype.hits(in: laidOut, at: Point(x: 200, y: 200)).last?.node.id == "c")
}

@Test func routesKeptBetweenEditsMatchRoutesWorkedOutAfresh() throws {
    var nodes = (0..<24).map { rect("n\($0)", Double($0 % 6) * 160, Double($0 / 6) * 150, 90, 70) }
    for number in 0..<30 { nodes.append(line("c\(number)", .smart("n\(number % 24)"), .smart("n\((number * 7 + 5) % 24)"))) }
    var e = editor(nodes)
    for step in 0..<40 {
        let id = "n\((step * 11) % 24)"
        e.applyLive { try? $0.update(id) { $0.x += Double(step % 7) * 13 - 30; $0.y += Double(step % 5) * 17 - 30 } }
        let fresh = editor(e.document.nodes).document
        #expect((0..<30).allSatisfy { route("c\($0)", fresh) == route("c\($0)", e.document) })
    }
}

// MARK: Overrides in instances (#293)

/// A main component whose connector `c` goes from layer `a` to a free end, and an instance of it.
private func instanceOfALooseEnd(_ routing: ConnectorRouting = .straight, attached: Bool = true) throws -> (editor: DesignEditor, instance: DesignNode, line: String) {
    var main = DesignNode(id: "m", type: .frame, width: 400, height: 200)
    main.component = true
    var loose = line("c", attached ? .smart("a") : nil, nil, routing)
    loose.x = 100; loose.y = 50
    loose.connector?.end.point = Point(x: 200, y: 0)
    main.children = [rect("a", 0, 0), loose]
    var e = editor([main])
    var existing = e.document.allIDs()
    let instance = ComponentSync.makeInstance(of: e.document.node("m")!, existing: &existing)
    try e.perform("Insert") { try $0.insert(instance, parent: nil, index: nil) }
    return (e, e.document.node(instance.id)!, instance.children[1].id)
}

private func reopened(_ document: DesignDocument) throws -> DesignDocument {
    DesignEditor(document: try DesignDocument.decode(document.encoded()), measure: fakeMeasure).document
}

@Test(arguments: [true, false]) func aConnectorMovedInAnInstanceStays(attached: Bool) throws {
    var (e, instance, own) = try instanceOfALooseEnd(attached: attached)
    try e.perform("Move") { try $0.update(own) { $0.y += 10 } }
    let moved = route(own, e.document)
    #expect(moved == points((100, attached ? 50 : 60), (300, 60)))
    #expect(e.document.node(own)?.overrides == ["connector"])
    try e.perform("Edit in Instance") { try $0.update(instance.children[0].id) { $0.opacity = 0.5 } }
    #expect(route(own, e.document) == moved)
    try e.perform("Edit Main") { try $0.update("a") { $0.name = "A" } }
    #expect(route(own, e.document) == moved)
    #expect(route(own, try reopened(e.document)) == moved)
    // Back where the main component has it, it follows again.
    try e.perform("Move Back") { try $0.update(own) { $0.connector?.end.point.y -= 10; if !attached { $0.connector?.start.point.y -= 10 } } }
    #expect(e.document.node(own)?.overrides == [])
}

@Test func draggingAConnectorInAnInstanceOverridesItOnly() throws {
    // As the canvas moves it: from where the drag began, also when the pointer rests.
    var (e, _, own) = try instanceOfALooseEnd()
    let start = e.document.node(own)!
    e.beginGesture("Move Layers")
    for y in [4.0, 10, 10, 10] { e.applyLive { try? $0.update(own) { $0 = start; $0.y += y } } }
    e.endGesture()
    #expect(route(own, e.document) == points((100, 50), (300, 60)))
    #expect(e.document.node(own)?.overrides == ["connector"])
    // Dragged back where the main component has it, it follows the main component again.
    let moved = e.document.node(own)!
    e.beginGesture("Move Layers")
    for y in [-4.0, -10, -10, -10] { e.applyLive { try? $0.update(own) { $0 = moved; $0.y += y } } }
    e.endGesture()
    #expect(route(own, e.document) == points((100, 50), (300, 50)))
    #expect(e.document.node(own)?.overrides == [])
}

@Test func draggingABendInAnInstanceOverridesTheConnectorOnly() throws {
    var (e, instance, own) = try instanceOfALooseEnd()
    let start = DesignIndex(e.document)
    e.beginGesture("Bend Connector")
    for y in [20.0, -40, -60, -60, -60] {
        let next = ConnectorEditing.applying(.segment(own, 0, 0.5), at: Point(x: 200, y: y), to: start, scale: 1, constrained: false, freely: false, newID: "n")
        e.applyLive { $0 = next }
    }
    e.endGesture()
    let bent = route(own, e.document)
    #expect(bent == points((100, 50), (200, -60), (300, 50)))
    #expect(e.document.node(own)?.overrides == ["connector"])
    try e.perform("Edit in Instance") { try $0.update(instance.children[0].id) { $0.opacity = 0.5 } }
    #expect(route(own, e.document) == bent)
}

@Test func resettingAConnectorPutsItBack() throws {
    var (e, instance, own) = try instanceOfALooseEnd(attached: false)
    try e.perform("Move") { try $0.update(own) { $0.y += 10; $0.connector?.waypoints = points((100, -40)) } }
    try e.perform("Reset") { document in
        let main = document.node("m")!, root = document.node(instance.id)!
        try document.update(own) { ComponentSync.resetOverrides(&$0, in: root, component: main, properties: ["connector"]) }
    }
    #expect(route(own, e.document) == points((100, 50), (300, 50)))
    #expect(e.document.node(own)?.overrides == [])
    // Its position follows its ends, so there is none to reset.
    try e.perform("Move") { try $0.update(own) { $0.y += 10 } }
    try e.perform("Reset") { document in
        let main = document.node("m")!, root = document.node(instance.id)!
        try document.update(own) { ComponentSync.resetOverrides(&$0, in: root, component: main, properties: ["y"]) }
    }
    #expect(route(own, e.document) == points((100, 60), (300, 60)))
}

@Test func switchingVariantsKeepsTheBendsAndFreeEndsOfAConnector() throws {
    func variant(_ id: String, _ value: String, _ y: Double) -> DesignNode {
        var main = DesignNode(id: id, type: .frame, y: y, width: 400, height: 200)
        main.component = true
        main.variant = ["State": value]
        var a = rect("\(id)a", 0, 0)
        a.name = "A"
        var loose = line("\(id)c", .smart("\(id)a"), nil, .straight)
        loose.name = "Line"
        loose.x = 100; loose.y = 50
        loose.connector?.end.point = Point(x: 200, y: value == "One" ? 0 : 60)
        main.children = [a, loose]
        return main
    }
    var set = DesignNode(id: "s", type: .frame, width: 500, height: 600)
    set.componentSet = ["State"]
    set.children = [variant("m", "One", 0), variant("n", "Two", 300)]
    var e = editor([set])
    var existing = e.document.allIDs()
    let instance = ComponentSync.makeInstance(of: e.document.node("m")!, existing: &existing)
    try e.perform("Insert") { try $0.insert(instance, parent: nil, index: nil) }
    let own = instance.children[1].id
    // Above the line, so the bend moves the connector's corner.
    try e.perform("Bend") { try $0.update(own) { $0.connector?.waypoints = points((100, -40)) } }
    let bent = route(own, e.document)
    #expect(bent == points((100, 50), (200, 10), (300, 50)))
    try e.perform("Switch") { try ComponentVariants.switchInstances([instance.id], to: ["State": "Two"], in: &$0) }
    #expect(route(own, e.document) == bent && e.document.node(own)?.overrides == ["connector"])
    #expect(route(own, try reopened(e.document)) == bent)
}

@Test func filesWithPositionOverridesOnConnectorsKeepTheirShape() throws {
    // As 0.0.6 saved them.
    var (e, _, own) = try instanceOfALooseEnd(attached: false)
    var saved = e.document
    try saved.update(own) { $0.y += 10; $0.overrides = ["y"] }
    var opened = try reopened(saved)
    #expect(route(own, opened) == points((100, 60), (300, 60)) && opened.node(own)?.overrides == ["connector"])
    // A line joined at both ends has nothing of its own in its position.
    try e.perform("Attach") { try $0.update("c") { $0.connector?.start.attachment = .smart("a"); $0.connector?.end.attachment = .fixed("a", Point(x: 0.5, y: 1)) } }
    saved = e.document
    try saved.update(own) { $0.overrides = ["x", "y", "width", "height"] }
    opened = try reopened(saved)
    #expect(opened.node(own)?.overrides == [])
}
