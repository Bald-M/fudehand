import Foundation
import Testing
@testable import FudehandCore

private func rect(_ id: String, _ x: Double, _ y: Double, _ width: Double = 100, _ height: Double = 100) -> DesignNode {
    DesignNode(id: id, type: .rectangle, x: x, y: y, width: width, height: height)
}

private func connected(_ routing: ConnectorRouting = .straight, _ extra: [DesignNode] = []) -> DesignEditor {
    var node = DesignNode(id: "c", type: .connector)
    node.stroke = DesignStroke(color: .black, width: 1)
    node.connector = DesignConnector(start: ConnectorEnd(attachment: .smart("a")), end: ConnectorEnd(attachment: .smart("b")))
    node.connector?.routing = routing
    return DesignEditor(document: DesignDocument(nodes: [rect("a", 0, 0), rect("b", 400, 0)] + extra + [node]), measure: fakeMeasure)
}

/// Runs a whole drag: each point is applied from the start, as the store does.
private func drag(_ e: inout DesignEditor, _ drag: ConnectorDrag, _ points: [Point], constrained: Bool = false, freely: Bool = false) {
    let start = DesignIndex(e.document)
    e.beginGesture(drag.stepName)
    for point in points {
        e.applyLive { $0 = ConnectorEditing.applying(drag, at: point, to: start, scale: 1, constrained: constrained, freely: freely, newID: "new") }
    }
    e.applyLive { ConnectorEditing.tidy(drag.connector ?? "new", in: &$0, tolerance: 4) }
    e.endGesture()
}

private func route(_ id: String, _ document: DesignDocument) -> [Point] {
    let rect = document.worldRect(id)!
    return document.node(id)!.connector!.geometry.route.map { Point(x: rect.x + $0.x, y: rect.y + $0.y) }
}

@Test func drawingFromAConnectionPointIsOneStep() {
    var document = DesignDocument(nodes: [rect("a", 0, 0), rect("b", 400, 0)])
    document.connectorStyle.routing = .curved
    document.connectorStyle.stroke.width = 5
    var e = DesignEditor(document: document, measure: fakeMeasure)
    drag(&e, .connect("a", anchor: Point(x: 1, y: 0.5)), [Point(x: 200, y: 30), Point(x: 300, y: 40), Point(x: 450, y: 60)])
    let connector = e.document.node("new")?.connector
    #expect(connector?.start.attachment == .fixed("a", Point(x: 1, y: 0.5)) && connector?.end.attachment == .smart("b"))
    #expect(connector?.end.marker == .arrow && connector?.routing == .curved && e.document.node("new")?.stroke?.width == 5)
    #expect(e.undoName == "Create Connector" && e.undo() && e.document.nodes.count == 2 && !e.canUndo)
}

@Test func dropsAttachByWhereTheyLand() {
    var top = DesignNode(id: "screen", type: .frame, x: 1000, y: 0, width: 400, height: 400)
    top.children = [rect("in1", 20, 20), rect("in2", 250, 250)]
    let index = DesignIndex(connected(.straight, [top]).document)
    func drop(_ x: Double, _ y: Double, other: Point? = nil, ignoring: String? = nil) -> ConnectorAttachment? {
        ConnectorEditing.drop(at: Point(x: x, y: y), in: index, scale: 1, ignoring: ignoring, other: other)
    }
    #expect(drop(40, 60) == .smart("a"))
    #expect(drop(96, 52) == .fixed("a", Point(x: 1, y: 0.5)))
    #expect(drop(20, 2) == .fixed("a", Point(x: 0.2, y: 0)))
    #expect(drop(250, 50) == .line("c", 0.5))
    #expect(drop(250, 50, ignoring: "c") == nil)
    #expect(drop(600, 600) == nil)
    // Inside a frame that holds the other end, only layers in it and its edges are targets.
    #expect(drop(1200, 200, other: Point(x: 1050, y: 60)) == nil)
    #expect(drop(1200, 200) == .smart("screen"))
    #expect(drop(1300, 300, other: Point(x: 1050, y: 60)) == .smart("in2"))
}

private func lane(_ id: String, _ x: Double, _ y: Double, _ children: [DesignNode]) -> DesignNode {
    var node = DesignNode(id: id, type: .shape, x: x, y: y, width: 300, height: 600)
    node.shape = DesignShape(kind: .swimlaneVertical)
    node.children = children
    return node
}

/// Two lanes side by side, at (100, 0) on the canvas: s1 and s2 in the first, s3 in the second.
private func lanes(inFrame: Bool) -> DesignIndex {
    let offset = inFrame ? 0.0 : 100
    let lanes = [lane("l1", offset, 0, [rect("s1", 100, 100), rect("s2", 100, 350)]), lane("l2", offset + 300, 0, [rect("s3", 100, 100)])]
    guard inFrame else { return DesignIndex(DesignDocument(nodes: lanes)) }
    var frame = DesignNode(id: "f", type: .frame, x: 100, y: 0, width: 600, height: 600)
    frame.children = lanes
    return DesignIndex(DesignDocument(nodes: [frame]))
}

@Test(arguments: [true, false])
func dropsOnAStepInALaneAttachToTheStep(inFrame: Bool) {
    let index = lanes(inFrame: inFrame)
    func drop(_ x: Double, _ y: Double, other: Point? = nil) -> ConnectorAttachment? {
        ConnectorEditing.drop(at: Point(x: x, y: y), in: index, scale: 1, ignoring: nil, other: other)
    }
    let s1 = Point(x: 250, y: 150)
    #expect(drop(550, 150, other: s1) == .smart("s3"))
    #expect(drop(250, 400, other: s1) == .smart("s2"))
    #expect(drop(502, 152, other: s1) == .fixed("s3", Point(x: 0, y: 0.5)))
    #expect(drop(220, 352, other: s1) == .fixed("s2", Point(x: 0.2, y: 0)))
    // Empty space in a lane: free in the lane that holds the other end, otherwise the lane, as with a frame.
    #expect(drop(250, 270, other: s1) == nil)
    #expect(drop(550, 400, other: s1) == .smart("l2"))
    #expect(drop(402, 300) == .fixed("l2", Point(x: 0, y: 0.5)))
}

@Test func dropsDescendThroughNestedContainersOnly() {
    var group = DesignNode(id: "g", type: .group, x: 100, y: 100, width: 100, height: 100)
    group.children = [rect("in", 0, 0)]
    var frame = DesignNode(id: "f", type: .frame, width: 600, height: 600)
    frame.children = [lane("pool", 0, 0, [lane("l", 0, 0, [rect("s", 100, 300), group])])]
    let index = DesignIndex(DesignDocument(nodes: [frame]))
    #expect(ConnectorEditing.drop(at: Point(x: 150, y: 350), in: index, scale: 1, ignoring: nil, other: nil) == .smart("s"))
    #expect(ConnectorEditing.drop(at: Point(x: 150, y: 150), in: index, scale: 1, ignoring: nil, other: nil) == .smart("g"))
}

@Test func drawingBetweenStepsOfLanesInAFrameJoinsThem() {
    var e = DesignEditor(document: lanes(inFrame: true).document, measure: fakeMeasure)
    drag(&e, .draw(at: Point(x: 250, y: 150)), [Point(x: 550, y: 150)])
    let connector = e.document.node("new")?.connector
    #expect(connector?.start.attachment == .smart("s1") && connector?.end.attachment == .smart("s3"))
    #expect(e.document.parentID(of: "new") == .some("f"))
}

@Test func newConnectorsGoIntoTheFrameOfBothEnds() {
    var f = DesignNode(id: "f", type: .frame, x: 100, y: 100, width: 600, height: 400)
    f.children = [rect("p", 50, 50), rect("q", 400, 50)]
    var e = DesignEditor(document: DesignDocument(nodes: [f, rect("out", 900, 100)]), measure: fakeMeasure)
    drag(&e, .draw(at: Point(x: 200, y: 200)), [Point(x: 550, y: 200)])
    #expect(e.document.parentID(of: "new") == .some("f"))
    #expect(route("new", e.document).first == Point(x: 250, y: 200))
    e.undo()
    drag(&e, .draw(at: Point(x: 200, y: 200)), [Point(x: 950, y: 150)])
    #expect(e.document.parentID(of: "new") == .some(nil))
}

@Test func shiftHoldsFreeEndsToAnglesAndControlKeepsThemFree() {
    var e = connected()
    drag(&e, .end("c", .end), [Point(x: 300, y: 70)], constrained: true)
    #expect(e.document.node("c")?.connector?.end.attachment == nil)
    let path = route("c", e.document), d = path[1] - path[0]
    #expect(abs(d.y) < 1e-6 || abs(abs(d.x) - abs(d.y)) < 1e-6)
    drag(&e, .end("c", .end), [Point(x: 450, y: 50)], freely: true)
    #expect(e.document.node("c")?.connector?.end.attachment == nil)
    drag(&e, .end("c", .end), [Point(x: 450, y: 50)])
    #expect(e.document.node("c")?.connector?.end.attachment == .smart("b"))
}

@Test func cancellingPutsEverythingBack() {
    var e = connected()
    let before = e.document
    e.beginGesture("Reconnect")
    e.applyLive { $0 = ConnectorEditing.applying(.end("c", .end), at: Point(x: 9, y: 900), to: DesignIndex(before), scale: 1, constrained: false, freely: false, newID: "") }
    #expect(e.document != before)
    e.cancelGesture()
    #expect(e.document == before && !e.canUndo)
    e.applyLive { try? $0.update("b") { $0.x = 500 } }
    #expect(route("c", e.document).last?.x == 500)
}

@Test func bendsAreAddedMovedAndDroppedOnStraightLines() {
    var e = connected()
    drag(&e, .segment("c", 0, 0.5), [Point(x: 250, y: 100), Point(x: 250, y: 200)])
    #expect(route("c", e.document) == [Point(x: 100, y: 50), Point(x: 250, y: 200), Point(x: 400, y: 50)])
    drag(&e, .segment("c", 1, 0.5), [Point(x: 350, y: 180)])
    #expect(e.document.node("c")?.connector?.waypoints.count == 2)
    drag(&e, .waypoint("c", 1), [Point(x: 325, y: 126)])
    // Back on the line between its neighbors, within the tolerance: the bend is gone.
    #expect(e.document.node("c")?.connector?.waypoints.count == 1)
    #expect(e.undo() && e.document.node("c")?.connector?.waypoints.count == 2)
}

@Test func orthogonalSegmentsMoveSideways() {
    var e = connected(.orthogonal)
    try? e.perform("Move") { try $0.update("b") { $0.y = 200 } }
    #expect(route("c", e.document) == [Point(x: 100, y: 50), Point(x: 250, y: 50), Point(x: 250, y: 250), Point(x: 400, y: 250)])
    drag(&e, .segment("c", 1, 0.5), [Point(x: 310, y: 170)])
    #expect(route("c", e.document) == [Point(x: 100, y: 50), Point(x: 310, y: 50), Point(x: 310, y: 250), Point(x: 400, y: 250)])
    drag(&e, .segment("c", 0, 0.5), [Point(x: 200, y: 20)])
    let path = route("c", e.document)
    #expect(path.first == Point(x: 100, y: 50) && path.contains(Point(x: 310, y: 20)))
    #expect(zip(path, path.dropFirst()).allSatisfy { $0.x == $1.x || $0.y == $1.y })
}

@Test(arguments: ConnectorRouting.allCases)
func handlesNeverOverlap(_ routing: ConnectorRouting) {
    var e = connected(routing)
    for scale in [0.1, 0.5, 1, 4] {
        let handles = ConnectorEditing.handles(of: "c", in: DesignIndex(e.document), scale: scale)
        #expect(handles.prefix(2).map(\.kind) == [.end(.start), .end(.end)])
        for (i, a) in handles.enumerated() { for b in handles[(i + 1)...] {
            #expect(hypot(a.point.x - b.point.x, a.point.y - b.point.y) * scale >= ConnectorEditing.handleSpacing)
        } }
    }
    drag(&e, .segment("c", 0, 0.5), [Point(x: 260, y: 180)])
    let handles = ConnectorEditing.handles(of: "c", in: DesignIndex(e.document), scale: 1)
    #expect(handles.contains { if case .waypoint = $0.kind { return true } else { return false } })
    for (i, a) in handles.enumerated() { for b in handles[(i + 1)...] {
        #expect(hypot(a.point.x - b.point.x, a.point.y - b.point.y) >= ConnectorEditing.handleSpacing)
    } }
    if routing != .orthogonal { #expect(handles.contains { $0.kind == .segment(0, 0.25) }) }
}

@Test func labelsMoveAlongTheLine() {
    var e = connected()
    try? e.perform("Label") { try $0.update("c") { $0.connector?.labels = [ConnectorLabel(text: "x")] } }
    drag(&e, .label("c", 0), [Point(x: 175, y: 90)])
    #expect(e.document.node("c")?.connector?.labels[0].position == 0.25)
}

@Test func insertingALayerSplitsTheLine() throws {
    var e = connected(.straight, [rect("n", 225, 25, 50, 50), rect("x", 100, 300)])
    try e.perform("Label") { document in
        try document.update("c") { $0.connector?.labels = [ConnectorLabel(text: "one", position: 0.25), ConnectorLabel(text: "two", position: 0.75)] }
        var branch = DesignNode(id: "d", type: .connector)
        branch.connector = DesignConnector(start: ConnectorEnd(attachment: .smart("x")), end: ConnectorEnd(attachment: .line("c", 0.75)))
        try document.insert(branch, parent: nil, index: nil)
    }
    #expect(ConnectorEditing.insertTarget(for: "n", at: e.document.worldRect("n")!, in: DesignIndex(e.document), scale: 1) == "c")
    #expect(ConnectorEditing.insertTarget(for: "a", at: e.document.worldRect("n")!, in: DesignIndex(e.document), scale: 1) == nil)
    var second = ""
    try e.perform("Insert") { second = try ConnectorEditing.insert("n", into: "c", of: &$0) }
    let first = e.document.node("c")!.connector!, other = e.document.node(second)!.connector!
    #expect(first.start.attachment == .smart("a") && first.end.attachment == .smart("n"))
    #expect(other.start.attachment == .smart("n") && other.end.attachment == .smart("b"))
    #expect(first.labels.map(\.text) == ["one"] && first.labels[0].position == 0.5 && other.labels.map(\.position) == [0.5])
    #expect(e.document.node("d")?.connector?.end.attachment == .line(second, 0.5))
    #expect(route("c", e.document) == [Point(x: 100, y: 50), Point(x: 225, y: 50)])
    #expect(e.undo() && e.document.node(second) == nil)
    var document = e.document
    #expect(throws: DesignError("Layer c is already attached to layer a")) { try ConnectorEditing.insert("a", into: "c", of: &document) }
    #expect(throws: DesignError("Layer a is a rectangle, not a connector")) { try ConnectorEditing.insert("n", into: "a", of: &document) }
    #expect(throws: DesignError("Layer d is a connector; only other layers can be inserted into a connector")) { try ConnectorEditing.insert("d", into: "c", of: &document) }
}

@Test func aLineBelowALockedOrHiddenLayerIsNoInsertTarget() throws {
    var group = DesignNode(id: "g", type: .group, width: 500, height: 100)
    group.children = connected().document.nodes
    var frame = DesignNode(id: "f", type: .frame, width: 500, height: 100)
    frame.children = [group]
    var e = DesignEditor(document: DesignDocument(nodes: [frame, rect("n", 225, 25, 50, 50)]), measure: fakeMeasure)
    func target() -> String? { ConnectorEditing.insertTarget(for: "n", at: e.document.worldRect("n")!, in: DesignIndex(e.document), scale: 1) }
    #expect(target() == "c")
    for id in ["f", "g", "c"] {
        try e.perform("Lock") { try $0.update(id) { $0.locked = true } }
        #expect(target() == nil, "\(id) is locked")
        #expect(e.undo() && target() == "c")
        try e.perform("Hide") { try $0.update(id) { $0.visible = false } }
        #expect(target() == nil, "\(id) is hidden")
        #expect(e.undo() && target() == "c")
    }
}

@Test func smallLayersAndConnectorsShowNoConnectionPoints() {
    let index = DesignIndex(connected().document)
    #expect(ConnectorEditing.connectionPoints(of: "a", in: index, scale: 1).map(\.point).contains(Point(x: 112, y: 50)))
    #expect(ConnectorEditing.connectionPoints(of: "a", in: index, scale: 0.2).isEmpty)
    #expect(ConnectorEditing.connectionPoints(of: "c", in: index, scale: 1).isEmpty)
}
