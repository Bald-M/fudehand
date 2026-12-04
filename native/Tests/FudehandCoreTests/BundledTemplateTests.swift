import Foundation
import Testing
@testable import FudehandCore

/// The starter templates in `native/Resources/Templates/` and the values in `docs/design-foundations.md`; update both together.
private enum Foundations {
    static let colors: Set<String> = ["#F6F5F2", "#FFFFFF", "#1D1C21", "#6B6874", "#E4E1DB", "#1F6B57", "#E1EEE9"]
    static let fontFamily = "Avenir Next"
    static let fontWeights: Set<Int> = [400, 500, 600]
    static let fontSizes: Set<Double> = [12, 14, 16, 20, 24, 32, 48]
    static let spacing: Set<Double> = [0, 4, 8, 12, 16, 24, 32, 48, 64]
    static let cornerRadii: Set<Double> = [0, 4, 8, 16, 999]
    static let strokeWidth = 1.0
    // Diagram templates only.
    static let branchColors: Set<String> = ["#1F6B57", "#2B62A8", "#9A5B13", "#A83A5B", "#6A4A9C", "#1F6F80"]
    static let connectorWidths: Set<Double> = [2, 4]
}

private let diagrams: Set<String> = ["Basic Flowchart", "Concept Map", "E-commerce ER Model", "Mind Map", "Sequence Flow"]

private let templateDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources/Templates")

private func templateURLs() throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: templateDirectory, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension.lowercased() == DesignDocument.fileExtension }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
}

private func templateName(_ url: URL) -> String { url.deletingPathExtension().lastPathComponent }

private func templateDocument(_ name: String) throws -> DesignDocument {
    try DesignDocument.decode(Data(contentsOf: templateDirectory.appendingPathComponent("\(name).\(DesignDocument.fileExtension)")))
}

private func layers(_ nodes: [DesignNode]) -> [DesignNode] { nodes.flatMap { [$0] + layers($0.children) } }

@Test func bundledTemplatesAreTheStartersAndTheDiagrams() throws {
    #expect(try templateURLs().map(templateName) == ["Basic Flowchart", "Concept Map", "Dashboard", "E-commerce ER Model", "Mind Map",
                                                      "Mobile App", "Sequence Flow", "Web Page"])
}

@Test(arguments: try templateURLs())
func bundledTemplateDecodesAndFollowsTheFoundations(url: URL) throws {
    let document = try DesignDocument.decode(Data(contentsOf: url))
    let name = templateName(url)
    let isDiagram = diagrams.contains(name)
    if !isDiagram {
        #expect(document.nodes.contains { $0.type == .frame && $0.name == "Design system" }, "\(name) has no Design system frame")
        #expect(document.nodes.count >= 2, "\(name) needs its screen next to the Design system frame")
    }
    let allowedColors = isDiagram ? Foundations.colors.union(Foundations.branchColors) : Foundations.colors

    func check(_ node: DesignNode, parent: DesignNode?) {
        let where_ = "\(name) › \(node.name)"
        let colors = [node.fill, node.stroke?.color, node.text?.color, node.icon?.color, node.table?.color, node.table?.headerFill,
                      node.table?.stripeFill].compactMap { $0?.hex } + (node.connector?.labels.map(\.color.hex) ?? [])
        for color in colors { #expect(allowedColors.contains(color), "\(where_): color \(color)") }
        if let connector = node.connector {
            #expect(Foundations.connectorWidths.contains(node.stroke?.width ?? 0), "\(where_): line width")
            #expect(Foundations.cornerRadii.contains(connector.cornerRadius), "\(where_): bend radius")
            #expect(connector.labels.allSatisfy { Foundations.fontSizes.contains($0.fontSize) }, "\(where_): label size")
            #expect(connector.start.attachment != nil && connector.end.attachment != nil, "\(where_): has a free end")
        } else if let stroke = node.stroke {
            #expect(stroke.width == Foundations.strokeWidth, "\(where_): stroke width")
        }
        #expect(Foundations.cornerRadii.contains(node.cornerRadius), "\(where_): corner radius \(node.cornerRadius)")
        #expect(node.image == nil, "\(where_): templates carry no image layers")
        if let text = node.text {
            #expect(text.fontFamily == Foundations.fontFamily, "\(where_): font \(text.fontFamily ?? "default")")
            #expect(Foundations.fontWeights.contains(text.fontWeight), "\(where_): weight \(text.fontWeight)")
            #expect(Foundations.fontSizes.contains(text.fontSize), "\(where_): size \(text.fontSize)")
            #expect(text.lineHeight == nil, "\(where_): line height is the font default")
            // Text sits in auto layout, so editing it reflows its parent instead of overlapping neighbors. A diagram's text
            // is placed freely or inside its shape.
            #expect(isDiagram || parent?.layout != nil, "\(where_): text outside auto layout")
            // In a column whose width is set, text keeps a width (filling the column, or a set measure) and wraps
            // instead of growing past the column's edge.
            if let parent, parent.layout?.direction == .vertical, parent.sizing.horizontal != .hug {
                #expect(text.autoResize == .height && node.sizing.horizontal != .hug, "\(where_): text does not wrap")
            }
        }
        if let layout = node.layout {
            let padding = layout.padding
            for value in [layout.spacing, padding.top, padding.right, padding.bottom, padding.left] {
                #expect(Foundations.spacing.contains(value), "\(where_): spacing \(value)")
            }
        }
        for child in node.children { check(child, parent: node) }
    }
    for node in document.nodes { check(node, parent: nil) }
}

@Test(arguments: diagrams.sorted())
func diagramTemplateIsDescribed(name: String) throws {
    let connectors = layers(try templateDocument(name).nodes).filter { $0.type == .connector }
    #expect(!connectors.isEmpty, "\(name) has no connectors")
    #expect(TemplateCatalog.details[name] != nil)
}

@Test func mindMapBranchesAreThickArrowlessCurvesOfOneColorEach() throws {
    let document = try templateDocument("Mind Map")
    let all = layers(document.nodes)
    let topic = try #require(all.first { $0.name == "Central topic" })
    #expect(topic.shape?.kind == .terminator)
    let topicX = topic.x + topic.width / 2
    let connectors = all.filter { $0.type == .connector }
    for line in connectors {
        let connector = try #require(line.connector)
        #expect(connector.routing == .curved && connector.start.marker == .none && connector.end.marker == .none, "\(line.name)")
        #expect((line.stroke?.width ?? 0) >= 2, "\(line.name)")
    }
    // The branches leave the topic; each has its own color, which its card's outline and everything further out repeat.
    let branches = connectors.filter { $0.connector?.start.attachment?.node == topic.id }
    let colors = branches.compactMap { $0.stroke?.color.hex }
    #expect(branches.count >= 4 && Set(colors).count == branches.count)
    #expect(branches.allSatisfy { $0.stroke?.width == 4 })
    var sides: Set<Bool> = []
    for branch in branches {
        let card = try #require(branch.connector?.end.attachment.flatMap { document.node($0.node) })
        #expect(card.stroke?.color.hex == branch.stroke?.color.hex, "\(branch.name)")
        sides.insert(card.x + card.width / 2 < topicX)
        for line in connectors where line.connector?.start.attachment?.node == card.id {
            #expect(line.stroke?.color.hex == branch.stroke?.color.hex, "\(line.name)")
        }
    }
    #expect(sides == [true, false], "branches on one side only")
}

@Test func movingAMindMapCardTakesItsBranchWithIt() throws {
    var editor = DesignEditor(document: try templateDocument("Mind Map"), measure: { _, _ in Size(width: 80, height: 20) })
    let topic = try #require(layers(editor.document.nodes).first { $0.name == "Central topic" })
    let branches = layers(editor.document.nodes).filter { $0.connector?.start.attachment?.node == topic.id }
    let (branch, other) = (try #require(branches.first), try #require(branches.last))
    let card = try #require(branch.connector?.end.attachment?.node)
    func end(_ id: String) throws -> Point {
        let node = try #require(editor.document.node(id))
        return try #require(node.connector).end.point + Point(x: node.x, y: node.y)
    }
    let (before, otherBefore) = (try end(branch.id), try end(other.id))
    try editor.perform("Move") { try $0.update(card) { $0.y -= 40 } }
    #expect(try end(branch.id) == before + Point(x: 0, y: -40))
    #expect(try end(other.id) == otherBefore)
}

@Test func eCommerceModelRelatesFieldsWithCardinalities() throws {
    let all = layers(try templateDocument("E-commerce ER Model").nodes)
    let tables = all.filter { $0.type == .entityTable }
    #expect(Set(tables.map(\.name)).isSuperset(of: ["users", "orders", "products"]))
    for line in all.compactMap(\.connector) {
        #expect(ConnectorMarker.cardinalities.contains(line.start.marker) && ConnectorMarker.cardinalities.contains(line.end.marker))
        for end in [line.start, line.end] {
            guard case .field(let id, let field, _) = end.attachment else { Issue.record("an end is not on a field row"); continue }
            #expect(tables.first { $0.id == id }?.table?.fields.contains { $0.id == field } == true)
        }
    }
}

@Test func bundledTemplateNamesAreLocalized() throws {
    for name in try templateURLs().map(templateName) {
        for language in AppLanguage.allCases {
            let value = L10n.table(language)[name]
            #expect(value?.isEmpty == false, "\(language.rawValue) has no name for template \(name)")
        }
        #expect(L10n.table(.zhHans)[name] != name, "template \(name) is not translated into Simplified Chinese")
    }
    // A template a person adds without a table entry shows its file name.
    #expect(L10n.string("Brand Kit 2027", language: .zhHans) == "Brand Kit 2027")
}

@Test func everyStepOfTheSequenceFlowTakesConnectors() throws {
    let index = DesignIndex(try templateDocument("Sequence Flow"))
    let steps = layers(index.document.nodes).filter { $0.shape?.kind == .process }
    #expect(!steps.isEmpty)
    for step in steps {
        let rect = try #require(index.worldRect(step.id))
        #expect(ConnectorEditing.drop(at: Point(x: rect.midX, y: rect.midY), in: index, scale: 1, ignoring: nil, other: nil) == .smart(step.id))
        // Near a corner: the template's own connectors end at the middles of the sides.
        #expect(ConnectorEditing.drop(at: Point(x: rect.minX + 20, y: rect.minY + 2), in: index, scale: 1, ignoring: nil, other: nil)
                == .fixed(step.id, Point(x: 0.1, y: 0)))
    }
}
