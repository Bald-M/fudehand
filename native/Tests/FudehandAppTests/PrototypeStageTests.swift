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
