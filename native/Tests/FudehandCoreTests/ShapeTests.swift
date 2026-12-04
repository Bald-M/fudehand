import CoreGraphics
import Foundation
import Testing
@testable import FudehandCore

private func shape(_ kind: ShapeKind, width: Double = 120, height: Double = 80, rotation: Double = 0) -> DesignNode {
    var node = DesignNode(id: "s", type: .shape, width: width, height: height)
    node.shape = DesignShape(kind: kind, rotation: rotation)
    return node
}

private func decode(_ object: [String: Any]) throws -> DesignNode { try DesignJSON.node(from: object) }

private func message(_ object: [String: Any]) -> String? {
    do { _ = try decode(object); return nil } catch { return error.localizedDescription }
}

private func close(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01 && abs(a.maxX - b.maxX) < 0.01 && abs(a.maxY - b.maxY) < 0.01
}

@Suite struct ShapeTests {
    // MARK: Outlines

    @Test func everyOutlineFillsItsBoxAtEverySize() {
        for kind in ShapeKind.allCases {
            for (width, height) in [(120.0, 80.0), (300, 40), (30, 240), (8, 8), (1, 1)] {
                let box = CGRect(x: 0, y: 0, width: width, height: height)
                let outline = kind.outline(in: Rect(x: 0, y: 0, width: width, height: height))
                #expect(close(outline.fill.boundingBoxOfPath, box), "\(kind.rawValue) \(width)×\(height): \(outline.fill.boundingBoxOfPath)")
                let lines = outline.stroke.boundingBoxOfPath
                #expect(box.insetBy(dx: -0.01, dy: -0.01).contains(lines), "\(kind.rawValue) \(width)×\(height): \(lines)")
                let text = outline.textArea
                #expect(text.width >= 0 && text.height >= 0 && text.minX >= 0 && text.minY >= 0
                        && text.maxX <= width + 0.01 && text.maxY <= height + 0.01, "\(kind.rawValue) \(width)×\(height): \(text)")
            }
        }
    }

    @Test func anOutlineFollowsItsRectangle() {
        for kind in ShapeKind.allCases {
            let outline = kind.outline(in: Rect(x: 10, y: 20, width: 100, height: 60))
            #expect(close(outline.fill.boundingBoxOfPath, CGRect(x: 10, y: 20, width: 100, height: 60)), "\(kind.rawValue)")
        }
    }

    @Test func aShapeWithoutAreaHasNoOutline() {
        for kind in ShapeKind.allCases {
            let outline = kind.outline(in: Rect(x: 0, y: 0, width: 0, height: 50))
            #expect(outline.fill.isEmpty && outline.stroke.isEmpty)
        }
    }

    /// Points inside and outside each shape's filled area, as fractions of its box, that tell it from a plain rectangle.
    @Test func outlinesHaveTheirShapes() {
        let cases: [(ShapeKind, inside: [(Double, Double)], outside: [(Double, Double)])] = [
            (.process, [(0.02, 0.02), (0.98, 0.98)], []),
            (.decision, [(0.5, 0.5), (0.5, 0.05)], [(0.1, 0.1), (0.9, 0.9)]),
            (.terminator, [(0.5, 0.05), (0.02, 0.5)], [(0.01, 0.03)]),
            (.document, [(0.02, 0.02), (0.2, 0.9)], [(0.8, 0.95)]),
            (.multiDocument, [(0.5, 0.5), (0.95, 0.05)], [(0.02, 0.02)]),
            (.manualInput, [(0.95, 0.05)], [(0.05, 0.05)]),
            (.preparation, [(0.02, 0.5)], [(0.02, 0.05), (0.98, 0.95)]),
            (.data, [(0.95, 0.05), (0.05, 0.95)], [(0.05, 0.05), (0.95, 0.95)]),
            (.database, [(0.5, 0.02), (0.5, 0.98)], [(0.01, 0.01), (0.99, 0.99)]),
            (.storedData, [(0.02, 0.5)], [(0.98, 0.5), (0.01, 0.02)]),
            (.delay, [(0.02, 0.02), (0.98, 0.5)], [(0.98, 0.02)]),
            (.display, [(0.02, 0.5), (0.98, 0.5)], [(0.02, 0.05), (0.98, 0.05)]),
            (.manualOperation, [(0.05, 0.05)], [(0.05, 0.95), (0.95, 0.95)]),
            (.merge, [(0.5, 0.95), (0.05, 0.02)], [(0.1, 0.9), (0.9, 0.9)]),
            (.connector, [(0.5, 0.02)], [(0.05, 0.05)]),
            (.offPageConnector, [(0.05, 0.05), (0.5, 0.97)], [(0.05, 0.95)]),
            (.pillContainer, [(0.5, 0.05)], [(0.01, 0.03)]),
            (.triangle, [(0.5, 0.05), (0.05, 0.97)], [(0.1, 0.1), (0.9, 0.1)]),
            (.rightTriangle, [(0.05, 0.2), (0.9, 0.97)], [(0.9, 0.1)]),
            (.cross, [(0.5, 0.02), (0.02, 0.5)], [(0.1, 0.1), (0.9, 0.9)]),
            (.star, [(0.5, 0.05), (0.5, 0.5)], [(0.5, 0.95), (0.1, 0.1)]),
            (.arrowRight, [(0.97, 0.5), (0.05, 0.5)], [(0.05, 0.1), (0.97, 0.1)]),
            (.arrowLeft, [(0.03, 0.5), (0.95, 0.5)], [(0.95, 0.1), (0.03, 0.1)]),
            (.arrowDown, [(0.5, 0.97), (0.5, 0.05)], [(0.1, 0.05), (0.1, 0.97)]),
            (.arrowUp, [(0.5, 0.03), (0.5, 0.95)], [(0.1, 0.95), (0.1, 0.03)]),
            (.arrowLeftRight, [(0.03, 0.5), (0.97, 0.5)], [(0.03, 0.1), (0.5, 0.1)]),
            (.arrowUpDown, [(0.5, 0.03), (0.5, 0.97)], [(0.1, 0.03), (0.1, 0.5)]),
            (.chevron, [(0.97, 0.5), (0.03, 0.03)], [(0.03, 0.5), (0.97, 0.05)]),
        ]
        for (kind, inside, outside) in cases {
            let fill = kind.outline(in: Rect(x: 0, y: 0, width: 100, height: 100)).fill
            for (x, y) in inside { #expect(fill.contains(CGPoint(x: x * 100, y: y * 100)), "\(kind.rawValue) lacks \(x), \(y)") }
            for (x, y) in outside { #expect(!fill.contains(CGPoint(x: x * 100, y: y * 100)), "\(kind.rawValue) covers \(x), \(y)") }
        }
    }

    @Test func rotationTurnsTheOutlineAboutTheCenterWithoutMovingTheLayer() {
        let node = shape(.process, width: 100, height: 20, rotation: 90)
        let outline = node.shape!.outline(width: 100, height: 20)
        #expect(close(outline.fill.boundingBoxOfPath, CGRect(x: 40, y: -40, width: 20, height: 100)))
        #expect(node.frame == Rect(x: 0, y: 0, width: 100, height: 20))
        #expect(outline.textAngle == 90)
    }

    @Test func insetShrinksTheOutlineForStrokesAndSpreads() {
        let outline = DesignShape(kind: .process).outline(width: 100, height: 60, inset: 5)
        #expect(close(outline.fill.boundingBoxOfPath, CGRect(x: 5, y: 5, width: 90, height: 50)))
        #expect(close(DesignShape(kind: .process).outline(width: 100, height: 60, inset: -5).fill.boundingBoxOfPath,
                      CGRect(x: -5, y: -5, width: 110, height: 70)))
    }

    @Test func containersKeepTheirTextInAHeader() {
        for kind in ShapeKind.allCases where kind.isContainer {
            let area = kind.outline(in: Rect(x: 0, y: 0, width: 400, height: 300)).textArea
            #expect(kind == .swimlaneHorizontal ? area.maxX <= 60 : area.maxY <= 80, "\(kind.rawValue)")
        }
        #expect(ShapeKind.swimlaneHorizontal.outline(in: Rect(x: 0, y: 0, width: 400, height: 300)).textAngle == -90)
    }

    // MARK: Catalog

    @Test func everyKindIsListedOnceInItsCategory() {
        let listed = ShapeCategory.allCases.flatMap { category in ShapeKind.allCases.filter { $0.category == category } }
        #expect(Set(listed) == Set(ShapeKind.allCases) && listed.count == ShapeKind.allCases.count)
        #expect(ShapeKind.allCases.filter { $0.category == .flowchart }.count == 22)
        #expect(ShapeKind.allCases.filter(\.isContainer) == ShapeKind.allCases.filter { $0.category == .container })
        for kind in ShapeKind.allCases { #expect(kind.defaultSize.width > 0 && kind.defaultSize.height > 0) }
    }

    @Test func everyKindAndCategoryIsNamedInEveryLanguage() {
        for language in AppLanguage.allCases {
            let table = L10n.table(language)
            for key in ShapeKind.allCases.map(\.titleKey) + ShapeCategory.allCases.map(\.titleKey) {
                #expect(table[key] != nil, "\(language.rawValue): \(key)")
            }
        }
    }

    // The Chinese queries are deliberate: search works in Chinese and English whatever the UI language.
    @Test func searchFindsKindsInEnglishAndChinese() {
        #expect(ShapeKind.search("decision") == [.decision])
        #expect(ShapeKind.search("  Decision ") == [.decision])
        #expect(ShapeKind.search("判断") == [.decision])
        #expect(ShapeKind.search("資料庫") == [.database] && ShapeKind.search("数据库") == [.database])
        #expect(ShapeKind.search("off page") == [.offPageConnector])
        #expect(ShapeKind.search("arrow left").contains(.arrowLeft) && !ShapeKind.search("arrow left").contains(.arrowUp))
        #expect(Set(ShapeKind.search("流程图")) == Set(ShapeKind.allCases.filter { $0.category == .flowchart }))
        #expect(ShapeKind.search("") == ShapeKind.allCases)
        #expect(ShapeKind.search("no such shape").isEmpty)
    }

    // MARK: JSON

    @Test func roundTripsThroughAFile() throws {
        var node = shape(.decision, rotation: 30)
        node.fill = .white
        node.stroke = DesignStroke(color: .black, width: 2, dash: [6, 4])
        node.text = DesignText(content: "Paid?", fontSize: 14, color: .black, align: .center, autoResize: .none, italic: true, underline: true)
        node.children = [DesignNode(id: "c", type: .rectangle)]
        let document = DesignDocument(nodes: [node])
        let data = try document.encoded()
        #expect(try DesignDocument.decode(data) == document)
        #expect(String(decoding: data, as: UTF8.self).contains("\"version\" : \(DesignDocument.formatVersion)"))
    }

    @Test func openTextLayersAndStrokesAsBefore() throws {
        let node = try decode(["id": "t", "type": "text", "stroke": ["color": "#000000", "width": 1], "text": ["content": "A"]])
        #expect(node.text?.italic == false && node.text?.underline == false && node.stroke?.dash == [])
        let object = DesignJSON.object(node, includeImageData: true)
        #expect((object["text"] as? [String: Any])?["italic"] == nil && (object["stroke"] as? [String: Any])?["dash"] == nil)
    }

    @Test func textOnAShapeIsCenteredAndOptional() throws {
        #expect(try decode(["id": "s", "type": "shape", "shape": ["kind": "process"]]).text == nil)
        let node = try decode(["id": "s", "type": "shape", "shape": ["kind": "process"], "text": ["content": "Pay"]])
        #expect(node.text?.align == .center && node.text?.autoResize == TextAutoResize.none)
    }

    @Test func validatesShapeFields() {
        #expect(message(["id": "s", "type": "shape"]) == "Layer s: shape layer is missing shape")
        #expect(message(["id": "s", "type": "shape", "shape": [String: Any]()]) == "Layer s: missing shape.kind")
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "blob"]])?.hasPrefix("Layer s: shape.kind must be one of process, ") == true)
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process", "points": 5]]) == "Layer s: unsupported field shape.points")
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process", "rotation": 400]]) == "Layer s: shape.rotation must not be greater than 360")
        #expect(message(["id": "r", "type": "rectangle", "shape": ["kind": "process"]]) == "Layer r: rectangle does not support shape")
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process"], "cornerRadius": 4]) == "Layer s: shape does not support cornerRadius")
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process"], "text": ["content": "A", "autoResize": "height"]])
                == "Layer s: shape does not support text.autoResize")
        #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process"], "text": ["content": "A", "sequence": ["items": ["A"]]]])
                == "Layer s: shape does not support text.sequence")
        #expect(message(["id": "r", "type": "rectangle", "stroke": ["dash": [4, 4]]]) == "Layer r: rectangle does not support stroke.dash")
        for dash in [[0, 4], [-1], [1, 2, 3, 4, 5, 6, 7]] {
            #expect(message(["id": "s", "type": "shape", "shape": ["kind": "process"], "stroke": ["dash": dash]])
                    == "Layer s: stroke.dash must be an array of at most 6 numbers greater than 0")
        }
    }

    @Test func patchesMergeShapeFields() throws {
        var node = shape(.decision, rotation: 30)
        try DesignJSON.apply(["shape": ["kind": "data"], "stroke": ["color": "#FF0000", "dash": [2, 2]], "text": ["content": "In"]], to: &node)
        #expect(node.shape == DesignShape(kind: .data, rotation: 30) && node.stroke?.dash == [2, 2] && node.text?.align == .center)
        try DesignJSON.apply(["stroke": ["dash": NSNull()], "text": ["italic": true]], to: &node)
        #expect(node.stroke?.dash == [] && node.text?.italic == true && node.text?.content == "In")
        try DesignJSON.apply(["text": NSNull()], to: &node)
        #expect(node.text == nil)
    }

    @Test func instancesOverrideShapeFieldsOneByOne() {
        let a = shape(.decision)
        var b = a
        b.shape?.kind = .data
        #expect(ComponentProperty.changed(a, b) == ["shape.kind"])
        b.shape?.rotation = 10
        #expect(ComponentProperty.changed(a, b) == ["shape.kind", "shape.rotation"])
    }

    // MARK: Hits and bounds

    @Test func aRotatedShapeIsHitWhereItIsDrawn() {
        let document = DesignDocument(nodes: [shape(.process, width: 100, height: 20, rotation: 90)])
        #expect(DesignHitTest.path(at: Point(x: 50, y: -30), in: document) == ["s"])
        #expect(DesignHitTest.path(at: Point(x: 5, y: 10), in: document) == [])
        var frame = DesignNode(id: "f", type: .frame, width: 200, height: 200)
        var node = shape(.process, width: 100, height: 20, rotation: 90)
        node.x = 50; node.y = 90
        frame.children = [node]
        #expect(Prototype.hits(in: frame, at: Point(x: 100, y: 60)).last?.node.id == "s")
        #expect(Prototype.hits(in: frame, at: Point(x: 55, y: 100)).last?.node.id == "f")
    }

    @Test func paintBoundsCoverTextThatOverflowsTheShape() {
        var node = shape(.process, width: 120, height: 60)
        node.text = DesignText(content: "Pay", fontSize: 14, align: .center, autoResize: .none)
        #expect(node.paintBounds == Rect(x: 0, y: 0, width: 120, height: 60))
        node.text?.content = String(repeating: "long text ", count: 40)
        #expect(node.paintBounds!.minY < -100 && node.paintBounds!.maxY > 160)
    }

    @Test func paintBoundsCoverARotatedShape() {
        #expect(shape(.process).paintBounds == Rect(x: 0, y: 0, width: 120, height: 80))
        let bounds = shape(.process, width: 100, height: 20, rotation: 90).paintBounds!
        #expect(bounds.minY <= -39.9 && bounds.maxY >= 59.9)
    }

    // MARK: Connectors

    /// A straight connector from a smart end on `node` (at 0, 0) to a free point, as routed.
    private func smartEnd(on node: DesignNode, to point: Point) -> Point? {
        var line = DesignNode(id: "line", type: .connector, width: 0, height: 0)
        line.stroke = DesignStroke(color: .black, width: 1)
        line.connector = DesignConnector(start: ConnectorEnd(attachment: .smart("s")), end: ConnectorEnd(point: point))
        line.connector?.routing = .straight
        let document = DesignEditor(document: DesignDocument(nodes: [node, line]), measure: fakeMeasure).document
        guard let rect = document.worldRect("line"), let first = document.node("line")?.connector?.geometry.route.first else { return nil }
        return Point(x: rect.x + first.x, y: rect.y + first.y)
    }

    @Test func smartConnectorEndsMeetTheOutline() throws {
        func near(_ a: Point?, _ x: Double, _ y: Double) -> Bool { a.map { abs($0.x - x) < 0.1 && abs($0.y - y) < 0.1 } ?? false }
        // A triangle's slanted sides are halfway in at half its height; its tip and base are on the box.
        let triangle = shape(.triangle, width: 100, height: 100)
        #expect(near(smartEnd(on: triangle, to: Point(x: 300, y: 50)), 75, 50))
        #expect(near(smartEnd(on: triangle, to: Point(x: -300, y: 50)), 25, 50))
        #expect(near(smartEnd(on: triangle, to: Point(x: 50, y: -300)), 50, 0))
        #expect(near(smartEnd(on: shape(.data, width: 100, height: 100), to: Point(x: 300, y: 50)), 90, 50))
        #expect(near(smartEnd(on: shape(.connector, width: 100, height: 100), to: Point(x: 300, y: 50)), 100, 50))
        // A rotated shape is met where it is drawn, outside its own rectangle.
        #expect(near(smartEnd(on: shape(.process, width: 100, height: 20, rotation: 90), to: Point(x: 50, y: -300)), 50, -40))
        #expect(near(smartEnd(on: shape(.process, width: 100, height: 20, rotation: 90), to: Point(x: 300, y: 10)), 60, 10))
    }

    @Test func aRoutedLineLeavesTheOutlineOutward() throws {
        var line = DesignNode(id: "line", type: .connector, width: 0, height: 0)
        line.connector = DesignConnector(start: ConnectorEnd(attachment: .smart("s")), end: ConnectorEnd(point: Point(x: 300, y: 200), side: .left))
        line.connector?.routing = .orthogonal
        let document = DesignEditor(document: DesignDocument(nodes: [shape(.triangle, width: 100, height: 100), line]), measure: fakeMeasure).document
        let rect = try #require(document.worldRect("line"))
        let route = try #require(document.node("line")?.connector?.geometry.route).map { Point(x: rect.x + $0.x, y: rect.y + $0.y) }
        #expect(abs(route[0].x - 75) < 0.1 && abs(route[0].y - 50) < 0.1 && route[1].x > 100 && abs(route[1].y - 50) < 0.1)
    }

    @Test func connectionPointsFixTheEndOnTheOutline() {
        let index = DesignIndex(DesignDocument(nodes: [shape(.triangle, width: 100, height: 100)]))
        let anchors = ConnectorEditing.connectionPoints(of: "s", in: index, scale: 1).map(\.anchor)
        #expect(anchors.contains { abs($0.x - 0.75) < 0.001 && $0.y == 0.5 } && anchors.contains(Point(x: 0.5, y: 1)))
    }

    @Test func connectionPointsOfARotatedShapeAreOnItsOutline() throws {
        // Turned upright, a 120 × 40 shape reaches 40 pt past the top and bottom of its rectangle.
        let index = DesignIndex(DesignDocument(nodes: [shape(.process, width: 120, height: 40, rotation: 90)]))
        let places = ConnectorEditing.connectionPoints(of: "s", in: index, scale: 1)
        let top = try #require(places.first { $0.anchor.x == 0.5 && $0.anchor.y < 0.5 })
        #expect(abs(top.anchor.y + 1) < 0.001)
        #expect(abs(top.point.x - 60) < 0.001 && abs(top.point.y - (-40 - ConnectorEditing.connectionPointOffset)) < 0.001)
        var editor = DesignEditor(document: index.document, measure: fakeMeasure)
        editor.applyLive { $0 = ConnectorEditing.applying(.connect("s", anchor: top.anchor), at: Point(x: 60, y: -300), to: index, scale: 1,
                                                          constrained: false, freely: true, newID: "n") }
        let drawn = editor.document
        let rect = try #require(drawn.worldRect("n"))
        let first = try #require(drawn.node("n")?.connector?.geometry.route.first)
        #expect(abs(rect.x + first.x - 60) < 0.001 && abs(rect.y + first.y + 40) < 0.001)
        // The end is saved and opens again.
        #expect(try DesignDocument.decode(drawn.encoded()).node("n")?.connector?.start.attachment == .fixed("s", top.anchor))
        // An unturned shape keeps its points on its rectangle.
        let plain = ConnectorEditing.connectionPoints(of: "s", in: DesignIndex(DesignDocument(nodes: [shape(.process, width: 120, height: 40)])), scale: 1)
        #expect(plain.map(\.anchor).contains(Point(x: 0.5, y: 0)) && plain.map(\.point).contains(Point(x: 60, y: -ConnectorEditing.connectionPointOffset)))
        // Turned half a turn, its sides are where they were, with exact anchors.
        let half = ConnectorEditing.connectionPoints(of: "s", in: DesignIndex(DesignDocument(nodes: [shape(.process, width: 120, height: 40, rotation: 180)])), scale: 1)
        #expect(Set(half.map { "\($0.anchor.x),\($0.anchor.y)" }) == ["0.5,0.0", "1.0,0.5", "0.5,1.0", "0.0,0.5"])
    }

    // MARK: Containers

    @Test func shapesHoldChildrenThatMoveWithThem() throws {
        var document = DesignDocument(nodes: [shape(.swimlaneVertical, width: 400, height: 300)])
        try document.insert(DesignNode(id: "c", type: .rectangle, x: 10, y: 50), parent: "s", index: nil)
        try document.update("s") { $0.x = 100 }
        #expect(document.worldRect("c") == Rect(x: 110, y: 50, width: 100, height: 100))
        #expect(document.acceptsInsertedLayers("s"))
        // Children of a top-level container are selected directly, like those of a top-level frame.
        let path = DesignHitTest.path(at: Point(x: 120, y: 60), in: document)
        #expect(DesignHitTest.selectable(path: path, selection: [], document: document, deep: false) == "c")
    }

    @Test func onlyContainersTakeInsertedLayers() {
        #expect(!DesignDocument(nodes: [shape(.decision)]).acceptsInsertedLayers("s"))
    }
}
