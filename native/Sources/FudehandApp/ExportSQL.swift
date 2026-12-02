import AppKit
import FudehandCore
import SwiftUI
import UniformTypeIdentifiers

/// What Export SQL… previews: the entity tables as they were when it was chosen.
struct SQLExport: Identifiable {
    let id = UUID()
    let schema: SQLSchema
    /// The name suggested for the saved file, without an extension.
    let name: String
}

extension FudehandStore {
    /// The entity tables among and inside the layers `ids`. Without `ids`, those of the selection, or of the whole document when the
    /// selection has none.
    func sqlSchema(_ ids: Set<String>? = nil) -> SQLSchema {
        let schema = SQLSchema(editor.document, within: ids ?? selection)
        return ids == nil && schema.tables.isEmpty ? SQLSchema(editor.document) : schema
    }

    var canExportSQL: Bool {
        func hasTable(_ nodes: [DesignNode]) -> Bool { nodes.contains { $0.table != nil || hasTable($0.children) } }
        return hasTable(editor.document.nodes)
    }

    /// Export SQL…: opens the preview.
    func openSQLExport() {
        guard canExportSQL else { return }
        sqlExport = SQLExport(schema: sqlSchema(), name: title)
    }
}

extension SQLWarning {
    /// In the UI language.
    var message: String {
        switch self {
        case .emptyTable(let table): L("Entity table %@ has no fields and is left out", table)
        case .foreignKeyTarget(let table, let column):
            L("The foreign key on %1$@.%2$@ is left out: it must reference the whole primary key of one table", table, column)
        case .foreignKeyType(let table, let column):
            L("The foreign key on %1$@.%2$@ is left out: the field already references one of another type", table, column)
        case .ambiguousRelation(let from, let to):
            L("The relation between %1$@ and %2$@ is left out: attach it to a foreign key field", from, to)
        }
    }

    /// For Agents.
    var english: String {
        switch self {
        case .emptyTable(let table): "Entity table \(table) has no fields and is left out"
        case .foreignKeyTarget(let table, let column):
            "The foreign key on \(table).\(column) is left out: it must reference the whole primary key of one table"
        case .foreignKeyType(let table, let column):
            "The foreign key on \(table).\(column) is left out: the field already references one of another type"
        case .ambiguousRelation(let from, let to):
            "The relation between \(from) and \(to) is left out: attach it to a foreign key field"
        }
    }
}

/// The SQL preview: choose a database, then copy the SQL or save it as a file.
struct ExportSQLSheet: View {
    let export: SQLExport
    @State private var dialect = SQLDialect.mysql
    @State private var copied = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale // Re-render when the UI language changes.
        let result = DesignSQL.generate(export.schema, dialect: dialect)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Export SQL")).font(.title3.bold())
            Picker(L("Database"), selection: $dialect) {
                ForEach(SQLDialect.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: dialect) { copied = false }
            ScrollView([.horizontal, .vertical]) {
                Text(result.sql).font(.system(.body, design: .monospaced)).textSelection(.enabled).fixedSize()
                    .padding(10).frame(minWidth: 580, minHeight: 300, alignment: .topLeading)
            }
            .frame(height: 320)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)) }
            .accessibilityElement(children: .contain).accessibilityLabel(L("SQL preview"))
            if !result.warnings.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warning in
                            Label(warning.message, systemImage: "exclamationmark.triangle").font(.callout)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 80).fixedSize(horizontal: false, vertical: true)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(L("Close"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(copied ? L("Copied") : L("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.sql, forType: .string)
                    copied = true
                }
                .disabled(result.sql.isEmpty)
                Button(L("Save…")) { save(result.sql) }.keyboardShortcut(.defaultAction).disabled(result.sql.isEmpty)
            }
        }
        .padding(20).frame(width: 640)
    }

    private func save(_ sql: String) {
        let panel = NSSavePanel()
        if let type = UTType(filenameExtension: "sql") { panel.allowedContentTypes = [type] }
        panel.nameFieldStringValue = "\(export.name).sql"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(sql.utf8).write(to: url, options: .atomic)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
