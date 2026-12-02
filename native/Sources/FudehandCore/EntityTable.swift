import Foundation

/// What a field's key column shows: PK, FK, or nothing.
public enum FieldKey: String, Sendable, CaseIterable {
    case none, primary = "pk", foreign = "fk"
    public var label: String { self == .primary ? "PK" : self == .foreign ? "FK" : "" }
    /// The key a person typed in the key column; nil when it is none of them.
    public init?(label: String) {
        let text = label.trimmingCharacters(in: .whitespaces).uppercased()
        guard let key = Self.allCases.first(where: { $0.label == text }) else { return nil }
        self = key
    }
}

/// One field row. `id` identifies the row inside its table and stays the same when rows are added, deleted, or edited.
public struct EntityField: Equatable, Sendable, Identifiable {
    public var id: String
    public var key: FieldKey
    public var name: String
    public var type: String
    public init(id: String, key: FieldKey = .none, name: String = "", type: String = "") {
        self.id = id; self.key = key; self.name = name; self.type = type
    }
}

/// The looks Insert Entity Table offers: which columns show beside the field names.
public enum EntityPreset: CaseIterable, Sendable {
    case plain, keys, types, columns

    public var title: String {
        switch self {
        case .plain: return L("Entity")
        case .keys: return L("Entity with Keys")
        case .types: return L("Entity with Types")
        case .columns: return L("Entity with Keys and Types")
        }
    }

    public var table: EntityTable {
        EntityTable(fields: [EntityField(id: "f1", key: .primary, name: "id", type: "int"), EntityField(id: "f2", name: "name", type: "varchar(255)"),
                             EntityField(id: "f3", name: "created_at", type: "datetime")],
                    showKeys: self == .keys || self == .columns, showTypes: self == .types || self == .columns)
    }
}

/// An entity table layer's content: a title bar (the layer's name) over field rows. Every row and the title bar are `rowHeight`
/// tall, so the layer's height follows from the rows; collapsing shows only the title bar and changes nothing else.
public struct EntityTable: Equatable, Sendable {
    public var fields: [EntityField]
    public var rowHeight: Double
    public var collapsed: Bool
    public var showKeys: Bool
    public var showTypes: Bool
    public var color: DesignColor
    /// The title bar's color; nil draws none.
    public var headerFill: DesignColor?
    /// The color of every second field row; nil draws none.
    public var stripeFill: DesignColor?

    public static let defaultHeaderFill = DesignColor(r: 219.0 / 255, g: 228.0 / 255, b: 240.0 / 255)
    public static let defaultStripeFill = DesignColor(r: 244.0 / 255, g: 246.0 / 255, b: 249.0 / 255)
    public static let defaultRowHeight = 28.0
    public static let rowHeights = 12.0...200.0
    public static let maximumFields = 200
    public static let defaultWidth = 280.0

    public init(fields: [EntityField] = [], rowHeight: Double = defaultRowHeight, collapsed: Bool = false, showKeys: Bool = true,
                showTypes: Bool = true, color: DesignColor = .black, headerFill: DesignColor? = nil, stripeFill: DesignColor? = nil) {
        self.fields = fields; self.rowHeight = rowHeight; self.collapsed = collapsed; self.showKeys = showKeys; self.showTypes = showTypes
        self.color = color; self.headerFill = headerFill; self.stripeFill = stripeFill
    }

    // MARK: Geometry, relative to the layer

    public enum Column: Equatable, Sendable, CaseIterable { case key, name, type }
    public enum Cell: Equatable, Sendable {
        case title
        case field(String, Column)
    }

    /// The text size, smaller than usual in low rows.
    public var fontSize: Double { min(13, rowHeight * 0.55) }
    public var visibleFields: [EntityField] { collapsed ? [] : fields }
    public var height: Double { rowHeight * Double(visibleFields.count + 1) }

    /// Changes the row height so that the table is `height` tall, within the range row heights allow.
    public mutating func resize(height: Double) {
        rowHeight = min(max(height / Double(visibleFields.count + 1), Self.rowHeights.lowerBound), Self.rowHeights.upperBound)
    }

    /// The shown columns from left to right: the key column takes 40 points, at most a quarter of the width; the type column 40%
    /// of what is left; the name column the rest.
    public func columns(width: Double) -> [(column: Column, x: Double, width: Double)] {
        let key = showKeys ? min(40, width / 4) : 0
        let type = showTypes ? (width - key) * 0.4 : 0
        var result: [(column: Column, x: Double, width: Double)] = []
        if showKeys { result.append((.key, 0, key)) }
        result.append((.name, key, width - key - type))
        if showTypes { result.append((.type, width - type, type)) }
        return result
    }

    /// The rectangle of a field row; nil when there is no such field or the table is collapsed.
    public func rowRect(_ field: String, width: Double) -> Rect? {
        guard let index = visibleFields.firstIndex(where: { $0.id == field }) else { return nil }
        return Rect(x: 0, y: rowHeight * Double(index + 1), width: width, height: rowHeight)
    }

    /// The part of the table a connector end on a field row is attached to: the row, or the title bar while collapsed; nil when there
    /// is no such field.
    public func connectionRect(_ field: String, width: Double) -> Rect? {
        guard fields.contains(where: { $0.id == field }) else { return nil }
        return rowRect(field, width: width) ?? Rect(x: 0, y: 0, width: width, height: rowHeight)
    }

    public func rect(_ cell: Cell, width: Double) -> Rect? {
        switch cell {
        case .title: return Rect(x: 0, y: 0, width: width, height: rowHeight)
        case .field(let id, let column):
            guard let row = rowRect(id, width: width), let span = columns(width: width).first(where: { $0.column == column }) else { return nil }
            return Rect(x: span.x, y: row.y, width: span.width, height: row.height)
        }
    }

    /// The cell at a point in the layer; nil outside it.
    public func cell(at point: Point, width: Double) -> Cell? {
        guard point.x >= 0, point.x <= width, point.y >= 0, point.y <= height else { return nil }
        if point.y < rowHeight { return .title }
        guard let field = visibleFields.last else { return .title }
        let row = Int(point.y / rowHeight) - 1
        let id = row < visibleFields.count ? visibleFields[row].id : field.id
        let column = columns(width: width).last { $0.x <= point.x }?.column ?? .name
        return .field(id, column)
    }

    /// The cell Tab (or Shift-Tab, or Return with `down`) moves to; nil past the first or last cell.
    public func cell(after cell: Cell, backward: Bool = false, down: Bool = false, width: Double) -> Cell? {
        let shown = columns(width: width).map(\.column)
        if down {
            switch cell {
            case .title: return visibleFields.first.map { .field($0.id, .name) }
            case .field(let id, let column):
                guard let row = visibleFields.firstIndex(where: { $0.id == id }), row + 1 < visibleFields.count else { return nil }
                return .field(visibleFields[row + 1].id, column)
            }
        }
        let cells = [.title] + visibleFields.flatMap { field in shown.map { Cell.field(field.id, $0) } }
        guard let position = cells.firstIndex(of: cell) else { return nil }
        let next = position + (backward ? -1 : 1)
        return cells.indices.contains(next) ? cells[next] : nil
    }

    // MARK: Editing

    public func text(_ field: String, _ column: Column) -> String? {
        guard let field = fields.first(where: { $0.id == field }) else { return nil }
        switch column {
        case .key: return field.key.label
        case .name: return field.name
        case .type: return field.type
        }
    }

    /// Sets a cell's text; text that names no key leaves the key as it is.
    public mutating func setText(_ text: String, _ field: String, _ column: Column) {
        guard let index = fields.firstIndex(where: { $0.id == field }) else { return }
        switch column {
        case .key: if let key = FieldKey(label: text) { fields[index].key = key }
        case .name: fields[index].name = text
        case .type: fields[index].type = text
        }
    }

    /// Inserts an empty field row at `index` and returns its id; nil when the table is full.
    @discardableResult
    public mutating func insertField(at index: Int) -> String? {
        guard fields.count < Self.maximumFields else { return nil }
        let field = EntityField(id: DesignDocument.newID(existing: Set(fields.map(\.id))), name: "field")
        fields.insert(field, at: min(max(index, 0), fields.count))
        return field.id
    }

    /// Adds empty rows at the end, or deletes rows from the end, until there are `count`.
    public mutating func setFieldCount(_ count: Int) {
        let count = min(max(count, 0), Self.maximumFields)
        if fields.count > count { fields.removeLast(fields.count - count) }
        while fields.count < count { insertField(at: fields.count) }
    }
}

extension DesignNode {
    /// Changes the layer's height: for an entity table through its row height, which its height follows.
    public mutating func setHeight(_ value: Double) {
        guard table != nil else { height = value; return }
        table?.resize(height: value)
        height = table!.height
    }
}

/// Immutable storage for a layer's entity table, so that a layer without one carries only a nil pointer (see `ComponentBox`).
@usableFromInline final class EntityTableBox: Equatable, Sendable {
    @usableFromInline let table: EntityTable
    init(_ table: EntityTable) { self.table = table }
    @usableFromInline static func == (lhs: EntityTableBox, rhs: EntityTableBox) -> Bool { lhs === rhs || lhs.table == rhs.table }
}

extension DesignJSON {
    static func entityTable(_ reader: Reader) throws -> EntityTable {
        try reader.checkKeys(["fields", "rowHeight", "collapsed", "showKeys", "showTypes", "color", "headerFill", "stripeFill"])
        var table = EntityTable()
        table.rowHeight = try reader.number("rowHeight", default: table.rowHeight, min: EntityTable.rowHeights.lowerBound,
                                            max: EntityTable.rowHeights.upperBound)
        table.collapsed = try reader.bool("collapsed", default: false)
        table.showKeys = try reader.bool("showKeys", default: true)
        table.showTypes = try reader.bool("showTypes", default: true)
        table.color = try reader.color("color", default: .black)!
        table.headerFill = try reader.color("headerFill")
        table.stripeFill = try reader.color("stripeFill")
        guard let raw = reader.value("fields") else { return table }
        guard let list = raw as? [[String: Any]] else { throw reader.fail("\(reader.name("fields")) must be an array of objects") }
        guard list.count <= EntityTable.maximumFields else {
            throw reader.fail("\(reader.name("fields")) must hold at most \(EntityTable.maximumFields) fields")
        }
        let readers = list.enumerated().map { Reader(object: $1, owner: reader.owner, path: "\(reader.name("fields"))[\($0)]") }
        // Ids given later in the list are taken too.
        var ids = Set(try readers.compactMap { $0.value("id") == nil ? nil : try $0.string("id") })
        var seen = Set<String>()
        table.fields = try readers.map { field in
            try field.checkKeys(["id", "key", "name", "type"])
            let id = field.value("id") == nil ? DesignDocument.newID(existing: ids) : try field.string("id")
            guard !id.isEmpty else { throw field.fail("\(field.name("id")) must be a non-empty string") }
            guard seen.insert(id).inserted else { throw field.fail("duplicate field id \(id)") }
            ids.insert(id)
            return EntityField(id: id, key: try field.choice("key", default: .none), name: try field.string("name"),
                               type: try field.string("type", default: ""))
        }
        return table
    }

    static func entityTableObject(_ table: EntityTable) -> [String: Any] {
        var object: [String: Any] = ["rowHeight": table.rowHeight, "collapsed": table.collapsed, "showKeys": table.showKeys,
                                     "showTypes": table.showTypes, "color": table.color.hex,
                                     "fields": table.fields.map { ["id": $0.id, "key": $0.key.rawValue, "name": $0.name, "type": $0.type] }]
        if let fill = table.headerFill { object["headerFill"] = fill.hex }
        if let fill = table.stripeFill { object["stripeFill"] = fill.hex }
        return object
    }
}
