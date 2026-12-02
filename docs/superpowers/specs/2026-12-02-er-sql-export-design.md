# Export SQL — design

Issue: #267. Depends on #266 (entity tables) and #264 (connectors).

## Intent

Turn a database design drawn as entity tables into runnable CREATE TABLE statements for MySQL, PostgreSQL, SQL Server, and Oracle.

## Goals

- File › Export SQL… opens a preview with a database picker; the SQL can be copied or saved as a file.
- Columns, primary keys, and foreign keys come from the entity tables, the PK and FK marks, and the ER relations.
- Nothing from the document is written into the SQL except quoted names and checked integers.
- Agent parity: one tool returns the same SQL.

## Non-goals

Running SQL, reading SQL back into a diagram, indexes, views, triggers, and other DDL.

## Approaches

1. **A pure generator in `FudehandCore` over its own small schema, filled from the document (chosen).** The rules are testable without the canvas and do not depend on how entity tables are stored.
2. Generating directly from layer nodes. Rejected: mixes document reading with SQL rules and ties every test to the layer model.
3. Generating in the Node tools. Rejected: the App would not share the code (ADR 0007).

## Design

- **Scope.** Entity tables among the selected layers or inside them. With none there, every entity table in the document. A selected frame therefore means its tables. A relation is used only when both of its tables are exported.
- **Types.** Matched against known types with at most two integer arguments and written from constants. An unknown type, or one over the database's precision or length limit, becomes the default text type (`TEXT`, `TEXT`, `NVARCHAR(MAX)`, `CLOB`). A primary key column that its type cannot index uses a bounded text type instead.
- **Names.** Reduced to one line, cut to the database's length limit, made unique, quoted, and escaped. Oracle cannot escape a double quote, so it becomes `_`.
- **Foreign keys.** The child is the end on an FK column. The other end must be the parent's whole primary key; relations to all columns of a composite key make one constraint. The FK column takes the referenced column's type. Constraints follow all tables as `ALTER TABLE`, so cycles work. What cannot be legal is left out with a warning shown in the preview and returned to the Agent.

## Left to the builder

Preview styling and the file name suggested when saving.
