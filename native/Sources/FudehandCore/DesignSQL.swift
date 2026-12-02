import Foundation

/// The databases Export SQL writes for (#267).
public enum SQLDialect: String, CaseIterable, Sendable {
    case mysql, postgresql, sqlserver, oracle

    /// The product's name, the same in every UI language.
    public var title: String {
        switch self { case .mysql: "MySQL"; case .postgresql: "PostgreSQL"; case .sqlserver: "SQL Server"; case .oracle: "Oracle" }
    }
}

/// The entity tables and relations to write as SQL. The text in it comes from the design document and is not trusted.
public struct SQLSchema: Equatable, Sendable {
    public var tables: [SQLTable]
    public var relations: [SQLRelation]
    public init(tables: [SQLTable], relations: [SQLRelation]) { self.tables = tables; self.relations = relations }

    /// The entity tables among `layers` and inside them, or all in the document when nil, with the connectors that join two of them.
    public init(_ document: DesignDocument, within layers: Set<String>? = nil) {
        tables = []; relations = []
        func visit(_ nodes: [DesignNode], included: Bool) {
            for node in nodes {
                let included = included || layers?.contains(node.id) == true
                if included, let table = node.table { tables.append(SQLTable(id: node.id, name: node.name, columns: table.fields)) }
                visit(node.children, included: included)
            }
        }
        visit(document.nodes, included: layers == nil)
        let ids = Set(tables.map(\.id))
        func end(_ end: ConnectorEnd) -> SQLRelation.End? {
            guard let attachment = end.attachment, ids.contains(attachment.node) else { return nil }
            switch attachment {
            case .smart(let id), .fixed(let id, _): return SQLRelation.End(table: id, column: nil)
            case .field(let id, let field, _): return SQLRelation.End(table: id, column: field)
            case .line: return nil
            }
        }
        document.forEach { node in
            guard let connector = node.connector, let from = end(connector.start), let to = end(connector.end) else { return }
            relations.append(SQLRelation(from: from, to: to))
        }
    }
}

public struct SQLTable: Equatable, Sendable {
    public var id: String
    public var name: String
    public var columns: [EntityField]
    public init(id: String, name: String, columns: [EntityField]) { self.id = id; self.name = name; self.columns = columns }
}

/// A connector between two tables. An end without a column is attached to the table as a whole.
public struct SQLRelation: Equatable, Sendable {
    public struct End: Equatable, Sendable {
        public var table: String
        public var column: String?
        public init(table: String, column: String?) { self.table = table; self.column = column }
    }
    public var from: End
    public var to: End
    public init(from: End, to: End) { self.from = from; self.to = to }
}

/// Something the SQL leaves out, named as it is in the design document.
public enum SQLWarning: Equatable, Sendable {
    /// A table without fields: most databases refuse one.
    case emptyTable(String)
    /// A foreign key whose other end is not the whole primary key of its table.
    case foreignKeyTarget(table: String, column: String)
    /// A foreign key whose column already has the type of another column it references.
    case foreignKeyType(table: String, column: String)
    /// A connector between two whole tables that both have FK fields, so either could hold the foreign key.
    case ambiguousRelation(String, String)
}

/// Writes CREATE TABLE and foreign key statements. Nothing from the document reaches the SQL except quoted names and checked
/// integers: a type is matched against the known ones and written from constants.
public enum DesignSQL {
    public static func generate(_ schema: SQLSchema, dialect: SQLDialect) -> (sql: String, warnings: [SQLWarning]) {
        var warnings = schema.tables.filter(\.columns.isEmpty).map { SQLWarning.emptyTable($0.name) }
        let tables = schema.tables.filter { !$0.columns.isEmpty }
        let byID = Dictionary(tables.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        let candidates = foreignKeys(schema.relations, byID)
        var parents: [ColumnKey: ColumnKey] = [:]
        for key in candidates.valid {
            for (child, parent) in zip(key.columns, key.references) where parents[ColumnKey(key.child, child)] == nil {
                parents[ColumnKey(key.child, child)] = ColumnKey(key.parent, parent)
            }
        }
        let types = columnTypes(tables, parents, dialect)
        warnings += candidates.invalid

        let tableNames = unique(tables.map(\.name), fallback: "table", dialect)
        let names = Dictionary(zip(tables.map(\.id), tableNames), uniquingKeysWith: { first, _ in first })
        var columnNames: [ColumnKey: String] = [:]
        var statements: [String] = []
        for table in tables {
            let quoted = unique(table.columns.map(\.name), fallback: "column", dialect)
            var lines: [String] = []
            for (column, name) in zip(table.columns, quoted) {
                let key = ColumnKey(table.id, column.id)
                columnNames[key] = name
                lines.append("  \(name) \(types[key]!)\(column.key == .primary ? " NOT NULL" : "")")
            }
            let primary = zip(table.columns, quoted).filter { $0.0.key == .primary }.map { $0.1 }
            if !primary.isEmpty { lines.append("  PRIMARY KEY (\(primary.joined(separator: ", ")))") }
            statements.append("CREATE TABLE \(names[table.id]!) (\n\(lines.joined(separator: ",\n"))\n);")
        }
        var constraints: [String] = []
        for key in candidates.valid {
            let matches = zip(key.columns, key.references).allSatisfy { types[ColumnKey(key.child, $0)] == types[ColumnKey(key.parent, $1)] }
            guard matches else {
                let table = byID[key.child]!
                let column = table.columns.first { $0.id == key.columns[0] }!
                warnings.append(.foreignKeyType(table: table.name, column: column.name))
                continue
            }
            let columns = key.columns.map { columnNames[ColumnKey(key.child, $0)]! }.joined(separator: ", ")
            let references = key.references.map { columnNames[ColumnKey(key.parent, $0)]! }.joined(separator: ", ")
            var constraint = ""
            if dialect == .mysql {
                // The name MySQL makes up adds to the table's name and may be too long.
                let suffix = "_fk_\(constraints.count + 1)"
                let name = truncate(clean(byID[key.child]!.name, dialect), dialect, reserving: suffix.count) + suffix
                constraint = "CONSTRAINT \(quote(name, dialect)) "
            }
            constraints.append("ALTER TABLE \(names[key.child]!) ADD \(constraint)FOREIGN KEY (\(columns)) REFERENCES \(names[key.parent]!) (\(references));")
        }
        if !constraints.isEmpty { statements.append(constraints.joined(separator: "\n")) }
        return (statements.isEmpty ? "" : statements.joined(separator: "\n\n") + "\n", warnings)
    }

    // MARK: Foreign keys

    private struct ColumnKey: Hashable {
        var table: String
        var column: String
        init(_ table: String, _ column: String) { self.table = table; self.column = column }
    }

    private struct ForeignKey {
        var child: String
        var columns: [String]
        var parent: String
        var references: [String]
    }

    /// The foreign keys the relations state: the child is the end on a column marked FK, or on a table with only
    /// one; an end on the column itself comes first. A foreign key
    /// must reference its parent's whole primary key, so the relations to a composite one are read together.
    private static func foreignKeys(_ relations: [SQLRelation], _ tables: [String: SQLTable]) -> (valid: [ForeignKey], invalid: [SQLWarning]) {
        var pairs: [(child: ColumnKey, parent: ColumnKey)] = []
        var valid: [ForeignKey] = [], invalid: [SQLWarning] = []
        for relation in relations {
            guard let from = tables[relation.from.table], let to = tables[relation.to.table] else { continue }
            var fromForeign = foreignColumn(relation.from, from), toForeign = foreignColumn(relation.to, to)
            if relation.from.column == nil, relation.to.column == nil, from.id != to.id,
               [from, to].allSatisfy({ $0.columns.contains { $0.key == .foreign } }) {
                invalid.append(.ambiguousRelation(from.name, to.name))
                continue
            }
            if fromForeign != nil, toForeign != nil {
                switch (relation.from.column, relation.to.column) {
                case (nil, _?): fromForeign = nil
                case (_?, nil): toForeign = nil
                default: break
                }
            }
            guard let column = fromForeign ?? toForeign else { continue }
            let reversed = fromForeign == nil
            let child = reversed ? (to, column) : (from, column)
            let parent = reversed ? (relation.from, from) : (relation.to, to)
            let primary = parent.1.columns.filter { $0.key == .primary }
            let target = parent.0.column ?? (primary.count == 1 ? primary[0].id : nil)
            let pair = (child: ColumnKey(child.0.id, child.1.id), parent: ColumnKey(parent.1.id, target ?? ""))
            if !pairs.contains(where: { $0.child == pair.child && $0.parent == pair.parent }) { pairs.append(pair) }
        }

        var done: Set<[String]> = []
        for pair in pairs {
            let primary = tables[pair.parent.table]!.columns.filter { $0.key == .primary }.map(\.id)
            if primary == [pair.parent.column] {
                valid.append(ForeignKey(child: pair.child.table, columns: [pair.child.column], parent: pair.parent.table, references: primary))
                continue
            }
            guard done.insert([pair.child.table, pair.parent.table]).inserted else { continue }
            let group = pairs.filter { $0.child.table == pair.child.table && $0.parent.table == pair.parent.table }
            let columns = primary.compactMap { id in group.first { $0.parent.column == id }?.child.column }
            if !primary.isEmpty, group.count == primary.count, columns.count == primary.count, Set(columns).count == columns.count {
                valid.append(ForeignKey(child: pair.child.table, columns: columns, parent: pair.parent.table, references: primary))
            } else {
                let table = tables[pair.child.table]!
                invalid.append(.foreignKeyTarget(table: table.name, column: table.columns.first { $0.id == pair.child.column }!.name))
            }
        }
        return (valid, invalid)
    }

    private static func foreignColumn(_ end: SQLRelation.End, _ table: SQLTable) -> EntityField? {
        let marked = table.columns.filter { $0.key == .foreign }
        guard let id = end.column else { return marked.count == 1 ? marked[0] : nil }
        return marked.first { $0.id == id }
    }

    // MARK: Types

    /// Every column's SQL type. A foreign key column takes the type of the column it references, since databases refuse two that differ.
    private static func columnTypes(_ tables: [SQLTable], _ parents: [ColumnKey: ColumnKey], _ dialect: SQLDialect) -> [ColumnKey: String] {
        var declared: [ColumnKey: (type: String, keyParts: Int)] = [:]
        for table in tables {
            let parts = table.columns.filter { $0.key == .primary }.count
            for column in table.columns { declared[ColumnKey(table.id, column.id)] = (column.type, column.key == .primary ? parts : 0) }
        }
        return Dictionary(uniqueKeysWithValues: declared.keys.map { key in
            let source = declared[parents[key] ?? key]!
            return (key, sqlType(source.type, keyParts: source.keyParts, dialect))
        })
    }

    /// `keyParts` is the number of columns in the primary key the column belongs to, 0 for none.
    private static func sqlType(_ declared: String, keyParts: Int, _ dialect: SQLDialect) -> String {
        let type = SQLType(declared).flatMap { $0.fits(dialect) ? $0 : nil } ?? .text
        if keyParts > 0, !type.fitsKey(of: keyParts, dialect) {
            return SQLType.varchar(min(255, SQLType.keyLength(dialect) / keyParts)).name(dialect)
        }
        return type.name(dialect)
    }

    // MARK: Names

    /// Column names the databases keep for themselves, quoted or not.
    private static let reserved: [SQLDialect: Set<String>] = [.postgresql: ["ctid", "xmin", "xmax", "cmin", "cmax", "tableoid"], .oracle: ["ROWID"]]

    /// Each name cleaned, made unique ignoring case and accents, and quoted.
    private static func unique(_ names: [String], fallback: String, _ dialect: SQLDialect) -> [String] {
        let cleaned = names.enumerated().map { index, name in
            var text = clean(name, dialect)
            // SQL Server makes a temporary table of a name that starts with #.
            if dialect == .sqlserver {
                let hashes = text.unicodeScalars.prefix { $0 == "#" }.count
                text = String(repeating: "_", count: hashes) + String(text.unicodeScalars.dropFirst(hashes))
            }
            if reserved[dialect]?.contains(text) == true { text += "_" }
            return text.isEmpty ? "\(fallback)_\(index + 1)" : text
        }
        func fold(_ name: String) -> String { name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) }
        var used: Set<String> = []
        return cleaned.map { name in
            var candidate = name, number = 2
            while !used.insert(fold(candidate)).inserted {
                let suffix = "_\(number)"
                candidate = truncate(name, dialect, reserving: suffix.count) + suffix
                number += 1
            }
            return quote(candidate, dialect)
        }
    }

    /// One line of printable text the database can hold in a name, within its length limit.
    private static func clean(_ name: String, _ dialect: SQLDialect) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .unassigned, .privateUse, .surrogate: scalars.append(" ")
            default:
                let replaced = (dialect == .mysql && scalar.value > 0xFFFF) || (dialect == .oracle && scalar == "\"")
                scalars.append(replaced ? "_" : scalar)
            }
        }
        return truncate(String(scalars).trimmingCharacters(in: .whitespaces), dialect, reserving: 0).trimmingCharacters(in: .whitespaces)
    }

    private static func truncate(_ name: String, _ dialect: SQLDialect, reserving reserved: Int) -> String {
        func length(_ text: String) -> Int {
            switch dialect {
            case .mysql: text.unicodeScalars.count
            case .sqlserver: text.utf16.count
            case .postgresql, .oracle: text.utf8.count
            }
        }
        let limit = switch dialect { case .mysql: 64; case .postgresql: 63; case .sqlserver, .oracle: 128 }
        var result = name
        while length(result) > limit - reserved { result.unicodeScalars.removeLast() }
        return result
    }

    /// Doubles the closing quote scalar by scalar: string replacement would miss one that a combining mark follows.
    private static func quote(_ name: String, _ dialect: SQLDialect) -> String {
        let (open, close): (Unicode.Scalar, Unicode.Scalar) = switch dialect {
        case .mysql: ("`", "`")
        case .sqlserver: ("[", "]")
        case .postgresql, .oracle: ("\"", "\"")
        }
        var result = String.UnicodeScalarView([open])
        for scalar in name.unicodeScalars {
            if scalar == close { result.append(close) }
            result.append(scalar)
        }
        result.append(close)
        return String(result)
    }
}

/// A field type Export SQL knows, read from a name with up to two integer arguments, e.g. `VARCHAR(255)` or `DECIMAL(10,2)`.
private enum SQLType {
    case boolean, tinyint, smallint, integer, bigint
    case decimal(Int?, Int?), real, double
    case char(Int), varchar(Int), text, longText
    case date, time(Int?), timestamp(Int?), timestampTZ(Int?)
    case uuid, json, binary(Int), blob

    init?(_ declared: String) {
        let pattern = #/\s*([A-Za-z][A-Za-z0-9_]*(?:\s+[A-Za-z]+)*)\s*(?:\(\s*([0-9]{1,9})\s*(?:,\s*([0-9]{1,9})\s*)?\))?\s*/#
        guard declared.utf8.count <= 64, let match = declared.wholeMatch(of: pattern) else { return nil }
        let name = match.1.uppercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let first = match.2.flatMap { Int($0) }, second = match.3.flatMap { Int($0) }
        guard let type = SQLType.named(name, first, second) else { return nil }
        self = type
    }

    private static func named(_ name: String, _ first: Int?, _ second: Int?) -> SQLType? {
        // Only decimals take two arguments.
        switch name {
        case "DECIMAL", "NUMERIC", "DEC", "NUMBER":
            if let first, first < 1 || (second ?? 0) > first { return nil }
            return .decimal(first, second)
        default: if second != nil { return nil }
        }
        switch name {
        case "CHAR", "NCHAR", "CHARACTER": return first == 0 ? nil : .char(first ?? 1)
        case "VARCHAR", "NVARCHAR", "VARCHAR2", "NVARCHAR2", "CHARACTER VARYING", "CHAR VARYING", "STRING":
            return first == 0 ? nil : .varchar(first ?? 255)
        case "BINARY", "VARBINARY", "RAW": return first == 0 ? nil : .binary(first ?? 255)
        case "TIME": return .time(first)
        case "DATETIME", "DATETIME2", "TIMESTAMP": return .timestamp(first)
        case "TIMESTAMPTZ", "DATETIMEOFFSET": return .timestampTZ(first)
        case "FLOAT":
            guard let first else { return .double }
            return (1...53).contains(first) ? (first <= 24 ? .real : .double) : nil
        case "BIT": return (first ?? 1) == 1 ? .boolean : nil
        // MySQL writes a display width, which says nothing about the values.
        case "TINYINT", "INT1": return .tinyint
        case "SMALLINT", "INT2", "YEAR", "SMALLSERIAL": return .smallint
        case "INT", "INTEGER", "INT4", "MEDIUMINT", "SERIAL": return .integer
        case "BIGINT", "INT8", "BIGSERIAL": return .bigint
        default: if first != nil { return nil }
        }
        switch name {
        case "BOOL", "BOOLEAN": return .boolean
        case "REAL", "FLOAT4", "BINARY_FLOAT": return .real
        case "DOUBLE", "BINARY_DOUBLE", "DOUBLE PRECISION", "FLOAT8": return .double
        case "MONEY": return .decimal(19, 4)
        case "TEXT", "TINYTEXT", "NTEXT": return .text
        case "MEDIUMTEXT", "LONGTEXT", "CLOB", "NCLOB": return .longText
        case "DATE": return .date
        case "SMALLDATETIME": return .timestamp(nil)
        case "TIMESTAMP WITH TIME ZONE": return .timestampTZ(nil)
        case "UUID", "UNIQUEIDENTIFIER", "GUID": return .uuid
        case "JSON", "JSONB": return .json
        case "BLOB", "TINYBLOB", "MEDIUMBLOB", "LONGBLOB", "BYTEA", "IMAGE": return .blob
        default: return nil
        }
    }

    /// Whether the precision or length is within the database's limits.
    func fits(_ dialect: SQLDialect) -> Bool {
        switch self {
        case let .decimal(precision, scale):
            let limit: (Int, Int) = switch dialect { case .mysql: (65, 30); case .postgresql: (1000, 1000); case .sqlserver, .oracle: (38, 38) }
            return (precision ?? 1) <= limit.0 && (scale ?? 0) <= limit.1
        case let .char(length):
            return length <= [.mysql: 255, .postgresql: 10_485_760, .sqlserver: 4000, .oracle: 2000][dialect]!
        case let .varchar(length):
            return length <= [.mysql: 16_383, .postgresql: 10_485_760, .sqlserver: 4000, .oracle: 4000][dialect]!
        case let .time(digits), let .timestamp(digits), let .timestampTZ(digits):
            return (digits ?? 0) <= [.mysql: 6, .postgresql: 6, .sqlserver: 7, .oracle: 9][dialect]!
        default: return true
        }
    }

    /// The characters a primary key of text columns can hold in all. PostgreSQL and Oracle set no useful limit when a table is made.
    static func keyLength(_ dialect: SQLDialect) -> Int { [.mysql: 768, .postgresql: 2700, .sqlserver: 450, .oracle: 1500][dialect]! }

    func fitsKey(of parts: Int, _ dialect: SQLDialect) -> Bool {
        switch self {
        case let .char(length), let .varchar(length), let .binary(length): return dialect == .postgresql || length <= SQLType.keyLength(dialect) / parts
        case .text, .longText, .json, .blob: return dialect == .postgresql
        case .timestampTZ: return dialect != .oracle
        default: return true
        }
    }

    func name(_ dialect: SQLDialect) -> String {
        func pick(_ mysql: String, _ postgresql: String, _ sqlserver: String, _ oracle: String) -> String {
            switch dialect { case .mysql: mysql; case .postgresql: postgresql; case .sqlserver: sqlserver; case .oracle: oracle }
        }
        func digits(_ value: Int?) -> String { value.map { "(\($0))" } ?? "" }
        switch self {
        case .boolean: return pick("BOOLEAN", "BOOLEAN", "BIT", "NUMBER(1)")
        case .tinyint: return pick("TINYINT", "SMALLINT", "SMALLINT", "NUMBER(3)")
        case .smallint: return pick("SMALLINT", "SMALLINT", "SMALLINT", "NUMBER(5)")
        case .integer: return pick("INT", "INTEGER", "INT", "NUMBER(10)")
        case .bigint: return pick("BIGINT", "BIGINT", "BIGINT", "NUMBER(19)")
        case let .decimal(precision, scale):
            let arguments = precision.map { p in "(\(p)\(scale.map { ",\($0)" } ?? ""))" } ?? ""
            return pick("DECIMAL", "NUMERIC", "DECIMAL", "NUMBER") + arguments
        case .real: return pick("FLOAT", "REAL", "REAL", "BINARY_FLOAT")
        case .double: return pick("DOUBLE", "DOUBLE PRECISION", "FLOAT", "BINARY_DOUBLE")
        case let .char(n): return pick("CHAR(\(n))", "CHAR(\(n))", "NCHAR(\(n))", "CHAR(\(n) CHAR)")
        case let .varchar(n): return pick("VARCHAR(\(n))", "VARCHAR(\(n))", "NVARCHAR(\(n))", "VARCHAR2(\(n) CHAR)")
        case .text: return pick("TEXT", "TEXT", "NVARCHAR(MAX)", "CLOB")
        case .longText: return pick("LONGTEXT", "TEXT", "NVARCHAR(MAX)", "CLOB")
        case .date: return "DATE"
        case let .time(p):
            return pick("TIME\(digits(p))", "TIME\(digits(p))", "TIME\(digits(p))", "INTERVAL DAY(0) TO SECOND\(digits(p))")
        case let .timestamp(p): return pick("DATETIME", "TIMESTAMP", "DATETIME2", "TIMESTAMP") + digits(p)
        case let .timestampTZ(p):
            return pick("TIMESTAMP\(digits(p))", "TIMESTAMPTZ\(digits(p))", "DATETIMEOFFSET\(digits(p))", "TIMESTAMP\(digits(p)) WITH TIME ZONE")
        case .uuid: return pick("CHAR(36)", "UUID", "UNIQUEIDENTIFIER", "RAW(16)")
        case .json: return pick("JSON", "JSONB", "NVARCHAR(MAX)", "CLOB")
        case let .binary(n):
            return pick(n <= 16_383 ? "VARBINARY(\(n))" : "LONGBLOB", "BYTEA", n <= 8000 ? "VARBINARY(\(n))" : "VARBINARY(MAX)",
                        n <= 2000 ? "RAW(\(n))" : "BLOB")
        case .blob: return pick("LONGBLOB", "BYTEA", "VARBINARY(MAX)", "BLOB")
        }
    }
}
