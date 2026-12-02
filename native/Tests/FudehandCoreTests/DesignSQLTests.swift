import Foundation
import Testing
import FudehandCore

private func column(_ name: String, _ type: String = "INT", pk: Bool = false, fk: Bool = false) -> EntityField {
    EntityField(id: name, key: pk ? .primary : fk ? .foreign : .none, name: name, type: type)
}

private func sql(_ tables: [SQLTable], _ relations: [SQLRelation] = [], _ dialect: SQLDialect = .postgresql) -> String {
    DesignSQL.generate(SQLSchema(tables: tables, relations: relations), dialect: dialect).sql
}

/// The SQL type `declared` becomes, read from a one-column table.
private func type(_ declared: String, _ dialect: SQLDialect, pk: Bool = false) -> String {
    let lines = sql([SQLTable(id: "t", name: "t", columns: [column("c", declared, pk: pk)])], [], dialect).split(separator: "\n")
    let line = lines[1].trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
    return String(line.dropFirst(4)).replacingOccurrences(of: " NOT NULL", with: "")
}

private func relation(_ from: (String, String?), _ to: (String, String?)) -> SQLRelation {
    SQLRelation(from: .init(table: from.0, column: from.1), to: .init(table: to.0, column: to.1))
}

private let users = SQLTable(id: "users", name: "users", columns: [column("id", "BIGINT", pk: true), column("email", "VARCHAR(255)")])
private let orders = SQLTable(id: "orders", name: "orders", columns: [
    column("id", pk: true), column("user_id", "BIGINT", fk: true), column("total", "DECIMAL(10,2)")])

@Test func writesWholeScriptForEachDatabase() {
    let link = relation(("users", "id"), ("orders", "user_id"))
    #expect(sql([users, orders], [link], .mysql) == """
    CREATE TABLE `users` (
      `id` BIGINT NOT NULL,
      `email` VARCHAR(255),
      PRIMARY KEY (`id`)
    );

    CREATE TABLE `orders` (
      `id` INT NOT NULL,
      `user_id` BIGINT,
      `total` DECIMAL(10,2),
      PRIMARY KEY (`id`)
    );

    ALTER TABLE `orders` ADD CONSTRAINT `orders_fk_1` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`);

    """)
    #expect(sql([users, orders], [link], .postgresql) == """
    CREATE TABLE "users" (
      "id" BIGINT NOT NULL,
      "email" VARCHAR(255),
      PRIMARY KEY ("id")
    );

    CREATE TABLE "orders" (
      "id" INTEGER NOT NULL,
      "user_id" BIGINT,
      "total" NUMERIC(10,2),
      PRIMARY KEY ("id")
    );

    ALTER TABLE "orders" ADD FOREIGN KEY ("user_id") REFERENCES "users" ("id");

    """)
    #expect(sql([users, orders], [link], .sqlserver) == """
    CREATE TABLE [users] (
      [id] BIGINT NOT NULL,
      [email] NVARCHAR(255),
      PRIMARY KEY ([id])
    );

    CREATE TABLE [orders] (
      [id] INT NOT NULL,
      [user_id] BIGINT,
      [total] DECIMAL(10,2),
      PRIMARY KEY ([id])
    );

    ALTER TABLE [orders] ADD FOREIGN KEY ([user_id]) REFERENCES [users] ([id]);

    """)
    #expect(sql([users, orders], [link], .oracle) == """
    CREATE TABLE "users" (
      "id" NUMBER(19) NOT NULL,
      "email" VARCHAR2(255 CHAR),
      PRIMARY KEY ("id")
    );

    CREATE TABLE "orders" (
      "id" NUMBER(10) NOT NULL,
      "user_id" NUMBER(19),
      "total" NUMBER(10,2),
      PRIMARY KEY ("id")
    );

    ALTER TABLE "orders" ADD FOREIGN KEY ("user_id") REFERENCES "users" ("id");

    """)
}

@Test(arguments: [
    ("varchar ( 40 )", ["VARCHAR(40)", "VARCHAR(40)", "NVARCHAR(40)", "VARCHAR2(40 CHAR)"]),
    ("VARCHAR", ["VARCHAR(255)", "VARCHAR(255)", "NVARCHAR(255)", "VARCHAR2(255 CHAR)"]),
    ("CHAR(2)", ["CHAR(2)", "CHAR(2)", "NCHAR(2)", "CHAR(2 CHAR)"]),
    ("INT(11)", ["INT", "INTEGER", "INT", "NUMBER(10)"]),
    ("serial", ["INT", "INTEGER", "INT", "NUMBER(10)"]),
    ("TINYINT", ["TINYINT", "SMALLINT", "SMALLINT", "NUMBER(3)"]),
    ("BOOLEAN", ["BOOLEAN", "BOOLEAN", "BIT", "NUMBER(1)"]),
    ("NUMBER", ["DECIMAL", "NUMERIC", "DECIMAL", "NUMBER"]),
    ("double  precision", ["DOUBLE", "DOUBLE PRECISION", "FLOAT", "BINARY_DOUBLE"]),
    ("DATE", ["DATE", "DATE", "DATE", "DATE"]),
    ("TIME", ["TIME", "TIME", "TIME", "INTERVAL DAY(0) TO SECOND"]),
    ("DATETIME(3)", ["DATETIME(3)", "TIMESTAMP(3)", "DATETIME2(3)", "TIMESTAMP(3)"]),
    ("TIMESTAMPTZ", ["TIMESTAMP", "TIMESTAMPTZ", "DATETIMEOFFSET", "TIMESTAMP WITH TIME ZONE"]),
    ("UUID", ["CHAR(36)", "UUID", "UNIQUEIDENTIFIER", "RAW(16)"]),
    ("JSON", ["JSON", "JSONB", "NVARCHAR(MAX)", "CLOB"]),
    ("TEXT", ["TEXT", "TEXT", "NVARCHAR(MAX)", "CLOB"]),
    ("LONGTEXT", ["LONGTEXT", "TEXT", "NVARCHAR(MAX)", "CLOB"]),
    ("BLOB", ["LONGBLOB", "BYTEA", "VARBINARY(MAX)", "BLOB"]),
    ("VARBINARY(16)", ["VARBINARY(16)", "BYTEA", "VARBINARY(16)", "RAW(16)"]),
])
func mapsTypesPerDatabase(declared: String, expected: [String]) {
    #expect(SQLDialect.allCases.map { type(declared, $0) } == expected)
}

@Test(arguments: [
    "", "MONEYBAG", "INT); DROP TABLE users; --", "VARCHAR(255) DEFAULT 'x'", "VARCHAR(1,2)", "DECIMAL(1,2,3)", "DECIMAL(-1)",
    "DECIMAL(2,3)", "DECIMAL(0)", "INT\n;GO", "VARCHAR(0)", "VARCHAR(99999999999999999999)", "VARCHAR(１２)", "DATE(3)", "DATETIME(99)",
    "VARCHAR(255", "INT/**/", "DECIMAL(2000,2)", "FLOAT(54)",
])
func unrecognizedTypesBecomeTheDefaultTextType(declared: String) {
    #expect(SQLDialect.allCases.map { type(declared, $0) } == ["TEXT", "TEXT", "NVARCHAR(MAX)", "CLOB"])
}

@Test func checksPrecisionAndLengthLimitsPerDatabase() {
    #expect(SQLDialect.allCases.map { type("DECIMAL(65,30)", $0) } == ["DECIMAL(65,30)", "NUMERIC(65,30)", "NVARCHAR(MAX)", "CLOB"])
    #expect(SQLDialect.allCases.map { type("VARCHAR(5000)", $0) } == ["VARCHAR(5000)", "VARCHAR(5000)", "NVARCHAR(MAX)", "CLOB"])
    #expect(SQLDialect.allCases.map { type("CHAR(300)", $0) } == ["TEXT", "CHAR(300)", "NCHAR(300)", "CHAR(300 CHAR)"])
    #expect(SQLDialect.allCases.map { type("TIME(7)", $0) } == ["TEXT", "TEXT", "TIME(7)", "INTERVAL DAY(0) TO SECOND(7)"])
}

@Test func keyColumnsUseTypesThatCanBeIndexed() {
    #expect(SQLDialect.allCases.map { type("TEXT", $0, pk: true) } == ["VARCHAR(255)", "TEXT", "NVARCHAR(255)", "VARCHAR2(255 CHAR)"])
    #expect(SQLDialect.allCases.map { type("nonsense;", $0, pk: true) } == ["VARCHAR(255)", "TEXT", "NVARCHAR(255)", "VARCHAR2(255 CHAR)"])
    #expect(type("VARCHAR(2000)", .mysql, pk: true) == "VARCHAR(255)" && type("VARCHAR(2000)", .sqlserver, pk: true) == "NVARCHAR(255)")
    #expect(type("TIMESTAMPTZ", .oracle, pk: true) == "VARCHAR2(255 CHAR)")
    // Four columns share MySQL's 3072-byte (768-character) index limit.
    let wide = SQLTable(id: "w", name: "w", columns: (1...4).map { column("c\($0)", "TEXT", pk: true) })
    #expect(sql([wide], [], .mysql).contains("`c4` VARCHAR(192) NOT NULL"))
}

@Test func quotesAndEscapesNames() {
    let evil = "a`b\"c]d'; DROP TABLE x; --"
    let table = SQLTable(id: "t", name: evil, columns: [column(evil)])
    #expect(sql([table], [], .mysql).hasPrefix("CREATE TABLE `a``b\"c]d'; DROP TABLE x; --` (\n  `a``b\"c]d'; DROP TABLE x; --` INT"))
    #expect(sql([table], [], .postgresql).hasPrefix("CREATE TABLE \"a`b\"\"c]d'; DROP TABLE x; --\" ("))
    #expect(sql([table], [], .sqlserver).hasPrefix("CREATE TABLE [a`b\"c]]d'; DROP TABLE x; --] ("))
    // Oracle has no escape for a double quote in a name.
    #expect(sql([table], [], .oracle).hasPrefix("CREATE TABLE \"a`b_c]d'; DROP TABLE x; --\" ("))
}

@Test func namesStayOnOneLineWithinTheLengthLimit() {
    for dialect in SQLDialect.allCases {
        let text = sql([SQLTable(id: "t", name: "a\u{0}\r\nGO\u{2028}/\n", columns: [column("c")])], [], dialect)
        #expect(text.split(whereSeparator: \.isNewline).count == 3)
        #expect(!text.contains("\u{0}"))
    }
    let long = String(repeating: "表", count: 200)
    #expect(sql([SQLTable(id: "t", name: long, columns: [column("c")])], [], .mysql).contains("`\(String(repeating: "表", count: 64))`"))
    #expect(sql([SQLTable(id: "t", name: long, columns: [column("c")])], [], .postgresql).contains("\"\(String(repeating: "表", count: 21))\""))
    #expect(sql([SQLTable(id: "t", name: long, columns: [column("c")])], [], .sqlserver).contains("[\(String(repeating: "表", count: 128))]"))
    #expect(sql([SQLTable(id: "t", name: long, columns: [column("c")])], [], .oracle).contains("\"\(String(repeating: "表", count: 42))\""))
    // MySQL names hold no characters outside the Basic Multilingual Plane.
    #expect(sql([SQLTable(id: "t", name: "a😀", columns: [column("c")])], [], .mysql).contains("`a_`"))
}

@Test func emptyAndRepeatedNamesBecomeUnique() {
    let a = SQLTable(id: "a", name: " ", columns: [column(""), column("x"), column("X")])
    let b = SQLTable(id: "b", name: "User", columns: [column("c")]), c = SQLTable(id: "c", name: "user", columns: [column("c")])
    let text = sql([a, b, c])
    #expect(text.contains("\"table_1\"") && text.contains("\"column_1\"") && text.contains("\"X_2\""))
    #expect(text.contains("\"User\"") && text.contains("\"user_2\""))
}

@Test func foreignKeySideIsTheMarkedColumnWhicheverWayTheLineWasDrawn() {
    let expected = "ALTER TABLE \"orders\" ADD FOREIGN KEY (\"user_id\") REFERENCES \"users\" (\"id\");"
    #expect(sql([users, orders], [relation(("users", "id"), ("orders", "user_id"))]).contains(expected))
    #expect(sql([users, orders], [relation(("orders", "user_id"), ("users", "id"))]).contains(expected))
    // Attached to whole tables: the only FK column and the only PK column.
    #expect(sql([users, orders], [relation(("orders", nil), ("users", nil))]).contains(expected))
}

@Test func unmarkedRelationsAndUnexportedTablesMakeNoForeignKey() {
    #expect(!sql([users, orders], [relation(("users", "id"), ("orders", "id"))]).contains("FOREIGN KEY"))
    #expect(!sql([orders], [relation(("users", "id"), ("orders", "user_id"))]).contains("FOREIGN KEY"))
}

@Test func foreignKeysThatCannotBeLegalAreLeftOutWithAWarning() {
    let schema = SQLSchema(tables: [users, orders], relations: [relation(("users", "email"), ("orders", "user_id"))])
    let result = DesignSQL.generate(schema, dialect: .postgresql)
    #expect(!result.sql.contains("FOREIGN KEY"))
    #expect(result.warnings == [.foreignKeyTarget(table: "orders", column: "user_id")])
    let empty = DesignSQL.generate(SQLSchema(tables: [SQLTable(id: "e", name: "e", columns: [])], relations: []), dialect: .mysql)
    #expect(empty.sql.isEmpty && empty.warnings == [.emptyTable("e")])
}

@Test func relationsToAllColumnsOfACompositeKeyMakeOneForeignKey() {
    let line = SQLTable(id: "line", name: "line", columns: [column("order", pk: true), column("no", pk: true)])
    let note = SQLTable(id: "note", name: "note", columns: [column("o", fk: true), column("n", fk: true)])
    let both = [relation(("note", "n"), ("line", "no")), relation(("note", "o"), ("line", "order"))]
    #expect(sql([line, note], both).contains("ADD FOREIGN KEY (\"o\", \"n\") REFERENCES \"line\" (\"order\", \"no\");"))
    let half = DesignSQL.generate(SQLSchema(tables: [line, note], relations: [both[0]]), dialect: .mysql)
    #expect(!half.sql.contains("FOREIGN KEY") && half.warnings.count == 1)
}

@Test func foreignKeyColumnTakesTheTypeOfTheColumnItReferences() {
    let a = SQLTable(id: "a", name: "a", columns: [column("id", "UUID", pk: true)])
    let b = SQLTable(id: "b", name: "b", columns: [column("aid", "TEXT", fk: true)])
    #expect(sql([b, a], [relation(("b", "aid"), ("a", "id"))]).contains("\"aid\" UUID"))
}

@Test func foreignKeyToTwoColumnsOfDifferentTypesKeepsTheFirst() {
    let a = SQLTable(id: "a", name: "a", columns: [column("id", "UUID", pk: true)])
    let b = SQLTable(id: "b", name: "b", columns: [column("id", "INT", pk: true)])
    let c = SQLTable(id: "c", name: "c", columns: [column("x", fk: true)])
    let schema = SQLSchema(tables: [a, b, c], relations: [relation(("c", "x"), ("a", "id")), relation(("c", "x"), ("b", "id"))])
    let result = DesignSQL.generate(schema, dialect: .postgresql)
    #expect(result.sql.contains("REFERENCES \"a\"") && !result.sql.contains("REFERENCES \"b\""))
    #expect(result.warnings == [.foreignKeyType(table: "c", column: "x")])
}

@Test func selfReferencesAndRepeatedLinesAreSafe() {
    let node = SQLTable(id: "node", name: "node", columns: [column("id", pk: true), column("parent", fk: true)])
    let link = relation(("node", "parent"), ("node", "id"))
    #expect(sql([node], [link, link]).components(separatedBy: "FOREIGN KEY").count == 2)
}

@Test(arguments: ["\u{301}", "\u{FE0F}", "\u{20DD}"]) func escapesQuotesFollowedByCombiningMarks(_ mark: String) {
    let open: [SQLDialect: Character] = [.mysql: "`", .postgresql: "\"", .sqlserver: "["]
    for (dialect, quote) in [SQLDialect.mysql: "`", .postgresql: "\"", .sqlserver: "]"] {
        let text = sql([SQLTable(id: "t", name: "x\(quote)\(mark) (a int); DROP TABLE users; --", columns: [column("c")])], [], dialect)
        let first = String(text.split(separator: "\n")[0])
        #expect(Array(first.unicodeScalars) == Array("CREATE TABLE \(open[dialect]!)x\(quote)\(quote)\(mark) (a int); DROP TABLE users; --\(quote) (".unicodeScalars))
    }
}

@Test func escapesQuotesAfterPrependedLetters() {
    let text = sql([SQLTable(id: "t", name: "x\u{D4E}\"", columns: [column("c")])])
    #expect(Array(text.unicodeScalars).filter { $0 == "\"" }.count == 6)
}

@Test func explicitForeignKeyFieldWinsOverTheTablesOnlyOne() {
    let lines = SQLTable(id: "lines", name: "lines", columns: [column("id", pk: true), column("order_id", fk: true)])
    let text = sql([orders, lines], [relation(("orders", nil), ("lines", "order_id"))])
    #expect(text.contains(#"ALTER TABLE "lines" ADD FOREIGN KEY ("order_id") REFERENCES "orders" ("id");"#))
    #expect(!text.contains(#"ALTER TABLE "orders""#))
}

@Test func relationBetweenTwoTablesThatCouldBothBeTheChildIsLeftOut() {
    let lines = SQLTable(id: "lines", name: "lines", columns: [column("id", pk: true), column("order_id", fk: true)])
    let result = DesignSQL.generate(SQLSchema(tables: [orders, lines], relations: [relation(("orders", nil), ("lines", nil))]), dialect: .mysql)
    #expect(!result.sql.contains("FOREIGN KEY"))
    #expect(result.warnings == [.ambiguousRelation("orders", "lines")])
}

@Test func relationBetweenWholeTablesIsAmbiguousHoweverManyForeignKeyFieldsTheyHave() {
    let lines = SQLTable(id: "lines", name: "lines", columns: [column("id", pk: true), column("order_id", fk: true), column("product_id", fk: true)])
    for link in [relation(("orders", nil), ("lines", nil)), relation(("lines", nil), ("orders", nil))] {
        let result = DesignSQL.generate(SQLSchema(tables: [orders, lines], relations: [link]), dialect: .mysql)
        #expect(!result.sql.contains("FOREIGN KEY"))
        #expect(result.warnings.count == 1 && !result.warnings.contains(.foreignKeyTarget(table: "orders", column: "user_id")))
    }
}

@Test func mysqlForeignKeyNamesAreUniqueAndWithinTheLimit() {
    let name = String(repeating: "`", count: 64)
    let child = SQLTable(id: "child", name: name, columns: [column("a", "BIGINT", fk: true), column("b", "BIGINT", fk: true)])
    let text = sql([users, child], [relation(("users", "id"), ("child", "a")), relation(("users", "id"), ("child", "b"))], .mysql)
    for number in 1...2 {
        let expected = String(repeating: "``", count: 59) + "_fk_\(number)"
        #expect(text.contains("ADD CONSTRAINT `\(expected)` FOREIGN KEY"))
    }
}

@Test func shortBinaryPrimaryKeysStayBinary() {
    #expect(type("BINARY(16)", .mysql, pk: true) == "VARBINARY(16)")
    #expect(type("BINARY(16)", .sqlserver, pk: true) == "VARBINARY(16)")
    #expect(type("BINARY(16)", .oracle, pk: true) == "RAW(16)")
    #expect(type("VARBINARY(5000)", .mysql, pk: true) == "VARCHAR(255)")
}

@Test func namesTheDatabaseTreatsSpeciallyAreChanged() {
    #expect(sql([SQLTable(id: "t", name: "##tmp", columns: [column("c")])], [], .sqlserver).contains("CREATE TABLE [__tmp]"))
    #expect(sql([SQLTable(id: "t", name: "#\u{301}t", columns: [column("c")])], [], .sqlserver).unicodeScalars.contains("#") == false)
    #expect(sql([SQLTable(id: "t", name: "t", columns: [column("ctid")])]).contains(#""ctid_""#))
    #expect(sql([SQLTable(id: "t", name: "t", columns: [column("ROWID")])], [], .oracle).contains(#""ROWID_""#))
}

// MARK: Reading the document

private func table(_ id: String, _ fields: [EntityField]) -> DesignNode {
    var node = DesignNode(id: id, type: .entityTable, name: id, x: 0, y: 0, width: 240, height: 112)
    node.table = EntityTable(fields: fields)
    return node
}

private func connector(_ id: String, _ start: ConnectorAttachment?, _ end: ConnectorAttachment?) -> DesignNode {
    var node = DesignNode(id: id, type: .connector, name: id, x: 0, y: 0, width: 1, height: 1)
    node.connector = DesignConnector(start: ConnectorEnd(attachment: start), end: ConnectorEnd(attachment: end))
    return node
}

/// `users` and a frame holding `orders` and `lines`, with relations between them and connectors that are not relations.
private let diagram: DesignDocument = {
    var frame = DesignNode(id: "frame", type: .frame, name: "frame", x: 0, y: 0, width: 500, height: 500)
    frame.children = [table("orders", orders.columns),
                      table("lines", [column("id", pk: true), column("order_id", fk: true)]),
                      connector("c2", .field("orders", "id", nil), .field("lines", "order_id", .left))]
    let note = DesignNode(id: "note", type: .rectangle, name: "note", x: 0, y: 0, width: 10, height: 10)
    return DesignDocument(nodes: [table("users", users.columns), frame, note,
                                  connector("c1", .field("users", "id", .right), .field("orders", "user_id", nil)),
                                  connector("c3", .smart("users"), .fixed("note", Point(x: 0, y: 0))),
                                  connector("c4", .line("c1", 0.5), .smart("users")), connector("c5", nil, .smart("users"))])
}()

@Test func readsEveryTableAndRelationInTheDocument() {
    let schema = SQLSchema(diagram)
    #expect(schema.tables.map(\.id) == ["users", "orders", "lines"])
    #expect(schema.tables[0] == SQLTable(id: "users", name: "users", columns: users.columns))
    #expect(schema.relations == [relation(("orders", "id"), ("lines", "order_id")), relation(("users", "id"), ("orders", "user_id"))])
}

@Test func readsOnlyTheTablesAmongAndInsideTheGivenLayers() {
    let inFrame = SQLSchema(diagram, within: ["frame"])
    #expect(inFrame.tables.map(\.id) == ["orders", "lines"])
    #expect(inFrame.relations == [relation(("orders", "id"), ("lines", "order_id"))])
    #expect(SQLSchema(diagram, within: ["lines", "users"]).tables.map(\.id) == ["users", "lines"])
    #expect(SQLSchema(diagram, within: ["frame", "orders"]).tables.map(\.id) == ["orders", "lines"])
    #expect(SQLSchema(diagram, within: ["note"]).tables.isEmpty)
}

@Test func relationAttachedToTheWholeTableHasNoColumn() {
    var document = diagram
    document.nodes.append(connector("c6", .smart("users"), .fixed("lines", Point(x: 0, y: 0.5))))
    #expect(SQLSchema(document).relations.last == relation(("users", nil), ("lines", nil)))
}
