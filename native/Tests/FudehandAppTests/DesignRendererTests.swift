import AppKit
import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

@MainActor private func sample() -> [DesignNode] {
    var frame = DesignNode(id: "f", type: .frame, width: 200, height: 100)
    frame.fill = .white
    var title = DesignNode(id: "t", type: .text, x: 10, y: 10, width: 80, height: 20)
    title.text = DesignText(content: "Title")
    var dot = DesignNode(id: "e", type: .ellipse, x: 150, y: 10, width: 20, height: 20)
    dot.fill = .black
    frame.children = [title, dot]
    return [frame, DesignNode(id: "r", type: .rectangle, x: 300, y: 0)]
}

@Test @MainActor func syncCreatesOneLayerPerNodeInOrder() {
    let renderer = DesignRenderer()
    renderer.sync(sample())
    #expect(renderer.layerCount == 4)
    #expect(renderer.root.sublayers?.count == 2)
    #expect(renderer.layer(for: "f")?.sublayers?.count == 2)
    #expect(renderer.layer(for: "e") is CAShapeLayer)
    #expect(renderer.layer(for: "t") is TextLayer)
    #expect(renderer.layer(for: "f")?.masksToBounds == true)
    #expect(renderer.layer(for: "r")?.frame == CGRect(x: 300, y: 0, width: 100, height: 100))
}

@Test @MainActor func syncReusesLayersAndRemovesDeletedOnes() {
    let renderer = DesignRenderer()
    var nodes = sample()
    renderer.sync(nodes)
    let frameLayer = renderer.layer(for: "f")
    nodes[0].children[1].visible = false
    nodes[0].x = 40
    nodes.removeLast()
    renderer.sync(nodes)
    #expect(renderer.layer(for: "f") === frameLayer)
    #expect(frameLayer?.frame.origin == CGPoint(x: 40, y: 0))
    // Layers are anchored at their center, so animations rotate and scale them in place.
    #expect(frameLayer?.anchorPoint == CGPoint(x: 0.5, y: 0.5) && frameLayer?.position == CGPoint(x: 140, y: 50))
    #expect(renderer.layer(for: "e")?.isHidden == true)
    #expect(renderer.layer(for: "r") == nil && renderer.layerCount == 3)
    // The stacking order follows the array order.
    nodes[0].children.reverse()
    renderer.sync(nodes)
    #expect(renderer.layer(for: "f")?.sublayers?.first === renderer.layer(for: "e"))
}

@Test @MainActor func syncHandlesReplacedRetypedAndReparentedNodes() {
    let renderer = DesignRenderer()
    var nodes = sample()
    renderer.sync(nodes)
    let dot = renderer.layer(for: "e")
    // One node deleted and one added in the same sync: the count is unchanged, and the deleted layer still goes away.
    nodes[1] = DesignNode(id: "n", type: .rectangle, x: 300, y: 0)
    renderer.sync(nodes)
    #expect(renderer.layer(for: "r") == nil && renderer.layer(for: "n") != nil && renderer.layerCount == 4)
    #expect(renderer.root.sublayers?.count == 2)
    // A node that changes type gets a new layer; one that moves to another parent keeps its layer.
    nodes[1].type = .ellipse
    nodes.append(nodes[0].children.removeLast())
    renderer.sync(nodes)
    #expect(renderer.layer(for: "n") is CAShapeLayer && renderer.layerCount == 4)
    #expect(renderer.layer(for: "e") === dot && dot?.superlayer === renderer.root)
    #expect(renderer.layer(for: "f")?.sublayers?.count == 1 && renderer.root.sublayers?.count == 3)
}

@Test @MainActor func snapshotRendersNodeAtScale() throws {
    var frame = sample()[0]
    frame.x = 500
    let png = try DesignRenderer.snapshotPNG(frame, scale: 2)
    let image = try #require(NSBitmapImageRep(data: png))
    #expect(image.pixelsWide == 400 && image.pixelsHigh == 200)
    // White background, with the black dot at the top right (canvas 160,20 → pixel 320,40).
    let background = try #require(image.colorAt(x: 20, y: 180)?.usingColorSpace(.sRGB))
    #expect(background.redComponent > 0.95)
    let dot = try #require(image.colorAt(x: 320, y: 40)?.usingColorSpace(.sRGB))
    #expect(dot.redComponent < 0.05 && dot.alphaComponent > 0.95)
}

@Test @MainActor func snapshotDrawsTextUprightAtTheTop() throws {
    var frame = DesignNode(id: "f", type: .frame, width: 200, height: 100)
    frame.fill = .white
    var text = DesignNode(id: "t", type: .text, x: 0, y: 0, width: 200, height: 30)
    text.text = DesignText(content: "■■■■■■■■", fontSize: 24, autoResize: .none)
    frame.children = [text]
    let image = try #require(NSBitmapImageRep(data: try DesignRenderer.snapshotPNG(frame, scale: 1)))
    func darkPixels(rows: Range<Int>) -> Int {
        rows.reduce(0) { total, y in total + (0..<200).filter { (image.colorAt(x: $0, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5 }.count }
    }
    #expect(darkPixels(rows: 0..<35) > 200)
    #expect(darkPixels(rows: 40..<100) == 0)
}

@Test func textMeasureWrapsToWidth() {
    let text = DesignText(content: "one two three four five six seven eight nine ten", fontSize: 16)
    let single = TextMetrics.measure(text, nil)
    let wrapped = TextMetrics.measure(text, single.width / 2)
    #expect(single.height > 0 && single.width > 100)
    #expect(wrapped.height >= single.height * 2 - 1)
    #expect(TextMetrics.measure(DesignText(content: ""), nil).height > 0)
}

/// Opening a document measures its text in parallel first (#248): laying it out then finds every measurement it needs, even
/// with more distinct texts than the cache used to hold, and gives the same layout as measuring one text at a time.
@Test @MainActor func prewarmedTextMeasurementsServeTheLayout() {
    var frame = DesignNode(id: "f", type: .frame, width: 4000, height: 4000)
    frame.children = (0..<6000).map { index in
        var node = DesignNode(id: "t\(index)", type: .text, x: 0, y: Double(index), width: 80, height: 10)
        node.text = DesignText(content: "Label \(index)", fontSize: 12, autoResize: index % 2 == 0 ? .widthAndHeight : .height)
        return node
    }
    let document = DesignDocument(nodes: [frame])
    TextMetrics.resetCache()
    var serial = DesignEditor(measure: TextMetrics.measure)
    serial.replace(document)

    TextMetrics.resetCache()
    TextMetrics.prewarm(document.nodes)
    let misses = TextMetrics.misses
    var prewarmed = DesignEditor(measure: TextMetrics.measure)
    prewarmed.replace(document)
    #expect(TextMetrics.misses == misses)
    #expect(prewarmed.document == serial.document)
}

/// The strokes of "▀" are in the upper half of the line and those of "▄" in the lower half; when text is upside down their vertical relationship is reversed.
@Test @MainActor func snapshotTextIsNotUpsideDown() throws {
    func inkCenterY(_ content: String) throws -> Double {
        var frame = DesignNode(id: "f", type: .frame, width: 120, height: 60)
        frame.fill = .white
        var text = DesignNode(id: "t", type: .text, width: 120, height: 60)
        text.text = DesignText(content: content, fontSize: 40, autoResize: .none)
        frame.children = [text]
        let image = try #require(NSBitmapImageRep(data: try DesignRenderer.snapshotPNG(frame, scale: 1)))
        var total = 0.0, count = 0.0
        for y in 0..<60 { for x in 0..<120 where (image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5 { total += Double(y); count += 1 } }
        return count == 0 ? -1 : total / count
    }
    let upper = try inkCenterY("▀▀"), lower = try inkCenterY("▄▄")
    #expect(upper >= 0 && lower >= 0)
    #expect(upper + 5 < lower)
}

@Test @MainActor func largeLayersAreRasterizedBelowTheBitmapLimit() {
    #expect(DesignRenderer.rasterScale(8, for: CGSize(width: 100, height: 20)) == 8)
    #expect(DesignRenderer.rasterScale(8, for: CGSize(width: 4096, height: 100)) == 2)
    #expect(DesignRenderer.rasterScale(8, for: CGSize(width: 100_000, height: 100)) == 1)
}

private let redSVG = Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="48" height="24"><rect width="48" height="24" fill="#FF0000"/></svg>"##.utf8)

@MainActor private func svgImage(width: Double = 48, height: Double = 24) -> DesignNode {
    var node = DesignNode(id: "s", type: .image, width: width, height: height)
    node.image = DesignImage(data: redSVG)
    return node
}

@Test @MainActor func imageSizeIsHalfThePixelsForBitmapsAndTheDeclaredSizeForSVG() throws {
    let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="))
    #expect(DesignRenderer.imageSize(png) == CGSize(width: 0.5, height: 0.5))
    #expect(DesignRenderer.imageSize(redSVG) == CGSize(width: 48, height: 24))
    let viewBoxOnly = Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0h24v24H0z"/></svg>"#.utf8)
    #expect(DesignRenderer.imageSize(viewBoxOnly) == CGSize(width: 24, height: 24))
    #expect(DesignRenderer.imageSize(Data("<html></html>".utf8)) == nil)
}

@Test @MainActor func svgIsRasterizedAgainWhenZoomSettlesOrTheLayerGrows() throws {
    let renderer = DesignRenderer()
    renderer.contentsScale = 1
    var node = svgImage()
    renderer.sync([node])
    let layer = try #require(renderer.layer(for: "s"))
    #expect((layer.contents as! CGImage).width == 48)
    renderer.contentsScale = 8
    #expect((layer.contents as! CGImage).width == 384)
    // Growing redraws with 1.5× headroom (768 needed → 1152), so a little more growth reuses that raster.
    node.width = 96
    node.height = 48
    renderer.sync([node])
    let grown = layer.contents as! CGImage
    #expect(grown.width == 1152)
    node.width = 120
    node.height = 60
    renderer.sync([node])
    #expect(layer.contents as! CGImage === grown)
    // Shrinking keeps the sharper raster.
    node.width = 48
    node.height = 24
    renderer.sync([node])
    #expect(layer.contents as! CGImage === grown)
}

/// The same icon placed many times is parsed once and rasterized once per pixel size, at load and after a zoom (#248).
@Test @MainActor func identicalSVGImagesShareOneRaster() throws {
    let renderer = DesignRenderer()
    renderer.contentsScale = 1
    var a = svgImage(), b = svgImage(), c = svgImage(width: 96, height: 48)
    a.id = "a"; b.id = "b"; c.id = "c"; b.x = 100
    renderer.sync([a, b, c])
    func raster(_ id: String) throws -> CGImage { try #require(renderer.layer(for: id)?.contents as! CGImage?) }
    #expect(try raster("a") === raster("b"))
    #expect(try raster("c").width == 96)
    renderer.contentsScale = 4
    #expect(try raster("a").width == 192)
    #expect(try raster("a") === raster("b"))
}

@Test @MainActor func svgFollowsImageFitAndCornerRadius() throws {
    let renderer = DesignRenderer()
    var node = svgImage(width: 100, height: 100)
    node.cornerRadius = 10
    node.image?.fit = .fit
    renderer.sync([node])
    let layer = try #require(renderer.layer(for: "s"))
    #expect(layer.contentsGravity == .resizeAspect && layer.cornerRadius == 10 && layer.masksToBounds)
    // Fill covers the bounds, so the raster is as tall as the layer: 100 × scale 2.
    node.image?.fit = .fill
    renderer.sync([node])
    #expect(layer.contentsGravity == .resizeAspectFill && (layer.contents as! CGImage).height == 200)
}

@Test @MainActor func snapshotIncludesSVGContentUpright() throws {
    // Red on top, blue below, so an upside-down raster fails.
    var node = svgImage()
    node.image = DesignImage(data: Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="48" height="24"><rect width="48" height="12" fill="#FF0000"/><rect y="12" width="48" height="12" fill="#0000FF"/></svg>"##.utf8))
    let image = try #require(NSBitmapImageRep(data: try DesignRenderer.snapshotPNG(node, scale: 4)))
    #expect(image.pixelsWide == 192 && image.pixelsHigh == 96)
    // Compare the stored bytes: colorAt reports sRGB data as calibrated RGB, so converting it would shift saturated colors.
    let bytes = try #require(image.bitmapData)
    func pixel(_ x: Int, _ y: Int) -> [UInt8] { (0..<4).map { bytes[y * image.bytesPerRow + x * image.samplesPerPixel + $0] } }
    #expect(pixel(96, 20) == [255, 0, 0, 255])
    #expect(pixel(96, 76) == [0, 0, 255, 255])
}

@Test @MainActor func snapshotDrawsBitmapImagesUpright() throws {
    // A PNG with red on top and blue below, made from the same drawing as the SVG test.
    let svg = try #require(NSImage(data: Data(##"<svg xmlns="http://www.w3.org/2000/svg" width="48" height="24"><rect width="48" height="12" fill="#FF0000"/><rect y="12" width="48" height="12" fill="#0000FF"/></svg>"##.utf8)))
    let tiff = try #require(svg.tiffRepresentation)
    let png = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
    var node = DesignNode(id: "p", type: .image, width: 48, height: 24)
    node.image = DesignImage(data: png)
    let image = try #require(NSBitmapImageRep(data: try DesignRenderer.snapshotPNG(node, scale: 4)))
    let bytes = try #require(image.bitmapData)
    #expect(bytes[20 * image.bytesPerRow + 96 * image.samplesPerPixel] == 255)
    #expect(bytes[76 * image.bytesPerRow + 96 * image.samplesPerPixel + 2] == 255)
}

@Test @MainActor func snapshotsShowAnimatedLayersStill() throws {
    var frame = sample()[0]
    let still = try DesignRenderer.snapshotPNG(frame, scale: 1)
    frame.animation = LayerAnimation(type: .fadeIn)
    frame.children[0].animation = LayerAnimation(type: .spin)
    frame.children[1].animation = LayerAnimation(type: .progress)
    frame.children[0].text?.sequence = TextSequence(items: ["3", "2", "1"])
    // Snapshots never play: the same pixels as without animation, with the text's own content.
    #expect(try DesignRenderer.snapshotPNG(frame, scale: 1) == still)
}

@Test @MainActor func snapshotsLeaveOutLayoutGuides() throws {
    var frame = DesignNode(id: "f", type: .frame, width: 120, height: 80)
    frame.fill = .white
    let plain = try DesignRenderer.snapshotPNG(frame, scale: 1)
    var guide = LayoutGuide(type: .columns)
    guide.color = DesignColor(r: 1, g: 0, b: 0)
    frame.layoutGuides = [guide, LayoutGuide(type: .grid)]
    #expect(try DesignRenderer.snapshotPNG(frame, scale: 1) == plain)
}

/// A sync skips the subtrees of nodes whose children did not change (#228), yet updates a changed node deep in another subtree,
/// and a deletion in one subtree removes only the deleted node's layer, not the layers of the subtrees it skipped.
@Test @MainActor func syncSkipsUnchangedSubtreesWithoutMissingChanges() {
    let renderer = DesignRenderer()
    var other = DesignNode(id: "g", type: .frame, x: 0, y: 200, width: 200, height: 100)
    other.children = [DesignNode(id: "gc", type: .rectangle), DesignNode(id: "gd", type: .rectangle)]
    var nodes = sample() + [other]
    renderer.sync(nodes)
    #expect(renderer.layerCount == 7)

    nodes[0].children[1].x = 160
    renderer.sync(nodes)
    #expect(renderer.layer(for: "e")?.frame.origin == CGPoint(x: 160, y: 10))

    nodes[2].children.removeFirst()
    renderer.sync(nodes)
    #expect(renderer.layer(for: "gc") == nil && renderer.layerCount == 6)
    #expect(renderer.layer(for: "f")?.sublayers?.count == 2 && renderer.layer(for: "t") != nil)
    #expect(renderer.layer(for: "g")?.sublayers?.count == 1)
}

/// A progress grows a mask from its edge, waits at its starting ratio, and stays at its ending ratio; its layer, fill, corners,
/// and children are untouched, and stopping leaves the layer as designed.
@Test @MainActor func progressMasksTheLayerAndStaysWhereItEnds() throws {
    let renderer = DesignRenderer()
    var bar = DesignNode(id: "bar", type: .frame, x: 30, y: 50, width: 200, height: 40)
    bar.cornerRadius = 10
    bar.children = [DesignNode(id: "child", type: .rectangle, x: 150, y: 0, width: 40, height: 40)]
    var progress = LayerAnimation(type: .progress)
    progress.from = .right
    progress.startRatio = 0.5
    progress.endRatio = 0.75
    progress.delay = 2
    bar.animation = progress
    bar.effects = [DesignEffect(type: .backgroundBlur), DesignEffect(type: .dropShadow)]
    renderer.sync([bar])
    let layer = try #require(renderer.layer(for: "bar"))
    let frame = layer.frame
    let player = LayerAnimationPlayer(renderer: renderer)
    player.start(bar)

    let mask = try #require(layer.mask)
    #expect(mask.frame == CGRect(x: 50, y: 0, width: 150, height: 40) && mask.cornerRadius == 10)
    let group = try #require(mask.animation(forKey: LayerAnimationPlayer.key) as? CAAnimationGroup)
    #expect(group.fillMode == .backwards && group.beginTime > CACurrentMediaTime() + 1)
    let parts = try #require(group.animations as? [CAKeyframeAnimation])
    #expect(parts.map(\.keyPath) == ["bounds", "position", "cornerRadius"])
    #expect((parts[0].values as? [NSValue])?.map(\.rectValue) == [CGRect(x: 100, y: 0, width: 100, height: 40), CGRect(x: 50, y: 0, width: 150, height: 40)])
    #expect((parts[1].values as? [NSValue])?.map(\.pointValue) == [CGPoint(x: 150, y: 20), CGPoint(x: 125, y: 20)])
    #expect(layer.frame == frame && renderer.contentLayer(for: "bar")?.cornerRadius == 10)

    // The background blur grows with the layer and stays.
    let backdrop = try #require(renderer.backdrops(for: "bar").first)
    let blur = try #require(backdrop.animation(forKey: LayerAnimationPlayer.key) as? CAAnimationGroup)
    #expect(blur.fillMode == .both && !blur.isRemovedOnCompletion)
    #expect(((blur.animations?[1] as? CAKeyframeAnimation)?.values as? [NSValue])?.map(\.pointValue) == [CGPoint(x: 50, y: 0), CGPoint(x: 25, y: 0)])
    // Added to where the blur is, so it follows a layer that scrolls.
    #expect((blur.animations?[1] as? CAPropertyAnimation)?.isAdditive == true)

    player.stop()
    #expect(layer.mask == nil && backdrop.animation(forKey: LayerAnimationPlayer.key) == nil)

    // A full layer ends as designed, its shadow included.
    bar.animation = LayerAnimation(type: .progress)
    player.start(bar)
    #expect(layer.mask?.frame.contains(CGRect(x: -100, y: -100, width: 400, height: 240)) == true)
}

/// The background blur of a rotated shape has bounds larger than the layer. Its progress shows the part of the layer its mask
/// shows, without moving the blur's outline, and one that ends full leaves the blur as designed.
@Test @MainActor func progressKeepsARotatedShapesBlurInPlace() throws {
    let cases: [(AnimationEdge, CGRect, CGRect)] = [
        (.left, CGRect(x: 0, y: 0, width: 25, height: 100), CGRect(x: 0, y: 0, width: 50, height: 100)),
        (.right, CGRect(x: 75, y: 0, width: 25, height: 100), CGRect(x: 50, y: 0, width: 50, height: 100)),
        (.top, CGRect(x: 0, y: 0, width: 100, height: 25), CGRect(x: 0, y: 0, width: 100, height: 50)),
        (.bottom, CGRect(x: 0, y: 75, width: 100, height: 25), CGRect(x: 0, y: 50, width: 100, height: 50)),
    ]
    for (from, first, last) in cases {
        var node = DesignNode(id: "s", type: .shape, x: 30, y: 50, width: 100, height: 100)
        node.shape = DesignShape(kind: .process, rotation: 45)
        node.effects = [DesignEffect(type: .backgroundBlur)]
        var progress = LayerAnimation(type: .progress)
        progress.from = from
        progress.startRatio = 0.25
        progress.endRatio = 0.5
        node.animation = progress
        let renderer = DesignRenderer()
        renderer.sync([node])
        let backdrop = try #require(renderer.backdrops(for: "s").first)
        let rest = backdrop.bounds
        #expect(rest.minX < -20 && rest.maxX > 120 && rest.minY < -20 && rest.maxY > 120)
        let player = LayerAnimationPlayer(renderer: renderer)
        player.start(node)
        let group = try #require(backdrop.animation(forKey: LayerAnimationPlayer.key) as? CAAnimationGroup)
        let parts = try #require(group.animations as? [CAKeyframeAnimation])
        #expect((parts[0].values as? [NSValue])?.map(\.rectValue) == [first, last])
        // The blur moves as far as the middle of its bounds, so its outline stays; the move is added, so it follows a scroll.
        let moves = try #require(parts[1].values as? [NSValue]).map(\.pointValue)
        for (move, part) in zip(moves, [first, last]) {
            #expect(abs(move.x - (part.midX - 50)) < 1e-9 && abs(move.y - (part.midY - 50)) < 1e-9)
        }
        #expect(parts[1].isAdditive && group.fillMode == .both && !group.isRemovedOnCompletion)
        // The shape's outline reaches past the part shown, so the blur clips to its bounds as well as to the outline.
        #expect(backdrop.masksToBounds && backdrop.mask != nil)

        // At 100 % the animation ends and the blur is back at its own bounds, as the layer's mask then shows all of the shape.
        progress.endRatio = 1
        node.animation = progress
        player.start(node)
        let full = try #require(backdrop.animation(forKey: LayerAnimationPlayer.key))
        #expect(full.fillMode == .backwards && full.isRemovedOnCompletion && backdrop.bounds == rest)
    }
}

/// Core Animation clips a background filter to its layer's bounds only with `masksToBounds`, so a glass backdrop on an ellipse
/// and an icon's background blur, which a progress cuts by shrinking those bounds, clip to them as well as to their outline or
/// glyphs (#318). Both lie within the bounds, so at rest nothing is cut.
@Test @MainActor func progressCutsGlassAndGlyphBlursAtItsEdge() throws {
    var ellipse = DesignNode(id: "e", type: .ellipse, x: 30, y: 50, width: 100, height: 60)
    ellipse.effects = [DesignEffect(type: .glass)]
    var icon = DesignNode(id: "i", type: .icon, x: 200, y: 50, width: 48, height: 48)
    icon.icon = DesignIcon(name: "star.fill", color: .black)
    icon.effects = [DesignEffect(type: .backgroundBlur)]
    var progress = LayerAnimation(type: .progress)
    progress.endRatio = 0.5
    for var node in [ellipse, icon] {
        node.animation = progress
        let renderer = DesignRenderer()
        renderer.sync([node])
        let backdrop = try #require(renderer.backdrops(for: node.id).first)
        let mask = try #require(backdrop.mask)
        #expect(backdrop.bounds == CGRect(x: 0, y: 0, width: node.width, height: node.height))
        #expect(backdrop.bounds.contains(mask.frame))
        #expect(backdrop.masksToBounds, "\(node.type)")
        LayerAnimationPlayer(renderer: renderer).start(node)
        #expect(backdrop.animation(forKey: LayerAnimationPlayer.key) != nil)
    }
}

/// A progress keeps its ratio, without starting over, when its layer's size changes during playback, and its mask goes with it
/// when an effect moves the layer into another Core Animation layer.
@Test @MainActor func progressFollowsItsLayerDuringPlayback() throws {
    let renderer = DesignRenderer()
    var bar = DesignNode(id: "bar", type: .rectangle, x: 0, y: 0, width: 200, height: 40)
    var progress = LayerAnimation(type: .progress)
    progress.endRatio = 0.5
    bar.animation = progress
    renderer.sync([bar])
    let player = LayerAnimationPlayer(renderer: renderer)
    let runs = ["bar": AnimationRun(animation: progress, start: CACurrentMediaTime(), frame: "f")]
    player.sync(runs)
    let content = try #require(renderer.layer(for: "bar"))
    let mask = try #require(content.mask)
    let begin = mask.animation(forKey: LayerAnimationPlayer.key)?.beginTime
    player.sync(runs)
    #expect(content.mask === mask)

    bar.width = 300
    renderer.sync([bar])
    player.sync(runs)
    #expect(content.mask?.frame == CGRect(x: 0, y: 0, width: 150, height: 40))
    #expect(begin != nil && content.mask?.animation(forKey: LayerAnimationPlayer.key)?.beginTime == begin)

    bar.effects = [DesignEffect(type: .dropShadow)]
    renderer.sync([bar])
    player.sync(runs)
    let wrapper = try #require(renderer.layer(for: "bar"))
    #expect(wrapper !== content && content.mask == nil && wrapper.mask != nil)
    player.stop()
    #expect(wrapper.mask == nil)
}
