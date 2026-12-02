import AppKit
import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

@MainActor private func makeStore() -> FudehandStore {
    FudehandStore(defaults: UserDefaults(suiteName: "fudehand-tests-\(UUID().uuidString)")!)
}

@MainActor private func control(_ store: FudehandStore, _ command: ControlCommand) async throws -> [String: Any] {
    try #require(try await store.handleControl(command) as? [String: Any])
}

private func shape(_ kind: ShapeKind, width: Double = 100, height: Double = 100, rotation: Double = 0) -> DesignNode {
    var node = DesignNode(id: "s", type: .shape, x: 50, y: 50, width: width, height: height)
    node.shape = DesignShape(kind: kind, rotation: rotation)
    node.fill = DesignColor(r: 1, g: 0, b: 0)
    return node
}

/// The shape on a white 200 × 200 stage.
@MainActor private func snapshot(_ node: DesignNode) throws -> NSBitmapImageRep {
    var frame = DesignNode(id: "f", type: .frame, width: 200, height: 200)
    frame.fill = .white
    frame.children = [node]
    return try #require(NSBitmapImageRep(data: try DesignRenderer.snapshotPNG(frame, scale: 1)))
}

private func pixel(_ image: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
    (0..<3).map { Int(image.bitmapData![y * image.bytesPerRow + x * image.samplesPerPixel + $0]) }
}

private let red = [255, 0, 0], white = [255, 255, 255]

@Suite @MainActor struct ShapeLayerTests {
    @Test func snapshotDrawsTheOutlineAtTheLayersSize() throws {
        let image = try snapshot(shape(.decision))
        #expect(pixel(image, 100, 100) == red && pixel(image, 55, 55) == white && pixel(image, 145, 145) == white)
        let wide = try snapshot(shape(.decision, width: 140, height: 40))
        #expect(pixel(wide, 120, 70) == red && pixel(wide, 55, 52) == white)
    }

    @Test func rotationTurnsTheDrawingAboutTheCenter() throws {
        let image = try snapshot(shape(.process, width: 100, height: 20, rotation: 90))
        // Centered on (100, 60): 20 wide and 100 tall.
        #expect(pixel(image, 100, 20) == red && pixel(image, 100, 100) == red && pixel(image, 60, 60) == white)
    }

    @Test func strokesAreDrawnInsideAndDashed() throws {
        var node = shape(.process)
        node.stroke = DesignStroke(color: .black, width: 10)
        let solid = try snapshot(node)
        #expect(pixel(solid, 55, 100) == [0, 0, 0] && pixel(solid, 65, 100) == red && pixel(solid, 45, 100) == white)
        node.stroke?.dash = [20, 20]
        let dashed = try snapshot(node)
        // The fill reaches the middle of the stroke, so it shows in the inner half of the gaps.
        let edge = (52..<148).map { pixel(dashed, $0, 57) }
        #expect(edge.contains([0, 0, 0]) && edge.contains(red))
    }

    @Test func textIsCenteredInTheShapeAboveItsFill() throws {
        var node = shape(.process)
        node.text = DesignText(content: "████", fontSize: 14, color: .black, align: .center, autoResize: .none)
        let image = try snapshot(node)
        var rows: [Int] = [], columns: [Int] = []
        for y in 50..<150 { for x in 50..<150 where pixel(image, x, y) == [0, 0, 0] { rows.append(y); columns.append(x) } }
        #expect(!rows.isEmpty)
        #expect(abs((rows.min()! + rows.max()!) / 2 - 100) <= 4 && abs((columns.min()! + columns.max()!) / 2 - 100) <= 4)
    }

    @Test func childrenAreDrawnAboveTheShape() throws {
        var node = shape(.rectangleContainer)
        var child = DesignNode(id: "c", type: .rectangle, x: 20, y: 40, width: 20, height: 20)
        child.fill = .black
        node.children = [child]
        #expect(pixel(try snapshot(node), 80, 100) == [0, 0, 0])
        let renderer = DesignRenderer()
        renderer.sync([node])
        let layer = try #require(renderer.layer(for: "s") as? ShapeLayer)
        #expect(layer.sublayers == [layer.lines, layer.label, renderer.layer(for: "c")!])
    }

    @Test func aRotatedShapesOwnSnapshotShowsAllOfIt() throws {
        let png = try DesignRenderer.snapshotPNG(shape(.process, width: 100, height: 20, rotation: 90), scale: 1)
        let image = try #require(NSBitmapImageRep(data: png))
        #expect(image.pixelsWide == 100 && image.pixelsHigh == 100)
        #expect(pixel(image, 50, 5) == red && pixel(image, 50, 95) == red)
    }

    @Test func movingAShapeDoesNotDrawItAgain() throws {
        let renderer = DesignRenderer()
        var node = shape(.multiDocument)
        node.text = DesignText(content: "A", autoResize: .none)
        renderer.sync([node])
        let layer = try #require(renderer.layer(for: "s") as? ShapeLayer)
        let text = layer.label.attributed
        node.x += 10
        renderer.sync([node])
        #expect(layer.label.attributed === text && layer.position.x == 110)
        node.width += 10
        renderer.sync([node])
        #expect(layer.label.attributed !== text)
    }

    @Test func shadowsFollowTheRotatedOutline() throws {
        var node = shape(.process, width: 100, height: 20, rotation: 90)
        node.effects = [DesignEffect(type: .dropShadow, color: .black, x: 30, y: 0, radius: 0)]
        let image = try snapshot(node)
        // Some GPUs (CI runners) draw a black shadow one step off black.
        #expect(pixel(image, 130, 20).allSatisfy { $0 <= 1 } && pixel(image, 130, 100).allSatisfy { $0 <= 1 } && pixel(image, 160, 60) == white)
    }

    @Test func zoomingRedrawsTheText() throws {
        var node = shape(.process)
        node.text = DesignText(content: "A", autoResize: .none)
        let renderer = DesignRenderer()
        renderer.contentsScale = 2
        renderer.sync([node])
        renderer.contentsScale = 8
        #expect((renderer.layer(for: "s") as? ShapeLayer)?.label.contentsScale == 8)
    }

    @Test func italicAndUnderlineReachTheTypesetting() {
        let text = TextMetrics.attributed(DesignText(content: "A", italic: true, underline: true))
        let attributes = text.attributes(at: 0, effectiveRange: nil)
        #expect((attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits.contains(.italic) == true)
        #expect(attributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
        let bold = TextMetrics.font(DesignText(content: "A", fontWeight: 700, fontFamily: "Helvetica Neue", italic: true))
        #expect(bold.fontDescriptor.symbolicTraits.isSuperset(of: [.italic, .bold]) && bold.familyName == "Helvetica Neue")
    }

    @Test func insertsAShapeAtItsDefaultSizeAsOneUndoStep() throws {
        let store = makeStore()
        store.insertShape(.decision, at: Point(x: 300, y: 200))
        let id = try #require(store.selection.first)
        let node = try #require(store.editor.document.node(id))
        #expect(node.type == .shape && node.shape == DesignShape(kind: .decision) && node.name == "Decision")
        #expect(node.frame == Rect(x: 240, y: 160, width: 120, height: 80) && node.fill == .white && node.stroke != nil)
        store.undo()
        #expect(store.editor.document.nodes.isEmpty)
    }

    @Test func aShapeDroppedOnAContainerGoesIntoIt() throws {
        let store = makeStore()
        store.insertShape(.swimlaneVertical, at: Point(x: 100, y: 200))
        let lane = try #require(store.selection.first)
        store.insertShape(.process, at: Point(x: 100, y: 200))
        let step = try #require(store.selection.first)
        #expect(store.editor.document.parentID(of: step) == .some(lane))
        #expect(store.editor.document.worldRect(step) == Rect(x: 40, y: 170, width: 120, height: 60))
        // A drawn layer goes in too, but a frame stays at the top level.
        store.create(.rectangle, in: Rect(x: 20, y: 300, width: 10, height: 10), clicked: false)
        #expect(store.editor.document.parentID(of: try #require(store.selection.first)) == .some(lane))
        store.create(.frame, in: Rect(x: 20, y: 300, width: 10, height: 10), clicked: false)
        #expect(store.editor.document.parentID(of: try #require(store.selection.first)) == .some(nil))
    }

    @Test func agentsCreateChangeAndListShapes() async throws {
        let store = makeStore()
        let created = try await control(store, .createNode(parent: nil, index: nil, node: JSONObject(
            ["id": "d", "type": "shape", "shape": ["kind": "decision"], "text": ["content": "Paid?"]])))
        let node = try #require(created["node"] as? [String: Any])
        #expect(node["width"] as? Double == 120 && node["height"] as? Double == 80)
        _ = try await control(store, .updateNode("d", changes: JSONObject(["shape": ["kind": "data", "rotation": 45]])))
        #expect(store.editor.document.node("d")?.shape == DesignShape(kind: .data, rotation: 45))
        let listed = try #require(try await control(store, .listShapes(query: ""))["categories"] as? [[String: Any]])
        #expect(listed.compactMap { $0["id"] as? String } == ["flowchart", "container", "basic"])
        #expect(listed.flatMap { $0["shapes"] as! [[String: Any]] }.count == ShapeKind.allCases.count)
        let arrows = try #require(try await control(store, .listShapes(query: "箭头"))["categories"] as? [[String: Any]])
        #expect(arrows.count == 1 && (arrows[0]["shapes"] as? [[String: Any]])?.count == 7)
    }

    @Test func clickingAShapeInTheLibraryInsertsItOnce() throws {
        var clicks = 0
        let view = ShapeDragView(kind: .process) { clicks += 1 }
        func event(_ type: NSEvent.EventType, x: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 0), modifierFlags: [], timestamp: 0, windowNumber: 0,
                                            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown, x: 0))
        view.mouseDragged(with: try event(.leftMouseDragged, x: 2))
        view.mouseUp(with: try event(.leftMouseUp, x: 2))
        #expect(clicks == 1)
        view.mouseUp(with: try event(.leftMouseUp, x: 2))
        #expect(clicks == 1)
    }

    @Test func aShapeDraggedFromTheLibraryIsCreatedWhereItIsDropped() throws {
        let harness = CanvasHarness()
        let drag = FakeDrag(kind: "process", location: harness.canvas.convert(NSPoint(x: 800, y: 600), to: nil))
        #expect(harness.canvas.draggingEntered(drag) == .copy)
        #expect(harness.canvas.performDragOperation(drag))
        let node = try #require(harness.store.selection.first.flatMap(harness.store.editor.document.node))
        let center = harness.canvas.worldPoint(NSPoint(x: 800, y: 600))
        #expect(node.shape?.kind == .process && harness.store.editor.document.worldRect(node.id)?.midX == center.x)
        let other = FakeDrag(kind: "no-such-shape", location: .zero)
        #expect(harness.canvas.draggingEntered(other) == [] && !harness.canvas.performDragOperation(other))
        // Over the floating toolbar nothing is dropped.
        harness.canvas.floatingFrame = harness.canvas.bounds
        #expect(harness.canvas.draggingUpdated(drag) == [])
    }
}

/// A drag of a shape from the library, as AppKit reports it to the canvas.
private final class FakeDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard = NSPasteboard(name: NSPasteboard.Name("fudehand-tests-\(UUID().uuidString)"))
    let draggingLocation: NSPoint
    init(kind: String, location: NSPoint) {
        draggingLocation = location
        super.init()
        draggingPasteboard.clearContents()
        if let kind = ShapeKind(rawValue: kind) {
            draggingPasteboard.writeObjects([ShapeLibraryPanel.pasteboardItem(kind)])
        } else {
            draggingPasteboard.setData(Data(kind.utf8), forType: ShapeLibraryPanel.pasteboardType)
        }
    }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggingSourceOperationMask: NSDragOperation { .copy }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
