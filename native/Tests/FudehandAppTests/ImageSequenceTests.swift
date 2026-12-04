import AppKit
import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

/// 8 × 8, two frames of 0.07 s and 0.25 s that play forever.
private let loopingGIF = Data(base64Encoded: "R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQFBwABACwAAAAACAAIAAAIGwABCAQQoGCAgQQNIjR4cCDDhQodRhT4UGLBgAAh+QQFGQACACwEAAAABAAEAIH/AAAA/wAAAAAAAAAICQADCBxIsGCAgAA7")!

private func svg(_ color: String, width: Int = 20) -> Data {
    Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="\##(width)" height="20"><rect width="\##(width)" height="20" fill="\##(color)"/></svg>"##.utf8)
}

private func picture(_ items: [Data], durations: [Double], loop: Bool = true) -> DesignNode {
    var node = DesignNode(id: "p", type: .image, x: 10, y: 10, width: 40, height: 20)
    let sequence = ImageSequence(items: zip(items, durations).map { .init(data: $0, duration: $1) }, loop: loop)
    node.image = DesignImage(data: items[0], fit: .fit, sequence: sequence)
    return node
}

@MainActor private func makeStore() -> FudehandStore {
    FudehandStore(defaults: UserDefaults(suiteName: "fudehand-tests-\(UUID().uuidString)")!)
}

@Test @MainActor func aSequencePlaysItsImagesOverTheLayerAndStopsWithIt() throws {
    let renderer = DesignRenderer()
    let player = LayerAnimationPlayer(renderer: renderer)
    var frame = DesignNode(id: "f", type: .frame, width: 100, height: 40)
    frame.children = [picture([svg("#FF0000"), svg("#00FF00"), svg("#0000FF", width: 60)], durations: [0.25, 0.5, 0.25])]
    frame.children[0].animation = LayerAnimation(type: .move)
    renderer.sync([frame])
    let layer = try #require(renderer.contentLayer(for: "p"))
    let still = layer.contents as! CGImage
    let before = CACurrentMediaTime()
    player.start(frame)

    let animation = try #require(layer.animation(forKey: LayerAnimationPlayer.sequenceKey) as? CAKeyframeAnimation)
    #expect(animation.keyPath == "contents" && animation.calculationMode == .discrete)
    #expect(animation.keyTimes == [0, 0.25, 0.75, 1] && animation.duration == 1 && animation.values?.count == 3)
    #expect(animation.repeatCount == .infinity && animation.beginTime >= before)
    // It runs beside the layer's own animation, and the scaling applies to each image.
    #expect(layer.animation(forKey: LayerAnimationPlayer.key) != nil)
    #expect(layer.contentsGravity == .resizeAspect)
    // The layer itself still holds the first image.
    #expect(layer.contents as! CGImage === still)

    player.stop()
    #expect(layer.animationKeys() == nil)
    // Coming back starts it anew.
    player.start(frame)
    #expect(layer.animation(forKey: LayerAnimationPlayer.sequenceKey) != nil)
}

/// In the prototype window a sequence plays while its frame is on show, and starts over when playback comes back to it.
@Test @MainActor func aSequenceStopsWhenItsFrameLeavesAndStartsOverOnReturn() async throws {
    var home = DesignNode(id: "home", type: .frame, width: 100, height: 100)
    home.children = [picture([svg("#FF0000"), svg("#00FF00")], durations: [0.1, 0.1])]
    home.interactions = [DesignInteraction(.navigate(destination: "away", transition: PrototypeTransition(type: .none)), trigger: .delay(0.05))]
    var away = DesignNode(id: "away", type: .frame, width: 100, height: 100)
    away.interactions = [DesignInteraction(.navigate(destination: "home", transition: PrototypeTransition(type: .none)), trigger: .delay(0.05))]
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let stage = PrototypeStageView()
    stage.show(DesignDocument(nodes: [home, away]), request: PrototypeRequest(start: "home", token: 1))
    window.contentView = stage
    defer { window.contentView = nil }
    func start() -> CFTimeInterval? { stage.shown.contentLayer(for: "p")?.animation(forKey: LayerAnimationPlayer.sequenceKey)?.beginTime }
    let first = try #require(start())
    for _ in 0..<1000 where start() != nil { try await Task.sleep(for: .milliseconds(2)) }
    #expect(start() == nil)
    for _ in 0..<1000 where start() == nil { try await Task.sleep(for: .milliseconds(2)) }
    #expect(try #require(start()) > first)
}

@Test @MainActor func aSequenceThatDoesNotLoopStaysOnItsLastImage() throws {
    let renderer = DesignRenderer()
    let node = picture([svg("#FF0000"), svg("#00FF00")], durations: [0.1, 0.1], loop: false)
    renderer.sync([node])
    let player = LayerAnimationPlayer(renderer: renderer)
    player.start(node)
    let animation = try #require(renderer.contentLayer(for: "p")?.animation(forKey: LayerAnimationPlayer.sequenceKey))
    #expect(animation.repeatCount == 1 && animation.fillMode == .forwards && !animation.isRemovedOnCompletion)
}

@Test @MainActor func movesShiftTheLayerAndAOneWayMoveStays() throws {
    func parts(_ change: (inout LayerAnimation) -> Void) throws -> (group: CAAnimationGroup, part: CAPropertyAnimation) {
        var animation = LayerAnimation(type: .move)
        change(&animation)
        let layer = CALayer()
        LayerAnimationPlayer.add(animation, to: layer, at: 1)
        let group = try #require(layer.animation(forKey: LayerAnimationPlayer.key) as? CAAnimationGroup)
        return (group, try #require(group.animations?.first as? CAPropertyAnimation))
    }
    let back = try parts { $0.direction = .up; $0.distance = 30 }
    let values = try #require((back.part as? CAKeyframeAnimation)?.values as? [NSValue])
    #expect(back.part.keyPath == "position" && back.part.isAdditive && values.map(\.pointValue) == [.zero, CGPoint(x: 0, y: -30), .zero])
    #expect(back.group.repeatCount == .infinity && back.group.duration == 2 && back.group.timingFunction == nil)

    let once = try parts { $0.direction = .right; $0.alternate = false; $0.repeatCount = 1; $0.easing = .linear }
    let basic = try #require(once.part as? CABasicAnimation)
    #expect((basic.fromValue as? NSValue)?.pointValue == .zero && (basic.toValue as? NSValue)?.pointValue == CGPoint(x: 100, y: 0) && basic.isAdditive)
    #expect(once.group.fillMode == .both && !once.group.isRemovedOnCompletion && once.group.timingFunction != nil)
}

@Test @MainActor func snapshotsShowTheFirstImageOfASequence() throws {
    var node = picture([svg("#FF0000"), svg("#00FF00")], durations: [0.1, 0.1])
    let playing = try DesignRenderer.snapshotPNG(node, scale: 1)
    node.image = DesignImage(data: svg("#FF0000"), fit: .fit)
    #expect(try DesignRenderer.snapshotPNG(node, scale: 1) == playing)
}

@Test @MainActor func longSVGSequencesAreRasterizedWithinThePixelLimit() throws {
    var node = picture([svg("#FF0000"), svg("#00FF00")], durations: [0.1, 0.1])
    node.width = 800
    node.height = 800
    let renderer = DesignRenderer()
    renderer.sync([node])
    let layer = try #require(renderer.contentLayer(for: "p") as? ImageLayer)
    let pixels = layer.images(of: node.image!.sequence!, maximumPixels: 1 << 16).reduce(0) { $0 + $1.width * $1.height }
    #expect(pixels <= (1 << 16) + 4 * 256 && pixels > 1 << 15)
}

@Test @MainActor func mixedSequencesGiveTheSVGsOnlyThePixelsTheBitmapsLeave() throws {
    func png(_ side: Int) -> Data {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }
    func pixels(_ bitmap: Int) throws -> (total: Int, svg: CGImage) {
        var node = picture([png(bitmap), svg("#FF0000")], durations: [0.1, 0.1])
        node.width = 800
        node.height = 800
        let renderer = DesignRenderer()
        renderer.sync([node])
        let layer = try #require(renderer.contentLayer(for: "p") as? ImageLayer)
        let images = layer.images(of: node.image!.sequence!, maximumPixels: 1 << 16)
        return (images.reduce(0) { $0 + $1.width * $1.height }, images[1])
    }
    // A bitmap of 3/4 of the limit leaves the SVG the last quarter, not half of the whole limit.
    let mixed = try pixels(221)
    #expect(mixed.total <= (1 << 16) + 256 && mixed.svg.width * mixed.svg.height > 1 << 13)
    // A bitmap that fills the limit still leaves the SVG drawn, at its smallest.
    let full = try pixels(256)
    #expect(full.total <= (1 << 16) + 1 && full.svg.width == 1)
    var color: [UInt8] = [0, 0, 0, 0]
    let context = CGContext(data: &color, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(full.svg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    #expect(color[0] > 200 && color[3] == 255)
}

@Test @MainActor func thePanelAndTheAgentEditTheSameSequence() async throws {
    let store = makeStore()
    let red = svg("#FF0000"), green = svg("#00FF00")
    _ = try await store.handleControl(.createNode(parent: nil, index: nil, node: JSONObject([
        "id": "p", "type": "image", "image": ["data": red.base64EncodedString(), "fit": "fit"],
    ])))
    // Adding keeps the still image as the first item; a GIF adds its frames with their durations.
    store.addSequenceImages("p", [green, loopingGIF])
    let items = try #require(store.editor.document.node("p")?.image?.sequence?.items)
    #expect(items.map(\.duration) == [0.1, 0.1, 0.07, 0.25] && items[0].data == red && items[1].data == green)
    #expect(store.editor.document.node("p")?.image?.fit == .fit)

    let read = try #require(try await store.handleControl(.getNode("p")) as? [String: Any])
    let sequence = try #require((read["image"] as? [String: Any])?["sequence"] as? [String: Any])
    let listed = try #require(sequence["items"] as? [[String: Any]])
    #expect(listed[0]["data"] as? String == "<image 1: \(red.count) bytes>")
    _ = try await store.handleControl(.updateNode("p", changes: JSONObject(["image": ["sequence": ["items": [listed[1], listed[0]], "loop": false]]])))
    #expect(store.editor.document.node("p")?.image?.sequence == ImageSequence(items: [.init(data: green), .init(data: red)], loop: false))

    // Each change is one undo step.
    store.undo()
    #expect(store.editor.document.node("p")?.image?.sequence?.items == items)
    store.undo()
    #expect(store.editor.document.node("p")?.image == DesignImage(data: red, fit: .fit))

    // Replacing with a GIF replaces the picture by its frames and keeps the scaling; with a still image, by that image.
    store.replaceImage("p", with: loopingGIF)
    #expect(store.editor.document.node("p")?.image?.sequence?.items.map(\.duration) == [0.07, 0.25])
    #expect(store.editor.document.node("p")?.image?.fit == .fit)
    store.replaceImage("p", with: green)
    #expect(store.editor.document.node("p")?.image == DesignImage(data: green, fit: .fit))

    // Too many images are refused with an alert, and nothing changes.
    store.addSequenceImages("p", Array(repeating: red, count: ImageSequence.maximumItems))
    #expect(store.alert == "An image sequence holds up to 240 images, 20 MB, and 64 megapixels in total.")
    #expect(store.editor.document.node("p")?.image == DesignImage(data: green, fit: .fit))
}
