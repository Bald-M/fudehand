import AppKit
import FudehandCore
import Testing
@testable import FudehandApp

/// Started animations and timed interactions in the prototype window (#269).

@Test @MainActor func startedAnimationsWaitPlayRestartAndGo() throws {
    var node = DesignNode(id: "a", type: .rectangle)
    node.animation = LayerAnimation(type: .fadeIn)
    let renderer = DesignRenderer()
    renderer.sync([node])
    let player = LayerAnimationPlayer(renderer: renderer)
    let layer = try #require(renderer.layer(for: "a"))
    func run(_ start: Double?) -> [String: AnimationRun] { ["a": AnimationRun(animation: node.animation!, start: start, frame: "f")] }
    let now = CACurrentMediaTime()
    player.sync(run(nil))
    // Waiting: it begins far in the future, and its backwards fill shows the starting state.
    let waiting = try #require(layer.animation(forKey: LayerAnimationPlayer.key))
    #expect(waiting.beginTime > now + 1000 && waiting.fillMode == .backwards)
    player.sync(run(now))
    #expect(layer.animation(forKey: LayerAnimationPlayer.key)?.beginTime == now)
    player.sync(run(now + 1))
    #expect(layer.animation(forKey: LayerAnimationPlayer.key)?.beginTime == now + 1)
    player.sync([:])
    #expect(layer.animation(forKey: LayerAnimationPlayer.key) == nil)
}

@Test @MainActor func theStagePerformsTimedInteractionsUntilItsWindowCloses() async throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":14,"nodes":[
      {"id":"a","type":"frame","interaction":{"trigger":"after-delay","delay":0.05,"action":"navigate","destination":"b","transition":{"type":"dissolve","duration":0.05}}},
      {"id":"b","type":"frame","children":[{"id":"bar","type":"rectangle","animation":{"type":"fade-in","duration":0.05},
        "interaction":{"trigger":"animation-end","layer":"bar","action":"navigate","destination":"c"}}]},
      {"id":"c","type":"frame","interaction":{"trigger":"after-delay","delay":0.3,"action":"navigate","destination":"a"}}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    var shown: [String] = []
    stage.moved = { shown.append($0) }
    stage.show(document, request: PrototypeRequest(start: "a", token: 1))
    window.contentView = stage
    for _ in 0..<200 where shown.last != "c" { try await Task.sleep(for: .milliseconds(20)) }
    // The start is reported after the view update it came with, so when it comes in between is left open.
    #expect(shown.filter { $0 != "a" } == ["b", "c"])
    window.contentView = nil
    let left = shown
    try await Task.sleep(for: .milliseconds(500))
    #expect(shown == left)
}

@Test @MainActor func anOverlayFramesOwnAnimationOutlastsItsOpeningTransition() async throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":14,"nodes":[
      {"id":"a","type":"frame","interaction":{"trigger":"after-delay","delay":0.05,"action":"open-overlay","destination":"menu","transition":{"type":"dissolve","duration":0.05}}},
      {"id":"menu","type":"frame","animation":{"type":"spin"}}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(document, request: PrototypeRequest(start: "a", token: 1))
    window.contentView = stage
    for _ in 0..<200 where stage.shown.layer(for: "menu")?.animation(forKey: "overlay.opacity") == nil { try await Task.sleep(for: .milliseconds(5)) }
    for _ in 0..<200 where stage.shown.layer(for: "menu")?.animation(forKey: "overlay.opacity") != nil { try await Task.sleep(for: .milliseconds(20)) }
    let layer = try #require(stage.shown.layer(for: "menu"))
    #expect(layer.animation(forKey: "overlay.opacity") == nil && layer.animation(forKey: LayerAnimationPlayer.key) != nil)
    window.contentView = nil
}

@Test @MainActor func clickingPlaysTheTargetsAnimationFromTheStart() throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":14,"nodes":[{"id":"home","type":"frame","width":100,"height":100,"children":[
      {"id":"bar","type":"rectangle","y":60,"width":10,"height":10,"animation":{"type":"fade-in","duration":5,"start":"interaction"}},
      {"id":"button","type":"rectangle","width":50,"height":50,"interaction":{"action":"play-animation","targets":["bar"]}}]}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(document, request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    defer { window.contentView = nil }
    func click() throws -> CFTimeInterval {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 20, y: 80), modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { stage.mouseDown(with: event) } else { stage.mouseUp(with: event) }
        }
        return try #require(stage.shown.layer(for: "bar")?.animation(forKey: LayerAnimationPlayer.key)).beginTime
    }
    let first = try click()
    #expect(first <= CACurrentMediaTime())
    #expect(try click() > first)
}

@Test @MainActor func clickingPlaysAProgressWhoseEndNavigates() async throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":18,"nodes":[{"id":"home","type":"frame","width":100,"height":100,"children":[
      {"id":"bar","type":"rectangle","y":60,"width":80,"height":10,"animation":{"type":"progress","duration":0.3,"start":"interaction"},
        "interaction":{"trigger":"animation-end","layer":"bar","action":"navigate","destination":"done"}},
      {"id":"button","type":"rectangle","width":50,"height":50,"interaction":{"action":"play-animation","targets":["bar"]}}]},
      {"id":"done","type":"frame"}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    var shown: [String] = []
    stage.moved = { shown.append($0) }
    stage.show(document, request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    defer { window.contentView = nil }
    func run() -> CAAnimation? { stage.shown.layer(for: "bar")?.mask?.animation(forKey: LayerAnimationPlayer.key) }
    // Until it is played it waits at its start, and the animation's end goes nowhere.
    let waiting = try #require(run())
    #expect(waiting.beginTime > CACurrentMediaTime() + 1000 && waiting.fillMode == .backwards)
    func click() throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 20, y: 80), modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { stage.mouseDown(with: event) } else { stage.mouseUp(with: event) }
        }
    }
    try click()
    let first = try #require(run()).beginTime
    #expect(first <= CACurrentMediaTime())
    // Clicking again plays it from its start.
    try click()
    #expect(try #require(run()).beginTime > first)
    for _ in 0..<200 where shown.last != "done" { try await Task.sleep(for: .milliseconds(20)) }
    #expect(shown.last == "done")
}

/// Timers and clock hands in the prototype window (#272).

@Test @MainActor func handsTurnPauseResetAndEndWithTheirTimer() throws {
    let renderer = DesignRenderer()
    renderer.sync([DesignNode(id: "hand", type: .rectangle)])
    let player = LayerAnimationPlayer(renderer: renderer)
    let layer = try #require(renderer.layer(for: "hand"))
    func turn() throws -> CABasicAnimation { try #require(layer.animation(forKey: LayerAnimationPlayer.timerKey) as? CABasicAnimation) }
    let now = CACurrentMediaTime()
    func hand(_ run: TimerRun, _ seconds: Double = 60) -> [String: TimerHand] { ["hand": TimerHand(run: run, secondsPerTurn: seconds)] }
    let up = TextTimer(direction: .up), down = TextTimer(direction: .down, from: 30)
    // Standing still at a quarter turn.
    player.sync([:], hands: hand(TimerRun(timer: up, elapsed: 15, frame: "f")))
    var animation = try turn()
    #expect(animation.keyPath == "transform.rotation.z" && animation.fromValue as? Double == .pi / 2 && animation.toValue as? Double == .pi / 2)
    #expect(animation.isRemovedOnCompletion == false && animation.fillMode == .both)
    // Running on from there: a turn a minute, forever.
    player.sync([:], hands: hand(TimerRun(timer: up, elapsed: 15, since: now, frame: "f")))
    animation = try turn()
    #expect(animation.fromValue as? Double == .pi / 2 && animation.toValue as? Double == 2.5 * .pi)
    #expect(animation.duration == 60 && animation.repeatCount == .infinity && animation.beginTime == now)
    // Counting down it turns back, and stays where it ends.
    player.sync([:], hands: hand(TimerRun(timer: down, elapsed: 15, since: now, frame: "f")))
    animation = try turn()
    #expect(animation.fromValue as? Double == .pi / 2 && animation.toValue as? Double == 0 && animation.duration == 15)
    #expect(animation.repeatCount == 0 && animation.fillMode == .both && !animation.isRemovedOnCompletion)
    player.sync([:], hands: [:])
    #expect(layer.animation(forKey: LayerAnimationPlayer.timerKey) == nil)
    player.sync([:], hands: hand(TimerRun(timer: up, frame: "f")))
    player.stop()
    #expect(layer.animation(forKey: LayerAnimationPlayer.timerKey) == nil)
}

@Test @MainActor func clickingRunsAndHoldsATimerAndItsHand() async throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":19,"nodes":[{"id":"home","type":"frame","width":100,"height":100,"children":[
      {"id":"t","type":"text","x":60,"y":0,"text":{"content":"own","timer":{"direction":"up","format":"mm:ss.SS","start":"interaction"}}},
      {"id":"hand","type":"rectangle","x":60,"y":60,"width":10,"height":10,"timerRotation":{"timer":"t"}},
      {"id":"start","type":"rectangle","width":50,"height":50,"interaction":{"action":"start-timer","targets":["t"]}},
      {"id":"pause","type":"rectangle","y":50,"width":50,"height":50,"interaction":{"action":"pause-timer","targets":["t"]}}]}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(document, request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    func click(_ y: Double) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 20, y: y), modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { stage.mouseDown(with: event) } else { stage.mouseUp(with: event) }
        }
    }
    func turn() -> CABasicAnimation? { stage.shown.layer(for: "hand")?.animation(forKey: LayerAnimationPlayer.timerKey) as? CABasicAnimation }
    func text() -> String? { (stage.shown.contentLayer(for: "t") as? TextLayer)?.attributed.string }
    #expect(text() == "00:00.00" && turn()?.fromValue as? Double == turn()?.toValue as? Double)
    try click(80)
    for _ in 0..<200 where text() == "00:00.00" { try await Task.sleep(for: .milliseconds(10)) }
    #expect(text() != "00:00.00" && turn()?.repeatCount == .infinity)
    try click(20)
    let held = text()
    try await Task.sleep(for: .milliseconds(100))
    #expect(text() == held && turn()?.repeatCount == 0 && turn()?.fromValue as? Double != 0)
    window.contentView = nil
    #expect(stage.shown.layer(for: "hand")?.animation(forKey: LayerAnimationPlayer.timerKey) == nil)
}

@Test @MainActor func aTimerThatEndedBeforeAClickShowsItsEnd() throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":19,"nodes":[{"id":"home","type":"frame","width":100,"height":100,"children":[
      {"id":"t","type":"text","text":{"content":"own","timer":{"direction":"down","from":0.05}}}]}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(document, request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    defer { window.contentView = nil }
    // The main thread is busy past the end, so the click comes before the timer that would draw it.
    Thread.sleep(forTimeInterval: 0.1)
    let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: 90, y: 5), modifierFlags: [], timestamp: 0,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    stage.mouseUp(with: event)
    #expect((stage.shown.contentLayer(for: "t") as? TextLayer)?.attributed.string == "00:00")
}

@Test @MainActor func clickingReachesAButtonWhereATimerMovedIt() throws {
    let document = try DesignDocument.decode(Data("""
    {"format":"fudehand.design","version":19,"nodes":[{"id":"home","type":"frame","width":400,"height":100,"layout":{"direction":"horizontal"},"children":[
      {"id":"t","type":"text","text":{"content":"o","timer":{"direction":"up","from":6000}}},
      {"id":"button","type":"rectangle","width":50,"height":50,"interaction":{"action":"toggle-visibility","targets":["mark"]}},
      {"id":"mark","type":"rectangle","width":10,"height":10}]}]}
    """.utf8))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(document, request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    defer { window.contentView = nil }
    func click(x: CGFloat) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: 80), modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { stage.mouseDown(with: event) } else { stage.mouseUp(with: event) }
        }
    }
    let button = try #require(stage.shown.layer(for: "button"))
    // The timer shows 100:00, wider than the text layer's own text.
    #expect(button.frame.minX > 20)
    try click(x: button.frame.minX - 2)
    #expect(stage.shown.layer(for: "mark")?.isHidden == false)
    try click(x: button.frame.maxX - 2)
    #expect(stage.shown.layer(for: "mark")?.isHidden != false)
}
