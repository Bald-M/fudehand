import AppKit
import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

/// Frame home (0,0 400×300) holds card (20,20 100×50), which navigates to frame detail (600,0 300×300); rectangle loose
/// (0,400) has an interaction whose frame was deleted. The harness shows canvas point (x, y) at screen (x, y + 100), so the
/// card's line runs from (120, 145) to (600, 145) and its interaction handle is centered at (134, 145).
private func document() -> DesignDocument {
    var card = DesignNode(id: "card", type: .rectangle, x: 20, y: 20, width: 100, height: 50)
    card.fill = .black
    card.interactions = [DesignInteraction(.navigate(destination: "detail", transition: PrototypeTransition()))]
    var home = DesignNode(id: "home", type: .frame, name: "Home", width: 400, height: 300)
    home.fill = .white
    home.children = [card]
    var detail = DesignNode(id: "detail", type: .frame, name: "Detail", x: 600, width: 300, height: 300)
    detail.fill = .white
    var loose = DesignNode(id: "loose", type: .rectangle, x: 0, y: 400, width: 100, height: 40)
    loose.interactions = [DesignInteraction(.navigate(destination: "deleted", transition: PrototypeTransition()))]
    return DesignDocument(nodes: [home, detail, loose])
}

@MainActor private func harness() -> CanvasHarness {
    let h = CanvasHarness(document: document())
    h.canvas.showsInteractions = true
    return h
}

@Test @MainActor func interactionLinesShowOnlyWithThePrototypeTab() {
    let h = CanvasHarness(document: document())
    defer { h.dispose() }
    #expect(h.canvas.overlay.interactionLineCount == 0 && h.canvas.overlay.missingInteractionCount == 0)
    h.canvas.showsInteractions = true
    #expect(h.canvas.overlay.interactionLineCount == 1 && h.canvas.overlay.missingInteractionCount == 1)
    if case .interactionEnd(let source, let index) = h.canvas.hitTarget(at: NSPoint(x: 600, y: 145)) {
        #expect(source == "card" && index == 0)
    } else { Issue.record("no line end") }
    h.canvas.showsInteractions = false
    #expect(h.canvas.overlay.interactionLineCount == 0 && h.canvas.hitTarget(at: NSPoint(x: 600, y: 145)) != .interactionEnd("card", 0))
}

@Test @MainActor func theSelectionsLinesStandOutAndTheRestFade() {
    let h = harness()
    defer { h.dispose() }
    h.store.setSelection(["detail"])
    #expect(h.canvas.overlay.interactionLineCount == 1 && h.canvas.overlay.fadedInteractionLineCount == 0)
    h.store.setSelection(["home"])
    #expect(h.canvas.overlay.interactionLineCount == 1 && h.canvas.overlay.fadedInteractionLineCount == 0)
    h.store.setSelection(["loose"])
    #expect(h.canvas.overlay.interactionLineCount == 0 && h.canvas.overlay.fadedInteractionLineCount == 1)
}

@Test @MainActor func draggingFromTheHandleAddsAnInteraction() {
    let h = harness()
    defer { h.dispose() }
    h.click(NSPoint(x: 50, y: 140))
    #expect(h.store.selection == ["card"] && h.canvas.overlay.showsInteractionHandle && h.canvas.overlay.connectionPointCount == 0)
    #expect(h.canvas.hitTarget(at: NSPoint(x: 134, y: 145)) == .interactionHandle("card"))
    h.drag(from: NSPoint(x: 134, y: 145), to: NSPoint(x: 700, y: 300), release: false)
    // The line being dragged is drawn to the pointer.
    #expect(h.canvas.overlay.interactionLineCount == 2)
    h.send(.leftMouseUp, at: NSPoint(x: 700, y: 300))
    #expect(h.node("card")?.interactions.last == DesignInteraction(.navigate(destination: "detail", transition: PrototypeTransition())))
    #expect(h.store.editor.undoName == "Add Interaction" && h.canvas.linkDrag == nil)
    #expect(h.canvas.overlay.interactionLineCount == 2)
    h.store.undo()
    #expect(h.node("card")?.interactions.count == 1)
    // Dropped on no frame, or on the frame holding the layer (a short drag), it adds nothing.
    h.drag(from: NSPoint(x: 134, y: 145), to: NSPoint(x: 500, y: 650))
    h.drag(from: NSPoint(x: 134, y: 145), to: NSPoint(x: 160, y: 160))
    #expect(h.node("card")?.interactions.count == 1)
}

@Test @MainActor func lockedOrHiddenLayersOfferNoHandleAndLockedLinesCannotBeDragged() {
    let h = harness()
    defer { h.dispose() }
    h.store.updateNode("home", "Lock") { $0.locked = true }
    h.store.setSelection(["card"])
    #expect(!h.canvas.overlay.showsInteractionHandle && h.canvas.hitTarget(at: NSPoint(x: 600, y: 145)) != .interactionEnd("card", 0))
    h.store.updateNode("home", "Unlock") { $0.locked = false }
    h.store.updateNode("card", "Hide") { $0.visible = false }
    h.store.setSelection(["card"])
    #expect(!h.canvas.overlay.showsInteractionHandle)
}

@Test @MainActor func leavingThePrototypeTabOrAnEditDuringADragAbandonsIt() {
    let h = harness()
    defer { h.dispose() }
    h.drag(from: NSPoint(x: 600, y: 145), to: NSPoint(x: 300, y: 300), release: false)
    h.canvas.showsInteractions = false
    #expect(h.canvas.linkDrag == nil)
    h.send(.leftMouseUp, at: NSPoint(x: 300, y: 300))
    #expect(h.node("card")?.interactions == document().node("card")?.interactions)
    h.canvas.showsInteractions = true
    h.drag(from: NSPoint(x: 600, y: 145), to: NSPoint(x: 500, y: 650), release: false)
    // An Agent adds an interaction in front of the one being dragged.
    h.store.updateNode("card", "Agent: Update Layer") { $0.interactions.insert(DesignInteraction(.back), at: 0) }
    #expect(h.canvas.linkDrag == nil)
    h.send(.leftMouseUp, at: NSPoint(x: 500, y: 650))
    #expect(h.node("card")?.interactions.count == 2)
    // Also when the edit comes after the press, before the drag starts.
    h.send(.leftMouseDown, at: NSPoint(x: 600, y: 145))
    h.store.updateNode("card", "Agent: Update Layer") { $0.interactions.insert(DesignInteraction(.back), at: 0) }
    h.send(.leftMouseDragged, at: NSPoint(x: 550, y: 400))
    h.send(.leftMouseDragged, at: NSPoint(x: 500, y: 650))
    h.send(.leftMouseUp, at: NSPoint(x: 500, y: 650))
    #expect(h.node("card")?.interactions.count == 3)
}

@Test @MainActor func overlappingArrowheadsPreferTheSelectionsLine() {
    // A second layer at the card's height, later in the document, also navigates to detail: both lines end at (600, 145).
    var document = document()
    var twin = DesignNode(id: "twin", type: .rectangle, x: 200, y: 20, width: 100, height: 50)
    twin.interactions = [DesignInteraction(.navigate(destination: "detail", transition: PrototypeTransition()))]
    document.nodes[0].children.append(twin)
    let h = CanvasHarness(document: document)
    defer { h.dispose() }
    h.canvas.showsInteractions = true
    #expect(h.canvas.hitTarget(at: NSPoint(x: 600, y: 145)) == .interactionEnd("twin", 0))
    h.store.setSelection(["card"])
    #expect(h.canvas.hitTarget(at: NSPoint(x: 600, y: 145)) == .interactionEnd("card", 0))
}

@Test @MainActor func aSelectedFramesResizeHandleComesBeforeAnArrowheadUnderIt() {
    // detail's left-middle handle sits at (600, 250); move card so its line ends there.
    let h = harness()
    defer { h.dispose() }
    h.store.updateNode("card", "Move") { $0.y = 125 }
    #expect(h.canvas.hitTarget(at: NSPoint(x: 600, y: 250)) == .interactionEnd("card", 0))
    h.store.setSelection(["detail"])
    #expect(h.canvas.hitTarget(at: NSPoint(x: 600, y: 250)) == .handle("detail", .left))
}

@Test @MainActor func draggingALinesEndRetargetsOrRemovesIt() {
    let h = harness()
    defer { h.dispose() }
    h.drag(from: NSPoint(x: 600, y: 145), to: NSPoint(x: 300, y: 300))
    #expect(h.node("card")?.interactions == [DesignInteraction(.navigate(destination: "home", transition: PrototypeTransition()))])
    #expect(h.store.editor.undoName == "Change Interaction")
    // The line now ends on home's right edge.
    h.drag(from: NSPoint(x: 400, y: 145), to: NSPoint(x: 500, y: 650))
    #expect(h.node("card")?.interactions.isEmpty == true && h.store.editor.undoName == "Remove Interaction")
    h.store.undo()
    h.store.undo()
    #expect(h.node("card")?.interactions == document().node("card")?.interactions)
}

@Test @MainActor func clickingALinesEndSelectsItsLayerAndEscapeAbandonsADrag() throws {
    let h = harness()
    defer { h.dispose() }
    h.click(NSPoint(x: 600, y: 145))
    #expect(h.store.selection == ["card"])
    h.drag(from: NSPoint(x: 600, y: 145), to: NSPoint(x: 300, y: 300), release: false)
    try h.key(53)
    #expect(h.canvas.linkDrag == nil)
    h.send(.leftMouseUp, at: NSPoint(x: 300, y: 300))
    #expect(h.node("card")?.interactions == document().node("card")?.interactions && !h.store.canUndo)
}
