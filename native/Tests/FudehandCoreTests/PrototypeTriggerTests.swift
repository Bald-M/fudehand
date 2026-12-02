import Foundation
import Testing
import FudehandCore

/// Started animations, several interactions on a layer, and delay and animation-end triggers (#269).

private func decode(_ json: String) throws -> DesignDocument { try DesignDocument.decode(Data(json.utf8)) }

private func message(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch let error as DesignError { return error.message } catch { return "\(error)" }
}

private func node(_ json: String) throws -> DesignNode { try DesignJSON.node(from: try JSONSerialization.jsonObject(with: Data(json.utf8))) }

private func layer(_ id: String, y: Double, _ fields: String) -> String {
    #"{"id":"\#(id)","type":"rectangle","x":0,"y":\#(y),"width":100,"height":40,\#(fields)}"#
}

private func decode(frames: String...) throws -> DesignDocument {
    try decode(#"{"format":"fudehand.design","version":14,"nodes":[\#(frames.joined(separator: ","))]}"#)
}

private func frame(_ id: String, _ children: String...) -> String {
    #"{"id":"\#(id)","type":"frame","width":400,"height":600,"children":[\#(children.joined(separator: ","))]}"#
}

private let waits = #""animation":{"type":"fade-in","duration":2,"delay":0.5,"start":"interaction"}"#

/// Clicking the button plays the bar, then hides the button; when the bar ends it goes to Done.
private func download() throws -> DesignDocument {
    try decode(frames: frame("home",
        layer("button", y: 0, #""interaction":[{"action":"play-animation","targets":["bar"]},{"action":"toggle-visibility","targets":["button","busy"]}]"#),
        layer("bar", y: 100, waits + #","interaction":{"trigger":"animation-end","layer":"bar","action":"navigate","destination":"done"}"#),
        layer("busy", y: 200, #""visible":false,"animation":{"type":"spin"}"#)), frame("done"))
}

private func started(_ document: DesignDocument, _ id: String = "home", at now: Double = 0) -> PrototypePlayer {
    var player = PrototypePlayer(start: id)
    player.appear(at: now, in: document)
    return player
}

/// Performs everything due by `time`, finishing transitions as they come, and returns what changed.
private func run(_ player: inout PrototypePlayer, to time: Double, in document: DesignDocument) -> [PrototypePlayer.Effect] {
    player.advance(to: time, in: document)
    var effects: [PrototypePlayer.Effect] = []
    while let effect = player.next(in: document) { effects.append(effect) }
    return effects
}

// MARK: Reading and writing

@Test func readsAndWritesTriggersAndSeveralInteractions() throws {
    let document = try download()
    let home = document.nodes[0]
    #expect(home.children[0].interactions == [DesignInteraction(.playAnimation(targets: ["bar"])),
                                              DesignInteraction(.toggleVisibility(targets: ["button", "busy"]))])
    #expect(home.children[1].interactions == [DesignInteraction(.navigate(destination: "done", transition: PrototypeTransition()),
                                                                trigger: .animationEnd(layer: "bar"))])
    #expect(home.children[1].animation?.start == .interaction && home.children[2].animation?.start == .appear)
    #expect(try DesignDocument.decode(try document.encoded()) == document)
    // One interaction is written as an object, several as an array; the default trigger and start are left out.
    let single = DesignJSON.object(home.children[1], includeImageData: false)["interaction"] as? [String: Any]
    #expect(single?["trigger"] as? String == "animation-end" && single?["layer"] as? String == "bar")
    let several = DesignJSON.object(home.children[0], includeImageData: false)["interaction"] as? [[String: Any]]
    #expect(several?.count == 2 && several?[0]["trigger"] == nil)
    let delayed = try node(#"{"id":"a","type":"rectangle","interaction":{"trigger":"after-delay","delay":1.5,"action":"back"}}"#)
    #expect(delayed.interactions == [DesignInteraction(.back, trigger: .delay(1.5))])
    #expect(try DesignJSON.node(from: DesignJSON.object(delayed, includeImageData: false)) == delayed)
    #expect((DesignJSON.object(home.children[2], includeImageData: false)["animation"] as? [String: Any])?["start"] == nil)
    #expect(try node(#"{"id":"a","type":"rectangle","interaction":[]}"#).interactions.isEmpty)
}

@Test func validatesTriggersAndPlayAnimation() {
    func failure(_ interaction: String) -> String? {
        message { _ = try node(#"{"id":"a","type":"rectangle","interaction":\#(interaction)}"#) }
    }
    #expect(failure(#"{"trigger":"scroll","action":"back"}"#) == "Layer a: interaction.trigger must be one of click, after-delay, animation-end, timer-end; got scroll")
    #expect(failure(#"{"trigger":"after-delay","action":"back"}"#) == "Layer a: missing interaction.delay")
    #expect(failure(#"{"trigger":"after-delay","delay":3601,"action":"back"}"#) == "Layer a: interaction.delay must not be greater than 3600")
    #expect(failure(#"{"trigger":"animation-end","action":"back"}"#) == "Layer a: missing interaction.layer")
    #expect(failure(#"{"trigger":"animation-end","layer":"","action":"back"}"#) == "Layer a: interaction.layer must be a non-empty layer id")
    #expect(failure(#"{"delay":1,"action":"back"}"#) == "Layer a: unsupported field interaction.delay")
    #expect(failure(#"{"action":"play-animation"}"#) == "Layer a: missing interaction.targets")
    #expect(failure(#"[{"action":"back"},{"action":"play-animation","targets":[]}]"#) == "Layer a: interaction[1].targets must be a non-empty array of layer ids")
    #expect(failure(#"["back"]"#) == "Layer a: interaction must be an object or an array of objects")
    #expect(message { _ = try node(#"{"id":"a","type":"rectangle","animation":{"type":"spin","start":"click"}}"#) }
            == "Layer a: animation.start must be one of appear, interaction; got click")
}

@Test func agentEditsMustPointAtExistingLayersInEveryInteraction() throws {
    let document = try download()
    var edited = DesignNode(id: "t", type: .rectangle)
    edited.interactions = [DesignInteraction(.back), DesignInteraction(.playAnimation(targets: ["bar", "nope"]))]
    #expect(message { try Prototype.checkDestinations(of: edited, in: document) } == "Layer t: interaction[1].targets includes nope, which is not a layer")
    edited.interactions = [DesignInteraction(.back, trigger: .animationEnd(layer: "nope"))]
    #expect(message { try Prototype.checkDestinations(of: edited, in: document) } == "Layer t: interaction.layer nope is not a layer")
    edited.interactions = [DesignInteraction(.playAnimation(targets: ["bar"]), trigger: .animationEnd(layer: "bar"))]
    #expect(message { try Prototype.checkDestinations(of: edited, in: document) } == nil)
}

// MARK: Playing animations

@Test func aClickPlaysAnotherLayersAnimationAndPlayingAgainRestartsIt() throws {
    let document = try decode(frames: frame("home", layer("button", y: 0, #""interaction":{"action":"play-animation","targets":["bar","gone"]}"#),
                                            layer("bar", y: 100, waits)))
    var player = started(document)
    // Until then it waits in its starting state.
    let bar = try #require(document.node("bar")?.animation)
    #expect(player.runs["bar"] == AnimationRun(animation: bar, start: nil, frame: "home"))
    player.advance(to: 1, in: document)
    #expect(player.click(at: Point(x: 10, y: 10), in: document) == .play)
    #expect(player.runs["bar"]?.start == 1 && player.nextDue(in: document) == 3.5)
    player.advance(to: 2, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.runs["bar"]?.start == 2 && player.nextDue(in: document) == 4.5)
}

@Test func oneClickPerformsAllActionsInOrderAndTheAnimationEndGoesOn() throws {
    let document = try download()
    var player = started(document)
    #expect(player.click(at: Point(x: 10, y: 10), in: document) == .play)
    #expect(player.next(in: document) == .toggle)
    #expect(player.next(in: document) == nil)
    #expect(player.visibility == ["button": false, "busy": true])
    // A hidden layer that a toggle shows starts its animation then.
    #expect(player.runs["busy"]?.start == 0)
    let early = run(&player, to: 2.4, in: document)
    #expect(early.isEmpty)
    let effects = run(&player, to: 2.5, in: document)
    #expect(effects == [.move(.init(from: "home", to: "done", transition: PrototypeTransition(), reversed: false))])
}

@Test func aHiddenLayersAnimationCannotBePlayedAndHidingItCancelsItsEnd() throws {
    let document = try decode(frames: frame("home",
        layer("play", y: 0, #""interaction":{"action":"play-animation","targets":["bar"]}"#),
        layer("toggle", y: 50, #""interaction":{"action":"toggle-visibility","targets":["bar"]}"#),
        layer("bar", y: 100, waits + #","interaction":{"trigger":"animation-end","layer":"bar","action":"navigate","destination":"done"}"#)), frame("done"))
    var player = started(document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    _ = player.click(at: Point(x: 10, y: 60), in: document)
    #expect(player.runs["bar"] == nil && player.nextDue(in: document) == nil)
    #expect(player.click(at: Point(x: 10, y: 10), in: document) == nil)
    // Shown again, it waits for its interaction once more.
    _ = player.click(at: Point(x: 10, y: 60), in: document)
    #expect(player.runs["bar"]?.start == nil && player.runs["bar"] != nil)
}

@Test func anAnimationThatRepeatsForeverNeverEnds() throws {
    let document = try decode(frames: frame("home",
        layer("spin", y: 0, #""animation":{"type":"spin"},"interaction":{"trigger":"animation-end","layer":"spin","action":"navigate","destination":"done"}"#),
        layer("twice", y: 50, #""animation":{"type":"spin","duration":0.5,"repeat":2}"#)), frame("done"))
    let player = started(document)
    #expect(player.runs["spin"]?.start == 0)
    #expect(player.nextDue(in: document) == 1)
    #expect(LayerAnimation(type: .spin).endTime == nil)
    #expect(document.node("twice")?.animation?.endTime == 1)
}

// MARK: Delays

@Test func aDelayCountsFromWhenItsFrameHasAppeared() throws {
    let document = try decode(frames:
        frame("home", layer("go", y: 0, #""interaction":{"action":"navigate","destination":"splash","transition":{"type":"dissolve","duration":0.5}}"#)),
        // A hidden layer's delay still runs.
        frame("splash", layer("timer", y: 0, #""visible":false,"interaction":{"trigger":"after-delay","delay":2,"action":"navigate","destination":"home"}"#)))
    var player = started(document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.nextDue(in: document) == 2.5)
    player.finishTransition()
    let early = run(&player, to: 2.4, in: document)
    #expect(early.isEmpty)
    _ = run(&player, to: 2.5, in: document)
    #expect(player.current == "home")
}

@Test func onlyLayersWithAClickInteractionAnswerClicks() throws {
    let document = try decode(frames:
        #"{"id":"home","type":"frame","width":400,"height":600,"interaction":{"action":"navigate","destination":"done"},"children":["# +
        layer("timer", y: 0, #""interaction":{"trigger":"after-delay","delay":9,"action":"back"}"#) + "]}", frame("done"))
    let player = started(document)
    #expect(player.target(at: Point(x: 10, y: 10), in: document).responder?.node.id == "home")
}

@Test func leavingTheFrameCancelsWhatItHadPending() throws {
    let document = try decode(frames:
        frame("home", layer("timer", y: 0, #""interaction":[{"trigger":"after-delay","delay":2,"action":"navigate","destination":"late"},{"action":"navigate","destination":"done"}]"#)),
        frame("done"), frame("late"))
    var player = started(document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.current == "done" && player.nextDue(in: document) == nil)
    let after = run(&player, to: 10, in: document)
    #expect(after.isEmpty && player.current == "done")
    // Coming back counts from the start.
    _ = player.perform(.back, in: document)
    #expect(player.nextDue(in: document) == 12)
    // Playing again and closing the window cancel as well.
    player.appear(at: 11, in: document)
    #expect(player.nextDue(in: document) == 13)
    player.cancel()
    #expect(player.nextDue(in: document) == nil && player.runs.isEmpty)
}

@Test func anEditedOrDeletedDelayDoesNotFireUntilItsFrameAppearsAgain() throws {
    var document = try decode(frames:
        frame("home", layer("timer", y: 0, #""interaction":{"trigger":"after-delay","delay":2,"action":"navigate","destination":"done"}"#)), frame("done"))
    var player = started(document)
    try document.update("timer") { $0.interactions[0].trigger = .delay(3) }
    #expect(run(&player, to: 4, in: document).isEmpty && player.current == "home")
    player.appear(at: 10, in: document)
    #expect(run(&player, to: 12.5, in: document).isEmpty)
    try document.delete(["timer"])
    #expect(run(&player, to: 20, in: document).isEmpty && player.current == "home")
}

@Test func screensThatSendToEachOtherWithoutDelayTakeTurns() throws {
    func jump(_ to: String) -> String { layer("t-\(to)", y: 0, #""interaction":{"trigger":"after-delay","delay":0,"action":"navigate","destination":"\#(to)"}"#) }
    let document = try decode(frames: frame("a", jump("b")), frame("b", jump("a")))
    var player = started(document, "a")
    let first = run(&player, to: 0, in: document)
    #expect(first.count == 1 && player.current == "b")
    let second = run(&player, to: 0, in: document)
    #expect(second.count == 1 && player.current == "a")
}

// MARK: Order and transitions

@Test func goingToAFrameDropsTheRemainingActions() throws {
    let document = try decode(frames:
        frame("home", layer("a", y: 0, #""interaction":[{"action":"navigate","destination":"gone"},{"action":"navigate","destination":"done"},{"action":"toggle-visibility","targets":["b"]}]"#),
              layer("b", y: 50, #""locked":false"#)), frame("done"))
    var player = started(document)
    // The first points at a missing frame and does nothing, so the list goes on.
    #expect(player.click(at: Point(x: 10, y: 10), in: document) == .move(.init(from: "home", to: "done", transition: PrototypeTransition(), reversed: false)))
    #expect(player.next(in: document) == nil && player.visibility.isEmpty)
}

@Test func actionsAfterATransitionWaitForItAndClosingAnOverlayGoesOn() throws {
    let document = try decode(frames:
        frame("home", layer("open", y: 0, #""interaction":{"action":"open-overlay","destination":"dialog"}"#), layer("b", y: 50, #""locked":false"#)),
        #"{"id":"dialog","type":"frame","width":400,"height":600,"children":["# +
        layer("ok", y: 0, #""interaction":[{"action":"close-overlay"},{"action":"toggle-visibility","targets":["b"]}]"#) + "]}")
    var slow = document
    slow.nodes[0].children[0].interactions = [DesignInteraction(.openOverlay(destination: "dialog", overlay: OverlaySettings(),
                                                                            transition: PrototypeTransition(type: .dissolve)))]
    var player = started(slow)
    _ = player.click(at: Point(x: 10, y: 10), in: slow)
    player.finishTransition()
    let overlay = player.overlays[0]
    #expect(player.click(at: Point(x: 10, y: 10), in: slow) == .closeOverlay(overlay))
    #expect(player.next(in: slow) == nil && player.visibility.isEmpty)
    player.finishTransition()
    #expect(player.next(in: slow) == .toggle)
}

@Test func anActionDueDuringATransitionRunsAfterIt() throws {
    let document = try decode(frames:
        frame("home", layer("open", y: 0, #""interaction":[{"action":"open-overlay","destination":"sheet","transition":{"type":"sheet","duration":1}},{"trigger":"after-delay","delay":0.5,"action":"toggle-visibility","targets":["b"]}]"#),
              layer("b", y: 50, #""locked":false"#)), frame("sheet"))
    var player = started(document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    let during = run(&player, to: 0.6, in: document)
    #expect(during.isEmpty && player.isTransitioning)
    // A click in the meantime is ignored as before.
    #expect(player.click(at: Point(x: 10, y: 10), in: document) == nil)
    player.finishTransition()
    #expect(player.next(in: document) == .toggle)
}

// MARK: Overlays

@Test func anOverlayPlaysWhenItOpensAndItsPendingEndsWithIt() throws {
    let document = try decode(frames:
        frame("home", layer("open", y: 0, #""interaction":{"action":"open-overlay","destination":"toast","transition":{"type":"dissolve","duration":0.2}}"#),
              layer("loop", y: 50, #""animation":{"type":"spin"}"#)),
        frame("toast", layer("badge", y: 0, #""animation":{"type":"fade-in"},"interaction":{"trigger":"after-delay","delay":1,"action":"toggle-visibility","targets":["loop"]}"#)))
    var player = started(document)
    player.advance(to: 5, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.runs["badge"]?.start == 5.2 && player.runs["loop"]?.start == 0)
    #expect(player.nextDue(in: document) == 5.5)
    player.finishTransition()
    _ = player.perform(.closeOverlay, in: document)
    #expect(player.nextDue(in: document) == nil)
    // Its animations go when it has finished closing; the frame below keeps its own.
    #expect(player.runs["badge"] != nil)
    player.finishTransition()
    #expect(player.runs["badge"] == nil && player.runs["loop"]?.start == 0)
}

@Test func aTimedOverlayOpensBelowTheLayerHoldingIt() throws {
    let document = try decode(frames:
        frame("home", layer("hint", y: 120, #""interaction":{"trigger":"after-delay","delay":1,"action":"open-overlay","destination":"tip","position":"below-trigger"}"#)),
        #"{"id":"tip","type":"frame","width":50,"height":50}"#)
    var player = started(document)
    _ = run(&player, to: 1, in: document)
    #expect(player.overlays.first?.trigger == Rect(x: 0, y: 120, width: 100, height: 40))
}

// MARK: Text sequences

private let count = #""text":{"content":"-","sequence":{"items":["3","2","1"],"interval":1}}"#
private let measure: TextMeasure = { text, _ in Size(width: Double(text.content.count * 10), height: 20) }

private func texts(_ player: PrototypePlayer, _ document: DesignDocument, at now: Double) -> [String] {
    var result: [String] = []
    DesignDocument(nodes: player.scene(in: document, sequencesAt: now, measure: measure)).forEach { if let text = $0.text { result.append(text.content) } }
    return result
}

@Test func sequencesRunInOverlaysAndInLayersAToggleShows() throws {
    let document = try decode(frames:
        frame("home", layer("show", y: 0, #""interaction":{"action":"toggle-visibility","targets":["t"]}"#),
              layer("open", y: 50, #""interaction":{"action":"open-overlay","destination":"toast"}"#),
              #"{"id":"t","type":"text","y":100,"visible":false,\#(count)}"#),
        frame("toast", #"{"id":"u","type":"text",\#(count)}"#))
    var player = started(document)
    #expect(player.nextDue(in: document) == nil)
    player.advance(to: 10, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.nextDue(in: document) == 11)
    #expect(texts(player, document, at: 10.5) == ["3"])
    #expect(texts(player, document, at: 11.5) == ["2"])
    player.advance(to: 20, in: document)
    _ = player.click(at: Point(x: 10, y: 60), in: document)
    #expect(texts(player, document, at: 21.5) == ["1", "2"])
    // Nothing runs in a closed window.
    player.cancel()
    #expect(texts(player, document, at: 30) == ["-", "-"])
}

@Test func aScrolledFrameWithASequenceStaysScrolled() throws {
    let document = try decode(frames: #"{"id":"home","type":"frame","width":100,"height":100,"scroll":"vertical","layout":{"direction":"vertical"},"children":["# +
        #"{"id":"t","type":"text",\#(count)},{"id":"tall","type":"rectangle","y":20,"width":50,"height":500}]}"#)
    var player = started(document)
    let scrolled = player.scroll(by: Point(x: 0, y: 30), at: Point(x: 50, y: 50), in: document)
    #expect(scrolled)
    #expect(player.scene(in: document, sequencesAt: 0, measure: measure)[0].children[0].y == -30)
}
