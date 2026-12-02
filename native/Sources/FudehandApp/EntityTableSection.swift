import FudehandCore
import SwiftUI

/// The content of the properties panel's Entity Table section: the table's look, and its field rows. The row chosen here is the
/// one chosen on the canvas; Insert Field Above, Insert Field Below, and Delete Field act on it.
struct EntityTableSection: View {
    @ObservedObject var store: FudehandStore
    let node: DesignNode
    let table: EntityTable

    private func update(_ action: String, _ key: String? = nil, _ change: @escaping (inout EntityTable) -> Void) {
        store.updateNode(node.id, action, coalescing: key) { if $0.table != nil { change(&$0.table!) } }
    }

    private var selected: String? { store.selectedField.flatMap { $0.table == node.id ? $0.field : nil } }

    var body: some View {
        Toggle(L("Collapsed"), isOn: Binding(get: { table.collapsed }, set: { v in update(v ? "Collapse Entity Table" : "Expand Entity Table") { $0.collapsed = v } }))
        Toggle(L("Show keys"), isOn: Binding(get: { table.showKeys }, set: { v in update("Change Entity Table Columns") { $0.showKeys = v } }))
        Toggle(L("Show types"), isOn: Binding(get: { table.showTypes }, set: { v in update("Change Entity Table Columns") { $0.showTypes = v } }))
        LabeledContent(L("Row height")) {
            FieldBox { NumberText(label: L("Row height"), value: table.rowHeight, minimum: EntityTable.rowHeights.lowerBound) { v in
                update("Change Row Height") { $0.rowHeight = min(v, EntityTable.rowHeights.upperBound) }
            } }
        }
        LabeledContent(L("Text")) { ColorField(label: L("Text color"), color: table.color) { c in update("Change Text Color", "table.color") { $0.color = c } } }
        fill(L("Title bar fill"), table.headerFill, EntityTable.defaultHeaderFill, "table.headerFill") { $0.headerFill = $1 }
        fill(L("Alternate row fill"), table.stripeFill, EntityTable.defaultStripeFill, "table.stripeFill") { $0.stripeFill = $1 }
        Divider()
        LabeledContent(L("Field count")) {
            FieldBox { NumberText(label: L("Field count"), value: Double(table.fields.count), minimum: 0) { v in
                update("Change Field Count") { $0.setFieldCount(Int(min(v, Double(EntityTable.maximumFields)).rounded())) }
            } }
        }
        ForEach(Array(table.fields.enumerated()), id: \.element.id) { row, field in
            HStack(spacing: 4) {
                Button { store.selectField(node.id, selected == field.id ? nil : field.id) } label: {
                    Text(verbatim: "\(row + 1)").font(.caption).monospacedDigit().frame(width: 22, height: 20)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(selected == field.id ? 0.35 : 0)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(L("Select field %@", field.name))
                .accessibilityAddTraits(selected == field.id ? .isSelected : [])
                Picker(L("Key|field"), selection: Binding(get: { field.key }, set: { v in update("Edit Field") { $0.setText(v.label, field.id, .key) } })) {
                    ForEach(FieldKey.allCases, id: \.self) { Text(verbatim: $0.label.isEmpty ? "–" : $0.label).tag($0) }
                }
                .labelsHidden().frame(width: 56)
                FieldBox { CommitText(label: L("Field name"), value: field.name) { v in update("Edit Field") { $0.setText(v, field.id, .name) } } }
                FieldBox { CommitText(label: L("Data type"), value: field.type) { v in update("Edit Field") { $0.setText(v, field.id, .type) } } }
            }
        }
        if let selected, let row = table.fields.firstIndex(where: { $0.id == selected }) {
            HStack {
                Button(L("Insert Above")) { store.insertField(in: node.id, at: row) }
                Button(L("Insert Below")) { store.insertField(in: node.id, at: row + 1) }
                Button(L("Delete Field")) { store.deleteField(selected, in: node.id) }
            }
            .controlSize(.small)
        }
    }

    @ViewBuilder private func fill(_ label: String, _ color: DesignColor?, _ initial: DesignColor, _ key: String,
                                   _ set: @escaping (inout EntityTable, DesignColor?) -> Void) -> some View {
        LabeledContent(label) {
            if let color {
                ColorField(label: label, color: color, removeLabel: L("Remove fill"), remove: { update("Remove Fill") { set(&$0, nil) } }) { c in
                    update("Change Fill", key) { set(&$0, c) }
                }
            } else {
                AddButton(label: L("Add Fill")) { update("Add Fill") { set(&$0, initial) } }
            }
        }
    }
}

/// The entity table presets, shown from the bottom toolbar.
struct EntityPresetList: View {
    let choose: (EntityPreset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(EntityPreset.allCases, id: \.self) { preset in
                Button { choose(preset) } label: {
                    Label(preset.title, systemImage: "tablecells").frame(maxWidth: .infinity, alignment: .leading).padding(6).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8).frame(width: 240)
    }
}
