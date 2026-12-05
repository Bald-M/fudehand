import Testing
@testable import FudehandCore

private func frame(_ id: String, _ x: Double, _ children: [DesignNode] = []) -> DesignNode {
    var node = DesignNode(id: id, type: .frame, x: x, y: 0, width: 200, height: 400)
    node.children = children
    return node
}

private func button(_ id: String, _ interactions: [DesignInteraction], x: Double = 20, y: Double = 100) -> DesignNode {
    var node = DesignNode(id: id, type: .rectangle, x: x, y: y, width: 100, height: 40)
    node.interactions = interactions
    return node
}

private func navigate(_ destination: String) -> DesignInteraction { DesignInteraction(.navigate(destination: destination, transition: PrototypeTransition())) }

private func overlay(_ destination: String) -> DesignInteraction {
    DesignInteraction(.openOverlay(destination: destination, overlay: OverlaySettings(), transition: PrototypeTransition()))
}

@Test func linesGoFromTheSourceToTheDestinationFrame() {
    let document = DesignDocument(nodes: [
        frame("home", 0, [button("go", [navigate("detail"), DesignInteraction(.back), overlay("sheet")])]),
        frame("detail", 400, [button("back", [navigate("home")])]),
        frame("sheet", 800),
    ])
    let layout = InteractionLines.layout(in: DesignIndex(document))
    #expect(layout.lines.map { "\($0.source)/\($0.index)→\($0.destination)" } == ["go/0→detail", "go/2→sheet", "back/0→home"])
    #expect(layout.missing.isEmpty)
    // Rightward: from the source's right edge to the destination's left edge, at the source's height.
    #expect(layout.lines[0].start == Point(x: 120, y: 120) && layout.lines[0].end == Point(x: 400, y: 120))
    #expect(layout.lines[1].isOverlay && !layout.lines[0].isOverlay)
    // Leftward: from the source's left edge to the destination's right edge.
    #expect(layout.lines[2].start == Point(x: 420, y: 120) && layout.lines[2].end == Point(x: 200, y: 120))
    #expect(layout.lines[0].startDirection == 1 && layout.lines[0].endDirection == 1)
    #expect(layout.lines[2].startDirection == -1 && layout.lines[2].endDirection == -1)
}

@Test func theEndStaysOnTheDestinationsEdge() {
    // The source sits far below the short destination frame: the end is held inside the frame's edge.
    var short = frame("short", 400)
    short.height = 100
    let document = DesignDocument(nodes: [frame("home", 0, [button("go", [navigate("short")], y: 300)]), short])
    let line = InteractionLines.layout(in: DesignIndex(document)).lines[0]
    #expect(line.end == Point(x: 400, y: 76))
}

@Test func aLineToTheFrameHoldingItsSourceLeavesFromTheRight() {
    let document = DesignDocument(nodes: [frame("home", 0, [button("go", [navigate("home")])])])
    let line = InteractionLines.layout(in: DesignIndex(document)).lines[0]
    #expect(line.start == Point(x: 120, y: 120) && line.end == Point(x: 200, y: 120))
    #expect(line.startDirection == 1 && line.endDirection == -1)
}

@Test func hiddenSourcesAndDestinationsDrawNoLineAndMissingFramesAreMarked() {
    var hidden = button("hidden", [navigate("detail")])
    hidden.visible = false
    var hiddenFrame = frame("secret", 800)
    hiddenFrame.visible = false
    let document = DesignDocument(nodes: [
        frame("home", 0, [hidden, button("toSecret", [navigate("secret")]), button("gone", [DesignInteraction(.closeOverlay), navigate("deleted")])]),
        frame("detail", 400), hiddenFrame,
    ])
    let layout = InteractionLines.layout(in: DesignIndex(document))
    #expect(layout.lines.isEmpty)
    #expect(layout.missing == [InteractionLines.Missing(source: "gone", index: 1, point: Point(x: 120, y: 120), order: 0)])
}

@Test func theDestinationUnderAPointIsTheTopmostVisibleTopLevelFrame() {
    var hidden = frame("hidden", 400)
    hidden.visible = false
    let document = DesignDocument(nodes: [frame("a", 0, [button("b", [])]), frame("c", 100), hidden, button("loose", [], x: 600)])
    #expect(InteractionLines.destination(at: Point(x: 150, y: 50), in: document) == "c")
    #expect(InteractionLines.destination(at: Point(x: 50, y: 120), in: document) == "a")
    #expect(InteractionLines.destination(at: Point(x: 450, y: 50), in: document) == nil)
    #expect(InteractionLines.destination(at: Point(x: 620, y: 110), in: document) == nil)
}

@Test func linkingAddsChangesAndRemovesInteractions() {
    var node = button("go", [overlay("sheet")])
    // A new link navigates to the frame it was dropped on.
    #expect(InteractionLines.link(.new(source: "go"), to: "detail", in: &node, holdingFrame: "home"))
    #expect(node.interactions.last == navigate("detail"))
    // Dropped on nothing, or on the frame holding the layer, a new link does nothing.
    #expect(!InteractionLines.link(.new(source: "go"), to: nil, in: &node, holdingFrame: "home"))
    #expect(!InteractionLines.link(.new(source: "go"), to: "home", in: &node, holdingFrame: "home"))
    // Retargeting keeps the action and its settings.
    #expect(InteractionLines.link(.retarget(source: "go", index: 0), to: "menu", in: &node, holdingFrame: "home"))
    #expect(node.interactions[0] == overlay("menu"))
    // The same destination, or an overlay over the frame holding its layer, changes nothing.
    #expect(!InteractionLines.link(.retarget(source: "go", index: 0), to: "menu", in: &node, holdingFrame: "home"))
    #expect(!InteractionLines.link(.retarget(source: "go", index: 0), to: "home", in: &node, holdingFrame: "home"))
    #expect(InteractionLines.link(.retarget(source: "go", index: 1), to: "home", in: &node, holdingFrame: "home"))
    #expect(node.interactions[1] == navigate("home"))
    // Dropped on nothing, a retargeted link removes its interaction.
    #expect(InteractionLines.link(.retarget(source: "go", index: 0), to: nil, in: &node, holdingFrame: "home"))
    #expect(node.interactions == [navigate("home")])
    #expect(!InteractionLines.link(.retarget(source: "go", index: 5), to: nil, in: &node, holdingFrame: "home"))
}
