import Foundation

/// The shape library's categories, in the order the panel shows them.
public enum ShapeCategory: String, Sendable, CaseIterable {
    case flowchart, container, basic

    /// The string table key of the category's name.
    public var titleKey: String {
        switch self {
        case .flowchart: return "Flowchart|shapes"
        case .container: return "Containers|shapes"
        case .basic: return "Basic shapes|shapes"
        }
    }

    public var title: String { L(titleKey) }
    public var kinds: [ShapeKind] { ShapeKind.allCases.filter { $0.category == self } }
}

/// A shape in the shape library: what a shape layer draws. Its outline is computed from the layer's size (`outline(in:)`).
public enum ShapeKind: String, Sendable, CaseIterable {
    case process, decision, terminator, predefinedProcess = "predefined-process", document, multiDocument = "multi-document",
         manualInput = "manual-input", preparation, data, database, storedData = "stored-data", internalStorage = "internal-storage",
         delay, display, manualOperation = "manual-operation", merge, connector, summingJunction = "summing-junction", or,
         offPageConnector = "off-page-connector", annotationLeft = "annotation-left", annotationRight = "annotation-right"
    case swimlaneHorizontal = "swimlane-horizontal", swimlaneVertical = "swimlane-vertical", titledContainer = "titled-container",
         rectangleContainer = "rectangle-container", roundedContainer = "rounded-container", ellipseContainer = "ellipse-container",
         pillContainer = "pill-container", braces, brackets, openContainer = "open-container"
    case triangle, rightTriangle = "right-triangle", pentagon, hexagon, octagon, cross, cloud, star, diamond,
         arrowRight = "arrow-right", arrowLeft = "arrow-left", arrowUp = "arrow-up", arrowDown = "arrow-down",
         arrowLeftRight = "arrow-left-right", arrowUpDown = "arrow-up-down", chevron

    public var category: ShapeCategory {
        switch self {
        case .process, .decision, .terminator, .predefinedProcess, .document, .multiDocument, .manualInput, .preparation, .data, .database,
             .storedData, .internalStorage, .delay, .display, .manualOperation, .merge, .connector, .summingJunction, .or, .offPageConnector,
             .annotationLeft, .annotationRight:
            return .flowchart
        case .swimlaneHorizontal, .swimlaneVertical, .titledContainer, .rectangleContainer, .roundedContainer, .ellipseContainer,
             .pillContainer, .braces, .brackets, .openContainer:
            return .container
        case .triangle, .rightTriangle, .pentagon, .hexagon, .octagon, .cross, .cloud, .star, .diamond, .arrowRight, .arrowLeft, .arrowUp,
             .arrowDown, .arrowLeftRight, .arrowUpDown, .chevron:
            return .basic
        }
    }

    /// Layers created, dropped, or pasted over a container go into it. Its text is a header, leaving the rest free.
    public var isContainer: Bool { category == .container }

    /// The string table key of the kind's name.
    public var titleKey: String {
        switch self {
        case .process: return "Process|shape"
        case .decision: return "Decision|shape"
        case .terminator: return "Start/End|shape"
        case .predefinedProcess: return "Predefined Process|shape"
        case .document: return "Document|shape"
        case .multiDocument: return "Multiple Documents|shape"
        case .manualInput: return "Manual Input|shape"
        case .preparation: return "Preparation|shape"
        case .data: return "Data|shape"
        case .database: return "Database|shape"
        case .storedData: return "Stored Data|shape"
        case .internalStorage: return "Internal Storage|shape"
        case .delay: return "Delay|shape"
        case .display: return "Display|shape"
        case .manualOperation: return "Manual Operation|shape"
        case .merge: return "Merge|shape"
        case .connector: return "Connector|shape"
        case .summingJunction: return "Summing Junction|shape"
        case .or: return "Or|shape"
        case .offPageConnector: return "Off-Page Connector|shape"
        case .annotationLeft: return "Annotation, Left|shape"
        case .annotationRight: return "Annotation, Right|shape"
        case .swimlaneHorizontal: return "Horizontal Swimlane|shape"
        case .swimlaneVertical: return "Vertical Swimlane|shape"
        case .titledContainer: return "Titled Container|shape"
        case .rectangleContainer: return "Rectangle Container|shape"
        case .roundedContainer: return "Rounded Container|shape"
        case .ellipseContainer: return "Ellipse Container|shape"
        case .pillContainer: return "Pill Container|shape"
        case .braces: return "Braces|shape"
        case .brackets: return "Brackets|shape"
        case .openContainer: return "Open Container|shape"
        case .triangle: return "Triangle|shape"
        case .rightTriangle: return "Right Triangle|shape"
        case .pentagon: return "Pentagon|shape"
        case .hexagon: return "Hexagon|shape"
        case .octagon: return "Octagon|shape"
        case .cross: return "Cross|shape"
        case .cloud: return "Cloud|shape"
        case .star: return "Star|shape"
        case .diamond: return "Diamond|shape"
        case .arrowRight: return "Right Arrow|shape"
        case .arrowLeft: return "Left Arrow|shape"
        case .arrowUp: return "Up Arrow|shape"
        case .arrowDown: return "Down Arrow|shape"
        case .arrowLeftRight: return "Left-Right Arrow|shape"
        case .arrowUpDown: return "Up-Down Arrow|shape"
        case .chevron: return "Chevron|shape"
        }
    }

    public var title: String { L(titleKey) }

    /// The size a new shape gets.
    public var defaultSize: Size {
        switch self {
        case .decision, .merge: return Size(width: 120, height: 80)
        case .document, .multiDocument, .manualInput, .manualOperation: return Size(width: 120, height: 72)
        case .database: return Size(width: 80, height: 96)
        case .internalStorage: return Size(width: 96, height: 80)
        case .connector, .summingJunction, .or: return Size(width: 56, height: 56)
        case .offPageConnector: return Size(width: 72, height: 72)
        case .annotationLeft, .annotationRight: return Size(width: 120, height: 56)
        case .swimlaneHorizontal: return Size(width: 480, height: 160)
        case .swimlaneVertical: return Size(width: 200, height: 400)
        case .titledContainer, .rectangleContainer, .roundedContainer, .openContainer, .braces, .brackets: return Size(width: 280, height: 200)
        case .ellipseContainer, .pillContainer: return Size(width: 320, height: 200)
        case .triangle, .rightTriangle: return Size(width: 100, height: 88)
        case .pentagon, .hexagon, .octagon, .cross, .star, .diamond: return Size(width: 100, height: 100)
        case .cloud: return Size(width: 140, height: 96)
        case .arrowRight, .arrowLeft, .arrowLeftRight: return Size(width: 120, height: 64)
        case .arrowUp, .arrowDown, .arrowUpDown: return Size(width: 64, height: 120)
        default: return Size(width: 120, height: 60)
        }
    }

    /// The kinds whose name or category holds every word of `query` in any of the UI languages, so Chinese and English both
    /// find them whatever the UI language; every kind when it is empty.
    public static func search(_ query: String) -> [ShapeKind] {
        let words = normalized(query).split(separator: " ")
        return allCases.filter { kind in
            let haystacks = AppLanguage.allCases.map { language in
                normalized([kind.titleKey, kind.category.titleKey].map { L10n.string($0, language: language) }.joined(separator: " "))
            } + [normalized(kind.rawValue)]
            return haystacks.contains { text in words.allSatisfy { text.contains($0) } }
        }
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "-", with: " ")
    }

    /// The catalog as the Agent reads it (`design_list_shapes`), limited to the kinds matching `query`.
    public static func object(matching query: String) -> [String: Any] {
        let found = search(query)
        return ["categories": ShapeCategory.allCases.compactMap { category -> [String: Any]? in
            let kinds = found.filter { $0.category == category }
            guard !kinds.isEmpty else { return nil }
            return ["id": category.rawValue, "name": L10n.string(category.titleKey, language: .enUS), "shapes": kinds.map { kind -> [String: Any] in
                var shape: [String: Any] = ["kind": kind.rawValue, "name": L10n.string(kind.titleKey, language: .enUS),
                                            "width": kind.defaultSize.width, "height": kind.defaultSize.height]
                if kind.isContainer { shape["container"] = true }
                return shape
            }]
        }]
    }
}

/// A shape layer's content: which shape it draws and how far it is turned.
public struct DesignShape: Equatable, Sendable {
    public var kind: ShapeKind
    /// Degrees clockwise about the layer's center. Turns the outline and the text; the layer's own rectangle and its child
    /// layers stay as they are.
    public var rotation: Double
    public init(kind: ShapeKind, rotation: Double = 0) { self.kind = kind; self.rotation = rotation }
}
