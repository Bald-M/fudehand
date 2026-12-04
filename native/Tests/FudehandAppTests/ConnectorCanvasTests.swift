import AppKit
import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

private func rect(_ id: String, _ x: Double, _ y: Double) -> DesignNode {
    var node = DesignNode(id: id, type: .rectangle, x: x, y: y)
    node.fill = .white
    return node
}

private func connector(_ id: String, _ start: ConnectorAttachment?, _ end: ConnectorAttachment?) -> DesignNode {
    var node = DesignNode(id: id, type: .connector)
    node.stroke = DesignStroke(color: .black, width: 4)
    node.connector = DesignConnector(start: ConnectorEnd(attachment: start), end: ConnectorEnd(point: Point(x: 100, y: 0), attachment: end, marker: .arrow))
    return node
}

private func document() -> DesignDocument { DesignDocument(nodes: [rect("a", 0, 0), rect("b", 400, 0), connector("c", .smart("a"), .smart("b"))]) }

private extension CanvasHarness {
    func press(_ x: Double, _ y: Double, clickCount: Int = 1) { send(.leftMouseDown, at: NSPoint(x: x, y: y), clicks: clickCount) }
    func drag(_ x: Double, _ y: Double) { send(.leftMouseDragged, at: NSPoint(x: x, y: y)) }
    func release(_ x: Double, _ y: Double) { send(.leftMouseUp, at: NSPoint(x: x, y: y)) }
    func move(_ x: Double, _ y: Double) { send(.mouseMoved, at: NSPoint(x: x, y: y)) }
}

@MainActor private func choose(_ item: NSMenuItem) { _ = (item.target as? NSObject)?.perform(item.action) }

@MainActor private func control(_ store: FudehandStore, _ command: ControlCommand) async throws -> [String: Any] {
    try #require(try await store.handleControl(command) as? [String: Any])
}

@Test @MainActor func drawingWithTheConnectorToolAttachesBothEnds() {
    let h = CanvasHarness(document: DesignDocument(nodes: [rect("a", 0, 0), rect("b", 400, 0)]))
    defer { h.dispose() }
    h.setTool(.connector)
    h.press(50, 150)
    h.drag(200, 160)
    h.drag(450, 150)
    h.release(450, 150)
    let id = h.store.selection.first ?? ""
    let made = h.store.editor.document.node(id)?.connector
    #expect(made?.start.attachment == .smart("a") && made?.end.attachment == .smart("b"))
    #expect(h.store.tool == .move && h.store.editor.undoName == "Create Connector")
    #expect(h.canvas.overlay.connectorHandleCount >= 3)
    h.store.undo()
    #expect(h.store.editor.document.nodes.count == 2 && !h.store.canUndo)
}

@Test @MainActor func hoveringALayerOffersItsConnectionPoints() {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.move(50, 150)
    #expect(h.canvas.connecting == "a" && h.canvas.overlay.connectionPointCount == 4)
    // They stay on the way out to one of them.
    h.move(106, 170)
    #expect(h.canvas.connecting == "a")
    if case .connectionPoint(let id, let anchor) = h.canvas.hitTarget(at: NSPoint(x: 112, y: 150)) {
        #expect(id == "a" && anchor == Point(x: 1, y: 0.5))
    } else { Issue.record("no connection point") }
    h.move(250, 400)
    #expect(h.canvas.connecting == nil && h.canvas.overlay.connectionPointCount == 0)
}

@Test @MainActor func aRotatedShapeKeepsItsPointsOnTheWayOutToThem() {
    // Turned upright, the 120 × 40 shape is drawn 40 pt above its rectangle, and its top point 12 pt above that.
    var shape = DesignNode(id: "s", type: .shape, x: 0, y: 200, width: 120, height: 40)
    shape.shape = DesignShape(kind: .process, rotation: 90)
    let h = CanvasHarness(document: DesignDocument(nodes: [shape]))
    defer { h.dispose() }
    for y in stride(from: 270.0, through: 248, by: -1) {
        h.move(60, y)
        #expect(h.canvas.connecting == "s", "at \(y)")
    }
    if case .connectionPoint(let id, let anchor) = h.canvas.hitTarget(at: NSPoint(x: 60, y: 248)) {
        #expect(id == "s" && abs(anchor.y + 1) < 0.001)
    } else { Issue.record("no connection point") }
}

@Test @MainActor func hoveringAStepOfALaneInAFrameOffersItsConnectionPoints() {
    var lane = DesignNode(id: "lane", type: .shape, width: 300, height: 400)
    lane.shape = DesignShape(kind: .swimlaneVertical)
    lane.children = [rect("step", 100, 100), rect("next", 100, 208)]
    var frame = DesignNode(id: "f", type: .frame, width: 600, height: 400)
    frame.children = [lane]
    let h = CanvasHarness(document: DesignDocument(nodes: [frame]))
    defer { h.dispose() }
    h.move(150, 250)
    // The hover outline follows the click rule; the connection points follow where a connector would attach.
    #expect(h.canvas.hover == "lane" && h.canvas.connecting == "step" && h.canvas.overlay.connectionPointCount == 4)
    h.move(212, 250)
    #expect(h.canvas.hitTarget(at: NSPoint(x: 212, y: 250)) == .connectionPoint("step", Point(x: 1, y: 0.5)))
    // A step just below is hit itself, not covered by the bottom connection point above it.
    #expect(h.canvas.hitTarget(at: NSPoint(x: 150, y: 310)) == .node("lane"))
    h.move(150, 310)
    #expect(h.canvas.connecting == "next")
    h.move(150, 480)
    #expect(h.canvas.connecting == "lane")
}

@Test @MainActor func escapeCancelsDrawing() throws {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    let before = h.store.editor.document
    h.setTool(.connector)
    h.press(250, 300)
    h.drag(300, 350)
    #expect(h.store.editor.document.nodes.count == 4)
    try h.key(53)
    #expect(h.store.editor.document == before && !h.store.canUndo)
    h.release(300, 350)
    #expect(h.store.editor.document == before)
}

@Test @MainActor func anAgentEditDuringADragDoesNotStopIt() throws {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.store.setSelection(["c"])
    h.press(400, 150)
    h.drag(350, 300)
    try h.store.perform("Agent: Update Layer") { try $0.update("a") { $0.name = "Renamed" } }
    h.drag(300, 320)
    h.release(300, 320)
    #expect(h.store.editor.document.node("a")?.name == "Renamed")
    let connector = h.store.editor.document.node("c")!.connector!
    #expect(connector.end.attachment == nil)
    #expect(connector.start.attachment == .smart("a"))
}

@Test @MainActor func escapeAfterAnAgentEditLeavesNoHalfDrawnConnector() throws {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.setTool(.connector)
    h.press(250, 300)
    h.drag(300, 350)
    try h.store.perform("Agent: Update Layer") { try $0.update("a") { $0.name = "Renamed" } }
    h.drag(310, 360)
    try h.key(53)
    #expect(h.store.editor.document.nodes.count == 3 && h.store.editor.document.node("a")?.name == "Renamed")
}

@Test @MainActor func draggingAnAttachedLayerReroutesItsConnectorAndIsOneStep() {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.press(450, 150)
    h.drag(450, 250)
    h.drag(470, 350)
    #expect(h.canvas.document.node("c")?.connector?.geometry.route.count == 4)
    h.release(470, 350)
    h.store.undo()
    #expect(h.store.editor.document.node("c")?.connector?.geometry.route.count == 2 && !h.store.canUndo)
}

@Test @MainActor func droppingALayerOnAConnectorInsertsItInTheSameStep() {
    var start = document()
    start.nodes.append(rect("n", 200, 300))
    let h = CanvasHarness(document: start)
    defer { h.dispose() }
    h.press(250, 450)
    h.drag(250, 300)
    h.drag(250, 152)
    #expect(h.canvas.insertTarget?.connector == "c")
    h.release(250, 152)
    let connectors = h.store.editor.document.nodes.compactMap(\.connector)
    #expect(connectors.count == 2 && connectors.filter { $0.attached(to: "n") }.count == 2)
    h.store.undo()
    #expect(h.store.editor.document.nodes.count == 4 && !h.store.canUndo)
}

@Test @MainActor func doubleClickingAConnectorAddsALabelAndItsMenuResetsIt() throws {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.store.setSelection(["c"])
    h.press(200, 150, clickCount: 2)
    h.release(200, 150)
    #expect(h.store.editor.document.node("c")?.connector?.labels.count == 1)
    h.store.updateConnector("c", "Bend") { $0.waypoints = [Point(x: 50, y: 80)] }
    let menu = h.store.canvasConnectorMenu("c", waypoint: 0, at: Point(x: 0, y: 0))
    #expect(menu.items.map(\.title) == ["Delete Bend", "Add Label", "Swap Ends", "Reset Line"])
    choose(menu.items[0])
    #expect(h.store.editor.document.node("c")?.connector?.waypoints == [])
    h.store.undo()
    choose(menu.items[3])
    #expect(h.store.editor.document.node("c")?.connector?.waypoints == [])
    choose(menu.items[2])
    #expect(h.store.editor.document.node("c")?.connector?.start.marker == .arrow)
}

@Test @MainActor func agentsCreateChangeAndSplitConnectors() async throws {
    let store = FudehandStore(defaults: UserDefaults(suiteName: "fudehand-tests-\(UUID().uuidString)")!)
    store.replace(DesignDocument(nodes: [rect("a", 0, 0), rect("b", 400, 0), rect("n", 200, 0)]), url: nil)
    let defaults = try await control(store, .setConnectorDefaults(style: JSONObject(["routing": "straight", "startMarker": "circle"]), jumps: .gap))
    #expect((defaults["previous"] as? [String: Any])?["connectorJumps"] as? String == "none" && defaults["connectorJumps"] as? String == "gap")
    #expect(store.editor.undoName == "Agent: Change Connector Defaults")
    let created = try await control(store, .createNode(parent: nil, index: nil, node: JSONObject(
        ["id": "c", "type": "connector", "connector": ["start": ["node": "a"], "end": ["node": "b"]] as [String: Any]])))
    let node = try #require(created["node"] as? [String: Any]), made = try #require(node["connector"] as? [String: Any])
    #expect(made["routing"] as? String == "straight" && (made["start"] as? [String: Any])?["marker"] as? String == "circle")
    #expect((made["route"] as? [Any])?.count == 2 && node["width"] as? Double == 300)
    await #expect(throws: DesignError("Layer c: connector.end is attached to a layer that does not exist: zz")) {
        _ = try await store.handleControl(.updateNode("c", changes: JSONObject(["connector": ["end": ["node": "zz"]]])))
    }
    _ = try await control(store, .updateNode("c", changes: JSONObject(["connector": ["routing": "curved", "labels": [["text": "1:n"]]] as [String: Any]])))
    #expect(store.editor.document.node("c")?.connector?.labels.count == 1)
    let split = try await control(store, .splitConnector("c", node: "n"))
    #expect((split["ids"] as? [String])?.count == 2 && store.editor.undoName == "Agent: Split Connector")
    let document = try await control(store, .getDocument)
    #expect(document["connectorJumps"] as? String == "gap" && document["version"] as? Int == DesignDocument.formatVersion)
}

@Test @MainActor func theContextMenuOpensOnAConnectorOnly() throws {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    func menu(_ x: Double, _ y: Double) -> NSMenu? {
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: h.canvas.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0,
                                       windowNumber: h.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        return h.canvas.menu(for: event)
    }
    #expect(menu(50, 150) == nil)
    #expect(menu(200, 150)?.items.count == 3 && h.store.selection == ["c"])
}

@Test @MainActor func smartAndFixedEndsSwitchInPlace() {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.store.setConnectorEnd("c", .end, fixed: true)
    #expect(h.store.editor.document.node("c")?.connector?.end.attachment == .fixed("b", Point(x: 0, y: 0.5)))
    h.store.setConnectorEnd("c", .end, fixed: false)
    #expect(h.store.editor.document.node("c")?.connector?.end.attachment == .smart("b"))
}

@Test @MainActor func aSmartEndOnARotatedShapeStaysOnItsOutlineWhenFixed() throws {
    // Turned upright, the 120 × 40 shape reaches 40 pt above its rectangle, where the smart end meets it.
    var shape = DesignNode(id: "s", type: .shape, x: 0, y: 200, width: 120, height: 40)
    shape.shape = DesignShape(kind: .process, rotation: 90)
    var line = connector("c", nil, .smart("s"))
    line.connector?.start = ConnectorEnd(point: Point(x: 60, y: 0))
    line.connector?.routing = .straight
    let h = CanvasHarness(document: DesignDocument(nodes: [shape, line]))
    defer { h.dispose() }
    func end() throws -> Point {
        let rect = try #require(h.store.editor.document.worldRect("c")), route = try #require(h.store.editor.document.node("c")?.connector?.geometry.route)
        return Point(x: rect.x + route[route.count - 1].x, y: rect.y + route[route.count - 1].y)
    }
    let before = try end()
    #expect(abs(before.x - 60) < 0.001 && abs(before.y - 160) < 0.001)
    h.store.setConnectorEnd("c", .end, fixed: true)
    let after = try end()
    #expect(abs(after.x - before.x) < 0.001 && abs(after.y - before.y) < 0.001)
}

@Test @MainActor func snapshotsDrawConnectors() throws {
    var frame = DesignNode(id: "f", type: .frame, width: 500, height: 100)
    frame.fill = .white
    frame.children = document().nodes
    let laidOut = DesignEditor(document: DesignDocument(nodes: [frame]), measure: TextMetrics.measure).document
    let image = try DesignRenderer.image(of: laidOut.node("f")!, in: CGRect(x: 0, y: 0, width: 500, height: 100), scale: 1)
    let data = try #require(image.dataProvider?.data as Data?)
    func dark(_ x: Int, _ y: Int) -> Bool { data[y * image.bytesPerRow + x * 4] < 100 }
    #expect(dark(250, 50) && dark(250, 49) && !dark(250, 40))
    // The arrowhead is wider than the line.
    #expect(dark(392, 47) && !dark(300, 46))
}

@Test @MainActor func updatingALabelRedrawsItAndMovingKeepsTheDrawing() {
    let renderer = DesignRenderer()
    var document = document()
    document.nodes[2].connector?.labels = [ConnectorLabel(text: "one")]
    var e = DesignEditor(document: document, measure: TextMetrics.measure)
    renderer.sync(e.document.nodes)
    let layer = renderer.contentLayer(for: "c") as? ConnectorLayer
    #expect(layer?.parts.count == 4 && layer?.sublayers?.count == 4)
    try? e.perform("Change") { try $0.update("c") { $0.connector?.labels = [] } }
    renderer.sync(e.document.nodes)
    #expect(layer?.sublayers?.count == 3)
}

@Test @MainActor func draggingAPartlyAttachedConnectorFollowsThePointer() {
    var start = document()
    start.nodes[2].connector?.end.attachment = nil
    start.nodes[2].connector?.end.point = Point(x: 300, y: 300)
    let h = CanvasHarness(document: start)
    defer { h.dispose() }
    func end() -> Point {
        let rect = h.store.editor.document.worldRect("c")!, point = h.store.editor.document.node("c")!.connector!.end.point
        return Point(x: rect.x + point.x, y: rect.y + point.y)
    }
    let before = end()
    h.store.setSelection(["c"])
    h.store.canvasBeginGesture("Move Layers")
    let origin = h.store.editor.document.worldRect("c")!
    for step in 1...5 { h.store.canvasMove(["c": Point(x: origin.x + Double(step) * 10, y: origin.y + Double(step) * 10)]) }
    h.store.canvasEndGesture()
    #expect(abs(end().x - before.x - 50) < 1e-6 && abs(end().y - before.y - 50) < 1e-6)
}

@Test @MainActor func connectionPointsLeaveLabelsAndNeighborsAlone() {
    var start = document()
    start.nodes[1].x = 110
    var screen = DesignNode(id: "screen", type: .frame, name: "Screen", x: 0, y: 300, width: 60, height: 200)
    screen.fill = .white
    start.nodes.append(screen)
    let h = CanvasHarness(document: start)
    defer { h.dispose() }
    h.move(50, 150)
    #expect(h.canvas.connecting == "a")
    #expect(h.canvas.hitTarget(at: NSPoint(x: 115, y: 154)) == .node("b"))
    h.move(30, 500)
    #expect(h.canvas.hitTarget(at: NSPoint(x: 30, y: 388)) == .label("screen"))
}

@Test @MainActor func doubleClickingTheMiddleHandleAddsALabel() {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    h.click(NSPoint(x: 250, y: 150))
    h.click(NSPoint(x: 250, y: 150), clicks: 2)
    #expect(h.store.editor.document.node("c")?.connector?.labels.count == 1)
}
