import Foundation
import Testing
@testable import FudehandCore

/// Timers, their actions and end trigger, and layers that turn with one (#272).

private func decode(_ json: String) throws -> DesignDocument { try DesignDocument.decode(Data(json.utf8)) }

private func message(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch let error as DesignError { return error.message } catch { return "\(error)" }
}

private func node(_ json: String) throws -> DesignNode { try DesignJSON.node(from: try JSONSerialization.jsonObject(with: Data(json.utf8))) }

private func decode(frames: String...) throws -> DesignDocument {
    try decode(#"{"format":"fudehand.design","version":19,"nodes":[\#(frames.joined(separator: ","))]}"#)
}

private func frame(_ id: String, _ children: String...) -> String {
    #"{"id":"\#(id)","type":"frame","width":400,"height":600,"children":[\#(children.joined(separator: ","))]}"#
}

private func timer(_ id: String, _ timer: String, _ fields: String = "") -> String {
    #"{"id":"\#(id)","type":"text","y":300,"text":{"content":"own","timer":\#(timer)}\#(fields)}"#
}

private func button(_ id: String, y: Double, _ interaction: String) -> String {
    #"{"id":"\#(id)","type":"rectangle","y":\#(y),"width":100,"height":40,"interaction":\#(interaction)}"#
}

private let stopwatch = #"{"direction":"up","start":"interaction","format":"mm:ss.SS"}"#

private func control(_ action: String, _ target: String = "t") -> String { #"{"action":"\#(action)","targets":["\#(target)"]}"# }

/// A stopwatch with its four buttons, 50 pt apart from the top.
private func watch(_ json: String = stopwatch, _ more: String...) throws -> DesignDocument {
    try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"children":["# + ([timer("t", json),
        button("start", y: 0, control("start-timer")), button("pause", y: 50, control("pause-timer")),
        button("resume", y: 100, control("resume-timer")), button("reset", y: 150, control("reset-timer"))] + more).joined(separator: ",") + "]}",
        frame("done"))
}

private func started(_ document: DesignDocument, _ id: String = "home", at now: Double = 0) -> PrototypePlayer {
    var player = PrototypePlayer(start: id)
    player.appear(at: now, in: document)
    return player
}

private func run(_ player: inout PrototypePlayer, to time: Double, in document: DesignDocument) -> [PrototypePlayer.Effect] {
    player.advance(to: time, in: document)
    var effects: [PrototypePlayer.Effect] = []
    while let effect = player.next(in: document) { effects.append(effect) }
    return effects
}

private func press(_ player: inout PrototypePlayer, _ name: String, at time: Double, in document: DesignDocument) -> PrototypePlayer.Effect? {
    _ = run(&player, to: time, in: document)
    return player.click(at: Point(x: 10, y: ["start": 10, "pause": 60, "resume": 110, "reset": 160][name]!), in: document)
}

private func shown(_ player: PrototypePlayer, _ document: DesignDocument, at now: Double, _ id: String = "t") -> String? {
    DesignDocument(nodes: player.scene(in: document, sequencesAt: now) { text, _ in Size(width: Double(text.content.count) * 10, height: 20) })
        .node(id)?.text?.content
}

// MARK: Values and formats

@Test func timersFormatTheirTime() {
    let focus = TextTimer(direction: .down, from: 1500)
    // Counting down rounds up: the start shows for a whole second, and 00:00 only at the end.
    #expect(focus.text(at: 0) == "25:00" && focus.text(at: 0.4) == "25:00" && focus.text(at: 1) == "24:59")
    #expect(focus.text(at: 1499.5) == "00:01" && focus.text(at: 1500) == "00:00" && focus.text(at: 9999) == "00:00")
    let up = TextTimer(direction: .up)
    #expect(up.text(at: 0) == "00:00" && up.text(at: 0.99) == "00:00" && up.text(at: 1) == "00:01" && up.text(at: 3660) == "61:00")
    #expect(up.text(at: -1) == "00:00")
    #expect(TextTimer(direction: .up, from: 3900, format: .hoursMinutesSeconds).text(at: 9) == "01:05:09")
    #expect(TextTimer(direction: .up, format: .hundredths).text(at: 62.345) == "01:02.34")
    #expect(TextTimer(direction: .down, from: 10, format: .hundredths).text(at: 10) == "00:00.00")
    #expect(up.seconds(at: 2.5) == 2.5 && focus.seconds(at: 1) == 1499 && focus.seconds(at: 2000) == 0)
}

@Test func timersKnowWhenTheirTextChanges() throws {
    let up = TextTimer(direction: .up, from: 0.5)
    #expect(up.nextChange(after: 0) == 0.5 && up.nextChange(after: 0.5) == 1.5)
    let down = TextTimer(direction: .down, from: 2)
    #expect(down.nextChange(after: 0) == 1 && down.nextChange(after: 1) == 2 && down.nextChange(after: 2) == nil)
    // Hundredths are drawn at the display's pace.
    let next = try #require(TextTimer(direction: .up, format: .hundredths).nextChange(after: 1))
    #expect(next > 1.01 && next < 1.02)
}

// MARK: Reading and writing

@Test func readsAndWritesTimers() throws {
    let document = try decode(frames: frame("home",
        timer("t", #"{"direction":"down","from":60,"format":"hh:mm:ss","start":"interaction"}"#),
        #"{"id":"hand","type":"rectangle","y":400,"timerRotation":{"timer":"t","secondsPerTurn":3600}}"#,
        button("b", y: 0, #"[{"action":"start-timer","targets":["t"]},{"action":"reset-timer","targets":["t"]},{"trigger":"timer-end","layer":"t","action":"back"}]"#)))
    let home = document.nodes[0]
    #expect(home.children[0].text?.timer == TextTimer(direction: .down, from: 60, format: .hoursMinutesSeconds, start: .interaction))
    #expect(home.children[1].timerRotation == TimerRotation(timer: "t", secondsPerTurn: 3600))
    #expect(home.children[2].interactions == [DesignInteraction(.timer(.start, targets: ["t"])), DesignInteraction(.timer(.reset, targets: ["t"])),
                                              DesignInteraction(.back, trigger: .timerEnd(layer: "t"))])
    #expect(try DesignDocument.decode(try document.encoded()) == document)
    #expect(try node(timer("t", #"{"direction":"up"}"#)).text?.timer == TextTimer(direction: .up))
    #expect(try node(#"{"id":"h","type":"rectangle","timerRotation":{"timer":"t"}}"#).timerRotation?.secondsPerTurn == 60)
}

@Test func validatesTimers() {
    func failure(_ json: String) -> String? { message { _ = try node(timer("a", json)) } }
    #expect(failure("{}") == "Layer a: missing text.timer.direction")
    #expect(failure(#"{"direction":"sideways"}"#) == "Layer a: text.timer.direction must be one of up, down; got sideways")
    #expect(failure(#"{"direction":"down"}"#) == "Layer a: text.timer.from must be greater than 0 to count down")
    #expect(failure(#"{"direction":"up","from":-1}"#) == "Layer a: text.timer.from must not be negative")
    #expect(failure(#"{"direction":"up","from":360000}"#) == "Layer a: text.timer.from must not be greater than 359999")
    #expect(failure(#"{"direction":"up","format":"ss"}"#) == "Layer a: text.timer.format must be one of mm:ss, hh:mm:ss, mm:ss.SS; got ss")
    #expect(failure(#"{"direction":"up","loop":true}"#) == "Layer a: unsupported field text.timer.loop")
    #expect(message { _ = try node(#"{"id":"a","type":"text","text":{"content":"","timer":{"direction":"up"},"sequence":{"items":["1"]}}}"#) }
            == "Layer a: text.timer and text.sequence cannot both be set")
    #expect(message { _ = try node(#"{"id":"a","type":"shape","shape":{"kind":"rectangle"},"text":{"content":"","timer":{"direction":"up"}}}"#) }
            == "Layer a: shape does not support text.timer")
    func rotation(_ json: String) -> String? { message { _ = try node(#"{"id":"a","type":"rectangle","timerRotation":\#(json)}"#) } }
    #expect(rotation("{}") == "Layer a: missing timerRotation.timer")
    #expect(rotation(#"{"timer":""}"#) == "Layer a: timerRotation.timer must be a non-empty layer id")
    #expect(rotation(#"{"timer":"t","secondsPerTurn":0}"#) == "Layer a: timerRotation.secondsPerTurn must not be less than 0.01")
    #expect(rotation(#"{"timer":"t","secondsPerTurn":360000}"#) == "Layer a: timerRotation.secondsPerTurn must not be greater than 359999")
    func interaction(_ json: String) -> String? { message { _ = try node(#"{"id":"a","type":"rectangle","interaction":\#(json)}"#) } }
    #expect(interaction(#"{"action":"start-timer"}"#) == "Layer a: missing interaction.targets")
    #expect(interaction(#"{"trigger":"timer-end","action":"back"}"#) == "Layer a: missing interaction.layer")
}

@Test func timerReferencesMustBeLayers() throws {
    func failure(_ layer: String) throws -> String? {
        let document = try decode(frames: frame("home", layer))
        return message { try Prototype.checkDestinations(of: document.nodes[0], in: document) }
    }
    #expect(try failure(button("b", y: 0, control("pause-timer", "x"))) == "Layer b: interaction.targets includes x, which is not a layer")
    #expect(try failure(button("b", y: 0, #"{"trigger":"timer-end","layer":"x","action":"back"}"#)) == "Layer b: interaction.layer x is not a layer")
    #expect(try failure(#"{"id":"h","type":"rectangle","timerRotation":{"timer":"x"}}"#) == "Layer h: timerRotation.timer x is not a layer")
}

// MARK: Playback

@Test func aStopwatchStartsPausesResumesAndResets() throws {
    let document = try watch()
    var player = started(document)
    #expect(shown(player, document, at: 5) == "00:00.00" && player.nextDue(in: document) == nil)
    #expect(press(&player, "start", at: 10, in: document) == .timer)
    #expect(shown(player, document, at: 12.5) == "00:02.50")
    #expect(press(&player, "pause", at: 13, in: document) == .timer)
    #expect(shown(player, document, at: 100) == "00:03.00" && player.nextDue(in: document) == nil)
    #expect(press(&player, "pause", at: 100, in: document) == nil)
    #expect(press(&player, "resume", at: 101, in: document) == .timer)
    #expect(press(&player, "resume", at: 101.5, in: document) == nil)
    #expect(shown(player, document, at: 102) == "00:04.00")
    #expect(press(&player, "reset", at: 103, in: document) == .timer)
    #expect(shown(player, document, at: 110) == "00:00.00" && player.nextDue(in: document) == nil)
    // Start is always from the start value.
    _ = press(&player, "start", at: 110, in: document)
    _ = press(&player, "start", at: 115, in: document)
    #expect(shown(player, document, at: 116) == "00:01.00")
}

@Test func aCountdownEndsOnceOnTime() throws {
    let document = try watch(#"{"direction":"down","from":60}"#, #"{"id":"go","type":"rectangle","y":400,"interaction":{"trigger":"timer-end","layer":"t","action":"navigate","destination":"done"}}"#)
    var player = started(document, at: 100)
    #expect(shown(player, document, at: 100) == "01:00" && player.nextDue(in: document) == 101)
    #expect(run(&player, to: 159.9, in: document).isEmpty)
    #expect(player.nextDue(in: document) == 160)
    // Late by a little: the value is exact, and the end comes once.
    #expect(run(&player, to: 160.2, in: document).count == 1 && player.current == "done")
    #expect(player.timers.isEmpty && run(&player, to: 300, in: document).isEmpty)
}

@Test func pausingResumingAndResettingMoveOrCancelTheEnd() throws {
    let document = try watch(#"{"direction":"down","from":10}"#, #"{"id":"end","type":"rectangle","y":400,"interaction":{"trigger":"timer-end","layer":"t","action":"toggle-visibility","targets":["end"]}}"#)
    var player = started(document)
    _ = press(&player, "pause", at: 4, in: document)
    #expect(run(&player, to: 50, in: document).isEmpty && shown(player, document, at: 50) == "00:06")
    _ = press(&player, "resume", at: 50, in: document)
    #expect(run(&player, to: 55.9, in: document).isEmpty)
    #expect(run(&player, to: 56, in: document) == [.toggle])
    #expect(shown(player, document, at: 56) == "00:00")
    // Over: nothing to resume or pause.
    #expect(press(&player, "resume", at: 60, in: document) == nil && press(&player, "pause", at: 60, in: document) == nil)
    #expect(run(&player, to: 100, in: document).isEmpty)
    _ = press(&player, "start", at: 100, in: document)
    _ = press(&player, "start", at: 105, in: document)
    #expect(run(&player, to: 114, in: document).isEmpty && run(&player, to: 115, in: document) == [.toggle])
    _ = press(&player, "start", at: 120, in: document)
    _ = press(&player, "reset", at: 125, in: document)
    #expect(run(&player, to: 200, in: document).isEmpty && shown(player, document, at: 200) == "00:10")
}

@Test func aFrameLeftAndReturnedToStartsItsTimersAnew() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"up"}"#), button("b", y: 0, #"{"action":"navigate","destination":"done","transition":{"type":"dissolve","duration":2}}"#)),
                              frame("done", button("back", y: 0, #"{"action":"back"}"#)))
    var player = started(document)
    _ = run(&player, to: 30, in: document)
    #expect(shown(player, document, at: 30) == "00:30")
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.timers.isEmpty)
    _ = run(&player, to: 32, in: document)
    player.finishTransition()
    // Back's transition takes two seconds; the clock starts after it.
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.current == "home" && shown(player, document, at: 33) == "00:00")
    #expect(shown(player, document, at: 37) == "00:03")
    player.cancel()
    #expect(player.timers.isEmpty)
    player.appear(at: 50, in: document)
    #expect(shown(player, document, at: 51) == "00:01")
}

@Test func anOverlaysTimersStopWithIt() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"up"}"#), button("b", y: 0, #"{"action":"open-overlay","destination":"sheet"}"#)),
                              frame("sheet", timer("u", #"{"direction":"down","from":5}"#, #","interaction":{"trigger":"timer-end","layer":"u","action":"close-overlay"}"#)))
    var player = started(document)
    _ = run(&player, to: 10, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(shown(player, document, at: 12, "u") == "00:03" && shown(player, document, at: 12) == "00:12")
    #expect(run(&player, to: 15, in: document).count == 1 && player.overlays.isEmpty)
    #expect(Set(player.timers.keys) == ["t"])
}

@Test func anEndDuringATransitionIsPerformedAfterItOnce() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"down","from":5}"#, #","interaction":{"trigger":"timer-end","layer":"t","action":"toggle-visibility","targets":["t"]}"#),
                                            button("b", y: 0, #"{"action":"open-overlay","destination":"sheet","transition":{"type":"dissolve","duration":3}}"#)), frame("sheet"))
    var player = started(document)
    _ = run(&player, to: 4, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(run(&player, to: 6, in: document).isEmpty)
    player.finishTransition()
    #expect(run(&player, to: 7, in: document) == [.toggle] && run(&player, to: 20, in: document).isEmpty)
}

@Test func aTimerWaitsForTheTransitionThatBringsItsFrameIn() throws {
    let document = try decode(frames: frame("home", button("b", y: 0, #"{"action":"navigate","destination":"done","transition":{"type":"dissolve","duration":2}}"#)),
                              frame("done", timer("t", #"{"direction":"up"}"#)))
    var player = started(document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.timers["t"]?.elapsed(at: 1) == 0 && player.timers["t"]?.elapsed(at: 3) == 1)
    #expect(player.timers["t"]?.paused(at: 1).elapsed(at: 9) == 0)
}

@Test func hiddenTimersWaitUntilShownAndCountOnWhenHidden() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"down","from":10}"#, #","visible":false,"interaction":{"trigger":"timer-end","layer":"t","action":"back"}"#),
                                            button("b", y: 0, #"{"action":"toggle-visibility","targets":["t"]}"#)))
    var player = started(document)
    _ = run(&player, to: 20, in: document)
    #expect(player.nextDue(in: document) == nil && player.timers["t"]?.isRunning == false)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(shown(player, document, at: 23) == "00:07" && player.nextDue(in: document) == 21)
    _ = run(&player, to: 24, in: document)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    // Hidden, only its end is worth waking up for.
    #expect(player.timers["t"]?.elapsed(at: 25) == 5 && player.nextDue(in: document) == 30)
    _ = player.click(at: Point(x: 10, y: 10), in: document)
    #expect(player.timers["t"]?.elapsed(at: 25) == 1)
}

@Test func aHiddenTimerCanBeStartedByAnAction() throws {
    let document = try watch()
    var hidden = document
    try hidden.update("t") { $0.visible = false }
    var player = started(hidden)
    #expect(press(&player, "start", at: 1, in: hidden) == .timer)
    #expect(player.timers["t"]?.elapsed(at: 3) == 2)
}

@Test func timersFitTheirTextInAutoLayout() throws {
    let document = try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"layout":{"direction":"horizontal"},"children":["#
        + timer("t", #"{"direction":"up","from":5999}"#) + #",{"id":"after","type":"rectangle","width":10,"height":10}]}"#)
    let player = started(document)
    func x(_ now: Double) -> Double? {
        DesignDocument(nodes: player.scene(in: document, sequencesAt: now) { text, _ in Size(width: Double(text.content.count) * 10, height: 20) }).node("after")?.x
    }
    // 99:59, then 100:00.
    #expect(x(0) == 50 && x(1) == 60)
    // The document itself is untouched.
    #expect(document.node("t")?.text?.content == "own")
}

/// Ten points a character.
private let tenWide: TextMeasure = { text, _ in Size(width: Double(text.content.count) * 10, height: 20) }

private func hits(_ player: PrototypePlayer, _ x: Double, _ y: Double = 10, in document: DesignDocument) -> String? {
    player.target(at: Point(x: x, y: y), in: document, measure: tenWide).responder?.node.id
}

/// A frame laying out a timer that shows 100:00 (its own text is "own", 30 wide) and what follows it.
private func row(_ id: String, _ more: String, _ fields: String = "") -> String {
    #"{"id":"\#(id)","type":"frame","width":400,"height":600,"layout":{"direction":"horizontal"}\#(fields),"children":["#
        + timer("t", #"{"direction":"up","from":6000}"#) + ",\(more)]}"
}

@Test func clicksReachAButtonWhereATimerMovedIt() throws {
    let document = try decode(frames: row("home", #"{"id":"go","type":"rectangle","x":30,"width":100,"height":40,"interaction":{"action":"navigate","destination":"home"},"states":{"hover":{"opacity":0.5}}}"#))
    var player = started(document)
    let shown = DesignDocument(nodes: player.scene(in: document, sequencesAt: 0, measure: tenWide)).node("go")
    #expect(shown?.x == 60)
    #expect(hits(player, 61, in: document) == "go" && hits(player, 159, in: document) == "go")
    #expect(hits(player, 35, in: document) == nil && hits(player, 161, in: document) == nil)
    #expect(player.target(at: Point(x: 159, y: 10), in: document, measure: tenWide).styled == "go")
    let missed = player.click(at: Point(x: 35, y: 10), in: document, measure: tenWide)
    #expect(missed == nil)
    let clicked = player.click(at: Point(x: 159, y: 10), in: document, measure: tenWide)
    #expect(clicked != nil)
}

@Test func clicksFollowTheTextAsTimePasses() throws {
    let document = try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"layout":{"direction":"horizontal"},"children":["#
        + timer("t", #"{"direction":"up","from":5999}"#) + #",{"id":"go","type":"rectangle","width":100,"height":40,"interaction":{"action":"back"}}]}"#)
    var player = started(document)
    // 99:59, then 100:00.
    #expect(hits(player, 55, in: document) == "go")
    player.advance(to: 1, in: document, measure: tenWide)
    #expect(hits(player, 55, in: document) == nil && hits(player, 159, in: document) == "go")
}

@Test func clicksReachAButtonWhereATextSequenceMovedIt() throws {
    let document = try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"layout":{"direction":"horizontal"},"children":[{"id":"s","type":"text","text":{"content":"own","sequence":{"items":["a","longer"]}}},{"id":"go","type":"rectangle","x":30,"width":100,"height":40,"interaction":{"action":"back"}}]}"#)
    var player = started(document)
    #expect(hits(player, 11, in: document) == "go")
    player.advance(to: 1, in: document, measure: tenWide)
    #expect(hits(player, 35, in: document) == nil && hits(player, 159, in: document) == "go")
}

@Test func clicksReachButtonsATogglePutInEachOthersPlace() throws {
    let toggle = #""width":100,"height":40,"interaction":{"action":"toggle-visibility","targets":["start","pause"]}"#
    let document = try decode(frames: row("home", #"{"id":"start","type":"rectangle","x":30,\#(toggle)},{"id":"pause","type":"rectangle","x":130,"visible":false,\#(toggle)}"#))
    var player = started(document)
    #expect(hits(player, 110, in: document) == "start")
    _ = player.click(at: Point(x: 110, y: 10), in: document, measure: tenWide)
    #expect(hits(player, 61, in: document) == "pause" && hits(player, 159, in: document) == "pause" && hits(player, 170, in: document) == nil)
    _ = player.click(at: Point(x: 110, y: 10), in: document, measure: tenWide)
    #expect(hits(player, 110, in: document) == "start")
}

@Test func clicksInAnOverlayFollowItsTimer() throws {
    // The overlay hugs its content: 30 + 100 wide in the document, 60 + 100 in playback.
    let document = try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"children":[{"id":"open","type":"rectangle","width":100,"height":40,"interaction":{"action":"open-overlay","destination":"menu","position":"below-trigger"}}]}"#,
        #"{"id":"menu","type":"frame","width":130,"height":40,"layout":{"direction":"horizontal"},"sizing":{"horizontal":"hug"},"children":["#
        + timer("t", #"{"direction":"up","from":6000}"#) + #",{"id":"go","type":"rectangle","x":30,"width":100,"height":40,"interaction":{"action":"close-overlay"}}]}"#)
    var player = started(document)
    let opened = player.click(at: Point(x: 10, y: 10), in: document, measure: tenWide)
    guard case .openOverlay = opened else { Issue.record("not opened"); return }
    #expect(hits(player, 35, 50, in: document) == nil && hits(player, 61, 50, in: document) == "go" && hits(player, 159, 50, in: document) == "go")
    #expect(player.target(at: Point(x: 161, y: 50), in: document, measure: tenWide).outside)
}

@Test func overlaysOpenBelowTheLayerWhereATimerMovedIt() throws {
    let menu = #"{"id":"menu","type":"frame","width":50,"height":50}"#
    func open(_ trigger: String) -> String {
        row("home", #"{"id":"go","type":"rectangle","x":30,"width":100,"height":40,"interaction":{\#(trigger)"action":"open-overlay","destination":"menu","position":"below-trigger"}}"#)
    }
    let clicked = try decode(frames: open(""), menu)
    var player = started(clicked)
    _ = player.click(at: Point(x: 159, y: 10), in: clicked, measure: tenWide)
    #expect(player.overlays.first?.trigger == Rect(x: 60, y: 0, width: 100, height: 40))
    let delayed = try decode(frames: open(#""trigger":"after-delay","delay":1,"#), menu)
    player = started(delayed)
    player.advance(to: 1, in: delayed, measure: tenWide)
    _ = player.next(in: delayed)
    #expect(player.overlays.first?.trigger == Rect(x: 60, y: 0, width: 100, height: 40))
}

@Test func anOverlayIsPlacedByTheSizeItsTimerGivesIt() throws {
    // The overlay is 130 wide in the document and 160 in playback.
    func document(_ position: String) throws -> DesignDocument {
        try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"children":[{"id":"open","type":"rectangle","x":300,"width":100,"height":40,"interaction":{"action":"open-overlay","destination":"menu","position":"\#(position)"}}]}"#,
            #"{"id":"menu","type":"frame","width":130,"height":40,"layout":{"direction":"horizontal"},"sizing":{"horizontal":"hug"},"children":["#
            + timer("t", #"{"direction":"up","from":6000}"#) + #",{"id":"go","type":"rectangle","x":30,"width":100,"height":40,"interaction":{"action":"close-overlay"}}]}"#)
    }
    for (position, x, y) in [("below-trigger", 240.0, 50.0), ("center", 120, 290), ("bottom", 120, 570)] {
        let document = try document(position)
        var player = started(document)
        _ = player.click(at: Point(x: 310, y: 10), in: document, measure: tenWide)
        let menu = player.scene(in: document, sequencesAt: 0, measure: tenWide).last
        #expect(menu?.id == "menu" && menu?.x == x && menu?.width == 160)
        #expect(hits(player, x + 61, y, in: document) == "go" && hits(player, x + 159, y, in: document) == "go")
    }
}

@Test func scrollingReachesTheEndOfContentATimerMoved() throws {
    // 30 + 400 in the document, 60 + 400 in playback.
    let document = try decode(frames: row("home", #"{"id":"wide","type":"rectangle","x":30,"width":400,"height":40}"#, #","scroll":"horizontal""#))
    var player = started(document)
    let moved = player.scroll(by: Point(x: 1000, y: 0), at: Point(x: 10, y: 10), in: document, measure: tenWide)
    #expect(moved && player.scrollOffsets["home"]?.x == 60)
}

@Test func framesWithoutTimersOrSequencesAreHitWhereTheyStand() throws {
    // The stored position differs from what the layout would give, and stays.
    let document = try decode(frames: #"{"id":"home","type":"frame","width":400,"height":600,"layout":{"direction":"horizontal"},"children":[{"id":"go","type":"rectangle","x":200,"width":100,"height":40,"interaction":{"action":"back"}}]}"#)
    let player = started(document)
    #expect(hits(player, 210, in: document) == "go" && hits(player, 10, in: document) == nil)
}

@Test func handsFollowTheirTimer() throws {
    let document = try watch(stopwatch, #"{"id":"hand","type":"rectangle","y":400,"timerRotation":{"timer":"t","secondsPerTurn":60}}"#,
                             #"{"id":"minute","type":"rectangle","y":400,"timerRotation":{"timer":"t","secondsPerTurn":3600}}"#,
                             #"{"id":"lost","type":"rectangle","y":400,"timerRotation":{"timer":"gone","secondsPerTurn":60}}"#)
    var player = started(document)
    let hands = player.hands(in: document)
    #expect(Set(hands.keys) == ["hand", "minute"] && hands["hand"]?.angle(at: 9) == 0)
    _ = press(&player, "start", at: 10, in: document)
    #expect(player.hands(in: document)["hand"]?.angle(at: 25) == .pi / 2)
    _ = press(&player, "pause", at: 25, in: document)
    let paused = player.hands(in: document)
    #expect(paused["hand"]?.angle(at: 99) == .pi / 2 && abs(paused["minute"]!.angle(at: 99) - .pi / 120) < 1e-12)
    _ = press(&player, "reset", at: 100, in: document)
    #expect(player.hands(in: document)["hand"]?.angle(at: 200) == 0)
}

@Test func aCountdownsHandTurnsBackToZero() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"down","from":30}"#), #"{"id":"hand","type":"rectangle","y":400,"timerRotation":{"timer":"t"}}"#))
    let hand = try #require(started(document).hands(in: document)["hand"])
    #expect(hand.angle(at: 0) == .pi && hand.angle(at: 15) == .pi / 2 && hand.angle(at: 40) == 0)
}

@Test func aTimerDeletedDuringPlaybackDoesNothingMore() throws {
    let document = try watch(#"{"direction":"down","from":10}"#, #"{"id":"hand","type":"rectangle","y":400,"timerRotation":{"timer":"t"},"interaction":{"trigger":"timer-end","layer":"t","action":"toggle-visibility","targets":["hand"]}}"#)
    for change: (inout DesignDocument) throws -> Void in [{ try $0.delete(["t"]) }, { try $0.update("t") { $0.text?.timer = nil } }] {
        var player = started(document), edited = document
        try change(&edited)
        #expect(player.hands(in: edited).isEmpty)
        #expect(press(&player, "pause", at: 2, in: edited) == nil)
        #expect(run(&player, to: 10, in: edited).isEmpty)
    }
}

@Test func timersAndSequencesPlaySideBySide() throws {
    let document = try decode(frames: frame("home", timer("t", #"{"direction":"up"}"#),
                                            #"{"id":"s","type":"text","text":{"content":"own","sequence":{"items":["a","b"],"interval":2}}}"#))
    let player = started(document)
    #expect(shown(player, document, at: 1) == "00:01" && shown(player, document, at: 1, "s") == "a" && shown(player, document, at: 2, "s") == "b")
}

// MARK: Components

/// A main component with a text layer and a hand that follows it, and an instance.
private func clock(_ text: (inout DesignText) -> Void) -> DesignDocument {
    var main = DesignNode(id: "m", type: .frame)
    main.component = true
    var label = DesignNode(id: "t", type: .text)
    label.text = DesignText(content: "own")
    text(&label.text!)
    var hand = DesignNode(id: "h", type: .rectangle)
    hand.timerRotation = TimerRotation(timer: "t", secondsPerTurn: 60)
    main.children = [label, hand]
    var existing: Set<String> = ["m", "t", "h"]
    return DesignDocument(nodes: [main, ComponentSync.makeInstance(of: main, existing: &existing)])
}

@Test func anInstancesHandFollowsTheInstancesTimer() {
    let document = clock { $0.timer = TextTimer(direction: .up) }
    let root = document.nodes[1]
    #expect(root.children[0].text?.timer == TextTimer(direction: .up))
    #expect(root.children[1].timerRotation == TimerRotation(timer: root.children[0].id, secondsPerTurn: 60))
    #expect(root.children[1].overrides.isEmpty)
}

private func edit(_ document: inout DesignDocument, _ change: (inout DesignDocument) throws -> Void) rethrows {
    let old = document
    try change(&document)
    ComponentSync.reconcile(old: old, new: &document)
}

@Test func anInstanceNeverHoldsBothATimerAndASequence() throws {
    // Overriding what plays in an instance, then changing what plays in its main component.
    var document = clock { $0.sequence = TextSequence(items: ["1"]) }
    let label = document.nodes[1].children[0].id
    try edit(&document) { try $0.update(label) { $0.text?.sequence = TextSequence(items: ["2"]) } }
    #expect(document.node(label)?.overrides == ["text.sequence"])
    try edit(&document) { try $0.update("t") { $0.text?.sequence = nil; $0.text?.timer = TextTimer(direction: .up) } }
    #expect(document.node(label)?.text?.sequence?.items == ["2"] && document.node(label)?.text?.timer == nil)
    #expect(try DesignDocument.decode(try document.encoded()) == document)
    // Without an override it follows, whichever way it changes.
    var plain = clock { $0.sequence = TextSequence(items: ["1"]) }
    let copy = plain.nodes[1].children[0].id
    try edit(&plain) { try $0.update("t") { $0.text?.sequence = nil; $0.text?.timer = TextTimer(direction: .up) } }
    #expect(plain.node(copy)?.text?.sequence == nil && plain.node(copy)?.text?.timer == TextTimer(direction: .up))
    try edit(&plain) { try $0.update("t") { $0.text?.timer = nil; $0.text?.sequence = TextSequence(items: ["1"]) } }
    #expect(plain.node(copy)?.text?.sequence?.items == ["1"] && plain.node(copy)?.text?.timer == nil)
}

@Test func aChangedHandIsAnOverrideAndComingBackIsNot() throws {
    var document = clock { $0.timer = TextTimer(direction: .up) }
    let (label, hand) = (document.nodes[1].children[0].id, document.nodes[1].children[1].id)
    try edit(&document) { try $0.update(hand) { $0.timerRotation?.secondsPerTurn = 3600 } }
    #expect(document.node(hand)?.overrides == ["timerRotation"])
    try edit(&document) { try $0.update(hand) { $0.timerRotation = TimerRotation(timer: label, secondsPerTurn: 60) } }
    #expect(document.node(hand)?.overrides == [])
    // An edit of the main component reaches it, pointing at the instance's own timer.
    try edit(&document) { try $0.update("h") { $0.timerRotation = TimerRotation(timer: "t", secondsPerTurn: 12) } }
    #expect(document.node(hand)?.timerRotation == TimerRotation(timer: label, secondsPerTurn: 12))
}

@Test func switchingVariantsKeepsACarriedHandOnItsTimer() throws {
    func variant(_ id: String, _ value: String) -> DesignNode {
        var main = clock { $0.timer = TextTimer(direction: .up) }.nodes[0]
        main.id = id
        main.variant = ["State": value]
        main.children[0].id = id + "t"
        main.children[0].name = "Time"
        main.children[1].id = id + "h"
        main.children[1].name = "Hand"
        main.children[1].timerRotation = TimerRotation(timer: id + "t", secondsPerTurn: 60)
        return main
    }
    var set = DesignNode(id: "s", type: .frame)
    set.componentSet = ["State"]
    set.children = [variant("a", "On"), variant("b", "Off")]
    var existing = DesignDocument(nodes: [set]).allIDs()
    var instance = ComponentSync.makeInstance(of: set.children[0], existing: &existing)
    instance.id = "i"
    var document = DesignDocument(nodes: [set, instance])
    let (time, hand) = (instance.children[0].id, instance.children[1].id)
    try ComponentVariants.switchInstances(["i"], to: ["State": "Off"], in: &document)
    #expect(document.node(hand)?.timerRotation == TimerRotation(timer: time, secondsPerTurn: 60))
    try edit(&document) { try $0.update(hand) { $0.timerRotation?.secondsPerTurn = 5 } }
    try ComponentVariants.switchInstances(["i"], to: ["State": "On"], in: &document)
    #expect(document.node(hand)?.timerRotation == TimerRotation(timer: time, secondsPerTurn: 5))
}

@Test func copiesFollowTheirOwnTimersAndLoseMissingOnes() throws {
    var document = try watch(stopwatch, #"{"id":"hand","type":"rectangle","y":400,"timerRotation":{"timer":"t","secondsPerTurn":60}}"#)
    let everywhere = Rect(x: -10_000, y: -10_000, width: 20_000, height: 20_000)
    let both = try LayerClipboard(copying: ["home"], from: document)
    let ids = try both.paste(into: &document, frame: nil, visible: everywhere, step: 1, related: [])
    let copy = try #require(document.node(ids[0]))
    #expect(copy.children[0].id != "t")
    #expect(copy.children.last?.timerRotation == TimerRotation(timer: copy.children[0].id, secondsPerTurn: 60))
    #expect(copy.children[1].interactions == [DesignInteraction(.timer(.start, targets: [copy.children[0].id]))])
    let alone = try LayerClipboard(copying: ["hand", "start"], from: document)
    let here = try alone.paste(into: &document, frame: nil, visible: everywhere, step: 1, related: [])
    #expect(here.compactMap { document.node($0)?.timerRotation }.map(\.timer) == ["t"])
    var other = DesignDocument()
    let there = try alone.paste(into: &other, frame: nil, visible: everywhere, step: 1, related: [])
    #expect(there.allSatisfy { other.node($0)?.timerRotation == nil && other.node($0)?.interactions.isEmpty == true })
}
