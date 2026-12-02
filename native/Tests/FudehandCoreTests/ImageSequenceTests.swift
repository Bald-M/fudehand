import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import FudehandCore

/// 8 × 8, two frames of 0.07 s and 0.25 s that play forever: the left half red on a transparent background, then a 4 × 4 green patch
/// added at the top right (stored as a partial frame).
private let loopingGIF = "R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQFBwABACwAAAAACAAIAAAIGwABCAQQoGCAgQQNIjR4cCDDhQodRhT4UGLBgAAh+QQFGQACACwEAAAABAAEAIH/AAAA/wAAAAAAAAAICQADCBxIsGCAgAA7"
/// Two full frames of the same pictures that play once.
private let onceGIF = "R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH5BAkHAAEALAAAAAAIAAgAAAgbAAEIBBCgYICBBA0iNHhwIMOFCh1GFPhQYsGAACH5BAkZAAIALAAAAAAIAAgAgf8AAAD/AAAAAAAAAAgeAAEIBBCgYICBBA0iNHhwIEOEAiIKgCiRYkSLAgICADs="
private let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>"#.utf8)

private func png(_ side: Int, gray: CGFloat = 0) -> Data {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(gray: gray, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    CGImageDestinationFinalize(destination)
    return data as Data
}

private func layer(_ sequence: [String: Any], data: Data? = nil, extra: [String: Any] = [:]) throws -> DesignNode {
    var image: [String: Any] = ["sequence": sequence]
    if let data { image["data"] = data.base64EncodedString() }
    return try DesignJSON.node(from: ["id": "a", "type": "image", "image": image].merging(extra) { $1 })
}

private func item(_ data: Data, _ duration: Double? = nil) -> [String: Any] {
    var item: [String: Any] = ["data": data.base64EncodedString()]
    if let duration { item["duration"] = duration }
    return item
}

private func message(_ body: () throws -> Void) -> String? {
    do { try body(); return nil } catch let error as DesignError { return error.message } catch { return "\(error)" }
}

/// RGBA of the pixel at (x, y) from the top-left corner.
private func pixel(_ data: Data, _ x: Int, _ y: Int) throws -> [UInt8] {
    let image = try #require(CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try #require(CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return Array(bytes[(y * image.width + x) * 4..<(y * image.width + x) * 4 + 4])
}

@Test func readsAnImageSequenceWithItsDefaults() throws {
    let a = png(2), b = png(3)
    let node = try layer(["items": [item(a), item(b, 0.5), item(svg)]], extra: ["name": "wave"])
    let sequence = try #require(node.image?.sequence)
    #expect(sequence.items == [ImageSequence.Item(data: a, duration: 0.1), .init(data: b, duration: 0.5), .init(data: svg, duration: 0.1)])
    #expect(sequence.loop)
    // Editing and snapshots show the first image.
    #expect(node.image?.data == a && node.image?.fit == .fill)
    #expect(try layer(["items": [item(a)], "loop": false]).image?.sequence?.loop == false)
}

@Test func anImageSequenceSurvivesSavingAndReopening() throws {
    let document = DesignDocument(nodes: [try layer(["items": [item(png(2), 0.03), item(svg, 1.25), item(png(2, gray: 1), 0.5)], "loop": false])])
    let data = try document.encoded()
    let reopened = try DesignDocument.decode(data)
    #expect(reopened == document)
    // The first image is written once.
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let image = try #require(((object["nodes"] as? [[String: Any]])?[0]["image"]) as? [String: Any])
    #expect(object["version"] as? Int == DesignDocument.formatVersion && image["data"] == nil && image["fit"] as? String == "fill")
    // A still image is written as before.
    var still = DesignNode(id: "s", type: .image)
    still.image = DesignImage(data: png(2))
    let written = DesignJSON.object(still, includeImageData: true)["image"] as? [String: Any]
    #expect(written.map { Set($0.keys) } == ["data", "fit"])
    // Files of the version before still open.
    #expect(try DesignDocument.decode(Data(#"{"format":"fudehand.design","version":16,"nodes":[{"id":"a","type":"frame"}]}"#.utf8)).nodes.count == 1)
}

@Test func anAnimatedGIFBecomesItsFramesWithTheirDurationsAndTransparency() throws {
    let gif = try #require(Data(base64Encoded: loopingGIF))
    let sequence = try #require(try layer(["items": [["data": loopingGIF]]]).image?.sequence)
    #expect(sequence.items.map(\.duration) == [0.07, 0.25] && sequence.loop)
    #expect(try pixel(sequence.items[0].data, 1, 1) == [255, 0, 0, 255])
    #expect(try pixel(sequence.items[0].data, 6, 1) == [0, 0, 0, 0])
    // The second frame is stored as a patch; it is drawn over the first one.
    #expect(try pixel(sequence.items[1].data, 1, 1) == [255, 0, 0, 255])
    #expect(try pixel(sequence.items[1].data, 6, 1) == [0, 255, 0, 255])
    #expect(try pixel(sequence.items[1].data, 6, 6) == [0, 0, 0, 0])
    // Frames are kept as PNG, so a saved file does not expand them again.
    #expect(sequence.items.allSatisfy { $0.data.starts(with: [0x89, 0x50, 0x4E, 0x47]) })

    let once = try #require(try layer(["items": [["data": onceGIF]]]).image?.sequence)
    #expect(once.items.map(\.duration) == [0.07, 0.25] && !once.loop)
    #expect(try pixel(once.items[1].data, 6, 1) == [0, 255, 0, 255] && pixel(once.items[1].data, 6, 6) == [0, 0, 0, 0])
    #expect(try layer(["items": [["data": onceGIF]], "loop": true]).image?.sequence?.loop == true)
    // A duration given for a GIF applies to each of its frames, and it can be mixed with images.
    let mixed = try #require(try layer(["items": [item(png(2)), ["data": loopingGIF, "duration": 0.4]]]).image?.sequence)
    #expect(mixed.items.map(\.duration) == [0.1, 0.4, 0.4])
    // A still GIF is one image like any other: ImageIO reports it as playing once, but it does not end the loop.
    let stillGIF = "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"
    let stills = try #require(try layer(["items": [["data": stillGIF], item(png(2))]]).image?.sequence)
    #expect(stills.items.map(\.duration) == [0.1, 0.1] && stills.loop)
    // A GIF given as a still image stays what it was.
    let still = try DesignJSON.node(from: ["id": "a", "type": "image", "image": ["data": loopingGIF]])
    #expect(still.image == DesignImage(data: gif))
}

@Test func validatesImageSequences() throws {
    let a = png(2)
    func failure(_ sequence: [String: Any], data: Data? = nil, extra: [String: Any] = [:]) -> String? {
        message { _ = try layer(sequence, data: data, extra: extra) }
    }
    #expect(failure([:]) == "Layer a: missing image.sequence.items")
    #expect(failure(["items": [Any]()]) == "Layer a: image.sequence.items must hold 1 to 240 images")
    #expect(failure(["items": ["x"]]) == "Layer a: image.sequence.items must hold 1 to 240 images")
    #expect(failure(["items": Array(repeating: item(svg), count: 241)]) == "Layer a: image.sequence.items must hold 1 to 240 images")
    #expect(failure(["items": Array(repeating: ["data": loopingGIF], count: 121)]) == "Layer a: image.sequence.items must hold 1 to 240 images")
    #expect(failure(["items": [item(a), ["duration": 1]]]) == "Layer a: missing image.sequence.items[1].data")
    #expect(failure(["items": [item(Data("hello".utf8))]])
            == "Layer a: image.sequence.items[0].data must be a base64-encoded PNG, JPEG, SVG, or GIF")
    #expect(failure(["items": [item(a, 0.01)]]) == "Layer a: image.sequence.items[0].duration must not be less than 0.02")
    #expect(failure(["items": [item(a, 3601)]]) == "Layer a: image.sequence.items[0].duration must not be greater than 3600")
    #expect(failure(["items": [item(a).merging(["delay": 1]) { $1 }]]) == "Layer a: unsupported field image.sequence.items[0].delay")
    #expect(failure(["items": [item(a)], "interval": 1]) == "Layer a: unsupported field image.sequence.interval")
    #expect(failure(["items": [item(a)]], data: png(3)) == "Layer a: image.data is the first image of image.sequence; set image.sequence to null to show a still image")
    #expect(failure(["items": [item(a)]], data: a) == nil)
    // Total size: the bytes of all images, and their pixels together (what playing them takes in memory).
    let heavy = svg + Data(("<!--" + String(repeating: "x", count: ImageSequence.maximumBytes / 4) + "-->").utf8)
    #expect(failure(["items": Array(repeating: item(heavy), count: 4)]) == "Layer a: image.sequence.items hold more than 20 MB of images")
    let large = png(4096)
    #expect(failure(["items": Array(repeating: item(large), count: 5)]) == "Layer a: image.sequence.items hold more than 64 megapixels")
    #expect(failure(["items": Array(repeating: item(large), count: 4)]) == nil)
}

@Test func anUpdateReplacesTheSequenceAndCanKeepItsImages() throws {
    let a = png(2), b = png(3), c = png(4)
    var node = try layer(["items": [item(a, 0.2), item(b, 0.3)]])
    // The Agent reads each image as its place and size, and sends that back to keep, reorder, or drop images.
    let read = try #require(DesignJSON.object(node, includeImageData: false)["image"] as? [String: Any])
    let items = try #require((read["sequence"] as? [String: Any])?["items"] as? [[String: Any]])
    #expect(items.map { $0["data"] as? String } == ["<image 1: \(a.count) bytes>", "<image 2: \(b.count) bytes>"])
    #expect(items.map { $0["duration"] as? Double } == [0.2, 0.3])
    try DesignJSON.apply(["image": ["sequence": ["items": [items[1], item(c, 1), ["data": items[0]["data"]!, "duration": 0.5]], "loop": false]]], to: &node)
    #expect(node.image?.sequence == ImageSequence(items: [.init(data: b, duration: 0.3), .init(data: c, duration: 1), .init(data: a, duration: 0.5)], loop: false))
    #expect(node.image?.data == b)
    // Other image fields keep the sequence.
    try DesignJSON.apply(["image": ["fit": "fit"]], to: &node)
    #expect(node.image?.fit == .fit && node.image?.sequence?.items.count == 3)
    // A stale placeholder is refused.
    #expect(message { try DesignJSON.apply(["image": ["sequence": ["items": [["data": "<image 9: 5 bytes>"]]]]], to: &node) }
            == "Layer a: image.sequence.items[0].data must be a base64-encoded PNG, JPEG, SVG, or GIF")
    // Removing the sequence leaves its first image; a new still needs the sequence removed with it.
    var still = node
    try DesignJSON.apply(["image": ["sequence": NSNull()]], to: &still)
    #expect(still.image == DesignImage(data: b, fit: .fit))
    #expect(message { try DesignJSON.apply(["image": ["data": a.base64EncodedString()]], to: &node) } != nil)
    try DesignJSON.apply(["image": ["data": a.base64EncodedString(), "sequence": NSNull()]], to: &node)
    #expect(node.image == DesignImage(data: a, fit: .fit))
    // A still image becomes a sequence, and what the Agent reads of it can stand for it.
    try DesignJSON.apply(["image": ["sequence": ["items": [["data": "<\(a.count) bytes>"], item(b)]]]], to: &node)
    #expect(node.image?.sequence?.items.map(\.data) == [a, b])
    try DesignJSON.apply(["image": ["data": a.base64EncodedString(), "sequence": NSNull()]], to: &node)
    try DesignJSON.apply(["image": ["sequence": ["items": [item(c), item(b)]]]], to: &node)
    #expect(node.image?.data == c && node.image?.sequence?.items.count == 2)
}

@Test func versionSnapshotsHaveNoSequence() throws {
    let a = png(2), b = png(3)
    let snapshot: [String: Any] = ["frame": "f", "createdAt": "2026-11-20T09:30:00Z"]
    var node = try DesignJSON.node(from: ["id": "a", "type": "image", "image": ["data": a.base64EncodedString()], "versionSnapshot": snapshot])
    let refused = "Layer a: a version snapshot does not support image.sequence"
    #expect(message { try DesignJSON.apply(["image": ["sequence": ["items": [item(a), item(b)]]]], to: &node) } == refused)
    var playing = try layer(["items": [item(a), item(b)]])
    #expect(message { try DesignJSON.apply(["versionSnapshot": snapshot], to: &playing) } == refused)
    // A file that holds both opens with the first image.
    #expect(try layer(["items": [item(a), item(b)]], extra: ["versionSnapshot": snapshot]).image == DesignImage(data: a))
}

@Test func anUnrelatedUpdateSharesTheImagesWithTheUndoHistory() throws {
    var node = try layer(["items": [item(png(20)), item(png(30))]])
    func address(_ node: DesignNode) -> [Int] {
        node.image!.sequence!.items.map { $0.data.withUnsafeBytes { Int(bitPattern: $0.baseAddress!) } }
    }
    let before = address(node)
    try DesignJSON.apply(["x": 10], to: &node)
    #expect(node.x == 10 && address(node) == before)
}

@Test func onlyVisibleImageLayersPlay() throws {
    var frame = DesignNode(id: "f", type: .frame)
    frame.children = [try layer(["items": [item(svg), item(svg)]]), DesignNode(id: "r", type: .rectangle)]
    #expect(ImageSequence.runs(in: frame, start: 2).mapValues(\.start) == ["a": 2])
    // A toggle that showed the layer later starts it then.
    #expect(ImageSequence.runs(in: frame, start: 2, shown: ["a": 5]).mapValues(\.start) == ["a": 5])
    frame.children[0].visible = false
    #expect(ImageSequence.runs(in: frame, start: 2).isEmpty)
    frame.children[0].visible = true
    frame.visible = false
    #expect(ImageSequence.runs(in: frame, start: 2).isEmpty)
}

@Test func copiesAndInstancesKeepTheSequence() throws {
    let a = png(2), b = png(3)
    var component = DesignNode(id: "main", type: .frame)
    component.component = true
    component.children = [try layer(["items": [item(a, 0.2), item(b, 0.3)], "loop": false])]
    component.children[0].animation = { var move = LayerAnimation(type: .move); move.direction = .left; move.alternate = false; return move }()
    var document = DesignDocument(nodes: [component])
    let clipboard = try LayerClipboard(data: try LayerClipboard(copying: ["a"], from: document).data())
    #expect(clipboard.nodes[0].image == component.children[0].image && clipboard.nodes[0].animation == component.children[0].animation)

    var existing = document.allIDs()
    document.nodes.append(ComponentSync.makeInstance(of: component, existing: &existing))
    #expect(document.nodes[1].children[0].image == component.children[0].image)
    #expect(document.nodes[1].children[0].animation == component.children[0].animation)
    #expect(try DesignDocument.decode(try document.encoded()) == document)

    func edit(_ change: (inout DesignDocument) -> Void) {
        var next = document
        change(&next)
        ComponentSync.reconcile(old: document, new: &next)
        document = next
    }
    // The instance follows the main component's sequence.
    edit { $0.nodes[0].children[0].image?.sequence?.items[1].duration = 2 }
    #expect(document.nodes[1].children[0].image?.sequence?.items[1].duration == 2)
    // A picture set on the instance overrides the still image and the sequence as one property.
    edit { $0.nodes[1].children[0].image = DesignImage(data: b) }
    #expect(document.nodes[1].children[0].overrides == ["image.data"])
    edit { $0.nodes[0].children[0].image?.sequence?.loop = true }
    #expect(document.nodes[1].children[0].image == DesignImage(data: b))
}

@Test func switchingVariantsKeepsAnOverriddenSequence() throws {
    func variant(_ id: String, _ name: String) throws -> DesignNode {
        var main = DesignNode(id: id, type: .frame, name: name, width: 200, height: 60)
        main.component = true
        var picture = try layer(["items": [item(png(2)), item(png(3))]], extra: ["name": "Picture"])
        picture.id = "\(id)p"
        main.children = [picture]
        return main
    }
    let a = try variant("a", "Default"), b = try variant("b", "Hover")
    var document = DesignDocument(nodes: [a, b])
    var existing = document.allIDs()
    document.nodes.append(ComponentSync.makeInstance(of: a, existing: &existing))
    let instance = document.nodes[2].id
    _ = try ComponentVariants.combine(["a", "b"], in: &document, propertyName: "State")
    let own = ImageSequence(items: [.init(data: png(4), duration: 0.2), .init(data: png(5), duration: 0.4)], loop: false)
    var next = document
    let index = try #require(next.nodes.firstIndex { $0.id == instance })
    next.nodes[index].children[0].image = DesignImage(data: own.items[0].data, sequence: own)
    next.nodes[index].children[0].animation = LayerAnimation(type: .move)
    ComponentSync.reconcile(old: document, new: &next)
    document = next
    try ComponentVariants.switchInstances([instance], to: ["State": "Hover"], in: &document)
    let switched = try #require(document.node(instance)?.children.first)
    #expect(switched.source == "bp" && switched.image?.sequence == own && switched.animation == LayerAnimation(type: .move))
}
