import AppKit
import FudehandCore
import SwiftUI

/// The inspector on the right: the "Design" tab edits the selected layers' look and layout, the "Prototype" tab their
/// interaction, states, scrolling, and animation, and the "Chat" tab is the Agent chat panel.
struct InspectorPanel: View {
    @ObservedObject var store: FudehandStore
    @ObservedObject var selection: LayerSelection
    @ObservedObject var displayed: DisplayedDocument

    init(store: FudehandStore) {
        self.store = store
        selection = store.layerSelection
        displayed = store.displayed
    }

    var body: some View {
        VStack(spacing: 0) {
            InspectorTabs(selection: $store.inspectorTab)
            Divider()
            switch store.inspectorTab {
            case .design, .prototype: DesignInspector(store: store, displayed: displayed, selection: selection, page: store.inspectorTab)
            case .chat:
                let selected = selection.ids.compactMap { displayed.index.node($0) }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
                ChatPanel(chat: store.chat, root: store.toolsRoot, runtime: store.runtime,
                          selection: selected.map { ChatContext(id: $0.id, name: $0.name, type: $0.type.rawValue) },
                          layerName: { displayed.index.node($0)?.name })
            }
        }
    }
}

/// The tab row at the top of the inspector: text tabs, the selected one emphasized.
private struct InspectorTabs: View {
    @Binding var selection: InspectorTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(InspectorTab.allCases, id: \.self) { tab in
                let selected = tab == selection
                Button { selection = tab } label: {
                    Text(Self.title(tab))
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .padding(.horizontal, 8).frame(height: InspectorMetrics.fieldHeight)
                        .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.primary.opacity(0.08) : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8).frame(height: 44)
        .accessibilityElement(children: .contain).accessibilityLabel(L("Inspector"))
    }

    static func title(_ tab: InspectorTab) -> String {
        switch tab {
        case .design: return L("Design")
        case .prototype: return L("Prototype")
        case .chat: return L("Chat")
        }
    }
}

/// One pop-up per variant property for instance roots of variants of one component set, showing *Mixed* where their values
/// differ; choosing a value switches every one of them.
private struct VariantPickers: View {
    let store: FudehandStore
    let ids: Set<String>
    let choices: [(property: String, values: [String], current: String?)]

    var body: some View {
        ForEach(choices, id: \.property) { choice in
            Picker(choice.property, selection: Binding(get: { choice.current ?? "" }, set: { value in
                guard value != choice.current, choice.values.contains(value) else { return }
                store.switchVariant(of: ids, property: choice.property, value: value)
            })) {
                if choice.current == nil { Text(L("Mixed")).tag("") }
                ForEach(choice.values, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}

private struct DesignInspector: View {
    @ObservedObject var store: FudehandStore
    @ObservedObject var displayed: DisplayedDocument
    @ObservedObject var selection: LayerSelection
    let page: InspectorTab

    var body: some View {
        let selected = selection.ids.compactMap { displayed.index.node($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if selected.count == 1, let node = selected.first {
                    // Kept when the selection moves to another layer, instead of rebuilt: rebuilding every control took most of the
                    // time of a selection change (#142). Fields reset their drafts on `inspectedLayer` instead.
                    NodeInspector(store: store, displayed: displayed, node: node, parentLayout: parentLayout(of: node.id), page: page).environment(\.inspectedLayer, node.id)
                } else if selected.count > 1 && page == .design {
                    InspectorSection(L("%d layers selected", selected.count)) {
                        HStack(spacing: InspectorMetrics.gap) {
                            NumberField(label: L("Opacity"), symbol: "circle.lefthalf.filled", value: selected.map(\.opacity).reduce(0, +) / Double(selected.count),
                                        percent: true, scrub: 0.01) { value in
                                store.edit("Change Opacity", coalescing: "\(selected.map(\.id).sorted().joined(separator: ",")).opacity") { document in
                                    for node in selected { try document.update(node.id) { $0.opacity = value } }
                                }
                            }
                            Spacer().frame(maxWidth: .infinity)
                        }
                    }
                    // A typed draft belongs to this set of layers and is dropped when the selection changes.
                    .environment(\.inspectedLayer, selected.map(\.id).sorted().joined(separator: ","))
                    SelectionColorsSection(store: store, displayed: displayed, ids: selection.ids)
                    let choices = store.variantChoices(of: selection.ids)
                    if !choices.isEmpty {
                        InspectorSection(L("Instance")) { VariantPickers(store: store, ids: selection.ids, choices: choices) }
                    }
                } else if selected.count > 1 {
                    InspectorSection(L("%d layers selected", selected.count)) {
                        Text(L("Select one layer to edit its prototype settings."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    InspectorSection(L("Document")) {
                        LabeledContent(L("Name"), value: store.title)
                        LabeledContent(L("Layers"), value: "\(displayed.document.nodeCount)")
                        Text(page == .design ? L("Select a layer to edit its position, size, fill, stroke, text, and auto layout here.")
                                             : L("Select a layer to edit its interaction, states, scrolling, and animation here."))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if page == .design { ConnectorDefaultsSection(store: store, document: displayed.document) }
                }
            }
        }
    }

    private func parentLayout(of id: String) -> AutoLayout? {
        guard let parent = displayed.index.parentID(of: id) ?? nil else { return nil }
        return displayed.index.node(parent)?.layout
    }
}

private struct SliderRow: View {
    let label: String
    let value: Double
    let commit: (Double) -> Void

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Slider(value: Binding(get: { value }, set: commit), in: 0...1)
            Text("\(Int((value * 100).rounded()))%").monospacedDigit().frame(width: 38, alignment: .trailing)
        }
    }
}

/// Selection colors: every color the selected layers and their child layers use, most used first, as swatches; past the
/// first row a "+N" tile shows the rest. Clicking a swatch opens one editor below them, so only one color well exists
/// (a color well per swatch made selecting a frame several times slower in large documents).
private struct SelectionColorsSection: View {
    @ObservedObject var store: FudehandStore
    @ObservedObject var displayed: DisplayedDocument
    let ids: Set<String>
    @State private var expanded = false
    /// The swatch being edited: the uses that held its color when it was opened. Only they are written, so dragging the
    /// color through another selection color's value does not pick up that color's layers.
    @State private var editing: (hex: String, uses: [ColorUse])?
    private static let collapsedLimit = 7

    var body: some View {
        let colors = SelectionColors.collect(ids, in: displayed.index)
        let editedColor = editing.flatMap { edit in edit.uses.lazy.compactMap { SelectionColors.color(of: $0, in: displayed.index) }.first }
        Group {
            if !colors.isEmpty {
                let overflow = !expanded && colors.count > Self.collapsedLimit
                let shown = overflow ? Array(colors.prefix(Self.collapsedLimit - 1)) : colors
                InspectorSection(L("Selection Colors")) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 24, maximum: 24), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(shown, id: \.color.hex) { usage in swatch(usage, selected: usage.color.hex == editedColor?.hex) }
                        if overflow {
                            Button { expanded = true } label: {
                                Text(verbatim: "+\(colors.count - shown.count)").monospacedDigit().frame(width: 24, height: 24).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .help(L("Show all %d colors", colors.count)).accessibilityLabel(L("Show all %d colors", colors.count))
                        }
                    }
                    if expanded && colors.count > Self.collapsedLimit {
                        Button(L("Show Fewer Colors")) { expanded = false }.buttonStyle(.link)
                    }
                    if let editing, let editedColor {
                        ColorField(label: L("Selection color %@", editedColor.hex), color: editedColor) { color in
                            try? store.setColor(color, at: editing.uses, coalescing: "\(ids.sorted().joined(separator: ",")).selectionColor.\(editing.hex)")
                        }
                    }
                }
            }
        }
        .onChange(of: ids) { expanded = false; editing = nil }
    }

    private func swatch(_ usage: SelectionColor, selected: Bool) -> some View {
        Button {
            let hex = usage.color.hex
            editing = editing?.hex == hex ? nil : (hex, SelectionColors.uses(of: usage.color, under: ids, in: store.editor.document))
        } label: {
            RoundedRectangle(cornerRadius: 4).fill(usage.color.swiftUI).frame(width: 24, height: 24)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.2)))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 2).padding(-3).opacity(selected ? 1 : 0))
        }
        .buttonStyle(.plain)
        .help(usage.color.hex)
        .accessibilityLabel(L("Selection color %@", usage.color.hex))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct NodeInspector: View {
    @ObservedObject var store: FudehandStore
    @ObservedObject var displayed: DisplayedDocument
    let node: DesignNode
    let parentLayout: AutoLayout?
    let page: InspectorTab
    @State private var name = ""
    @State private var content = ""
    /// The text sequence's items, one per line.
    @State private var sequenceItems = ""
    @State private var previewing = false
    @State private var replacingIcon = false
    /// The draft of a version snapshot's note.
    @State private var note = ""

    private func update(_ action: String, _ key: String? = nil, _ change: @escaping (inout DesignNode) -> Void) {
        store.updateNode(node.id, action, coalescing: key) { change(&$0) }
    }

    var body: some View {
        header
        if page == .prototype {
            interactionSection(node.interactions)
            animationSection(node.animation)
            timerRotationSection(node.timerRotation)
        } else {
            designPage
        }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(spacing: InspectorMetrics.gap) {
                Image(systemName: node.kindSymbol)
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(width: 28, height: 28).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    TextField(L("Name"), text: $name).textFieldStyle(.plain).font(.system(size: 13, weight: .semibold))
                        .onSubmit { let trimmed = name.trimmingCharacters(in: .whitespaces); if !trimmed.isEmpty { update("Rename Layer") { $0.name = trimmed } } }
                        .onAppear { name = node.name }
                        .onChange(of: node.name) { _, next in name = next }
                        .onChange(of: node.id) { name = node.name; content = node.text?.content ?? ""; note = node.versionSnapshot?.note ?? ""; previewing = false }
                        .accessibilityLabel(L("Layer name"))
                    Text(node.kindTitle).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { update(node.visible ? "Hide Layer" : "Show Layer") { $0.visible.toggle() } } label: {
                    Image(systemName: node.visible ? "eye" : "eye.slash").font(.system(size: 12)).iconHitTarget()
                }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
                .help(node.visible ? L("Hide") : L("Show")).accessibilityLabel(node.visible ? L("Hide %@", node.name) : L("Show %@", node.name))
                overrideReset(["visible"])
            }
            .padding(.horizontal, InspectorMetrics.margin).padding(.vertical, 12)
            Divider()
        }
    }

    @ViewBuilder private var designPage: some View {
        componentSection
        InspectorSection(L("Position and Size")) {
            let inLayout = parentLayout != nil && node.type != .connector
            // A connector attached at both ends is where its ends are.
            let attached = node.connector.map { $0.start.attachment != nil && $0.end.attachment != nil } ?? false
            // A group's size always equals the union of its child layers, so sizing modes have no effect on it (#60).
            let sizing = node.type != .group && node.type != .connector && (inLayout || node.layout != nil || node.type == .text)
            HStack(spacing: InspectorMetrics.gap) {
                NumberField(label: "X", value: node.x, disabled: inLayout || attached) { v in update("Change Position") { $0.x = v } }
                NumberField(label: "Y", value: node.y, disabled: inLayout || attached) { v in update("Change Position") { $0.y = v } }
                overrideReset(["x", "y"])
            }
            HStack(spacing: InspectorMetrics.gap) {
                NumberField(label: "W", value: node.width, minimum: 0, disabled: node.type == .group || node.type == .connector,
                            accessory: sizing ? AnyView(SizingChip(label: L("Width"), mode: node.sizing.horizontal) { mode in update("Change Sizing") { $0.sizing.horizontal = mode } }) : nil) { v in
                    update("Change Size") { $0.width = v; $0.sizing.horizontal = .fixed; if $0.text?.autoResize == .widthAndHeight { $0.text?.autoResize = .height } }
                }
                NumberField(label: "H", value: node.height, minimum: 0, disabled: node.type == .group || node.type == .connector,
                            accessory: sizing ? AnyView(SizingChip(label: L("Height"), mode: node.sizing.vertical) { mode in update("Change Sizing") { $0.sizing.vertical = mode } }) : nil) { v in
                    update("Change Size") { $0.setHeight(v); $0.sizing.vertical = .fixed; if $0.text != nil { $0.text?.autoResize = .none } }
                }
                overrideReset(["width", "height", "sizing", "sizing.horizontal", "sizing.vertical", "table.rowHeight"])
            }
        }
        if node.type == .frame {
            layoutSection(node.layout)
            layoutGuidesSection(node.layoutGuides)
        }
        InspectorSection(L("Appearance")) {
            HStack(spacing: InspectorMetrics.gap) {
                NumberField(label: L("Opacity"), symbol: "circle.lefthalf.filled", value: node.opacity, percent: true, scrub: 0.01) { v in
                    update("Change Opacity", "opacity") { $0.opacity = v }
                }
                if node.type.hasCornerRadius {
                    NumberField(label: L("Corner radius"), symbol: "square.dashed", value: node.cornerRadius, minimum: 0) { v in
                        update("Change Corner Radius") { $0.cornerRadius = v }
                    }
                } else {
                    Spacer().frame(maxWidth: .infinity)
                }
                overrideReset(["opacity", "cornerRadius"])
            }
        }
        if let shape = node.shape {
            InspectorSection(L("Shape")) {
                HStack(spacing: InspectorMetrics.gap) {
                    Picker(L("Shape"), selection: Binding(get: { shape.kind }, set: { v in update("Change Shape") { $0.shape?.kind = v } })) {
                        ForEach(ShapeCategory.allCases, id: \.self) { category in
                            SwiftUI.Section(category.title) { ForEach(category.kinds, id: \.self) { Text($0.title).tag($0) } }
                        }
                    }
                    .labelsHidden()
                    overrideReset(["shape.kind"])
                }
                HStack(spacing: InspectorMetrics.gap) {
                    NumberField(label: L("Rotation"), symbol: "angle", value: shape.rotation) { v in
                        update("Change Rotation") { $0.shape?.rotation = v.truncatingRemainder(dividingBy: 360) }
                    }
                    Spacer().frame(maxWidth: .infinity)
                    overrideReset(["shape.rotation"])
                }
            }
        }
        let fillTitle = node.type == .text ? L("Background") : L("Fill")
        if node.type == .connector {
            EmptyView()
        } else if let fill = node.fill {
            InspectorSection(fillTitle, accessory: { overrideReset(["fill"]) }) {
                ColorField(label: fillTitle, color: fill, removeLabel: L("Remove fill"), remove: { update("Remove Fill") { $0.fill = nil } }) { c in
                    update("Change Fill", "fill") { $0.fill = c }
                }
            }
        } else {
            InspectorSection(fillTitle, accessory: {
                overrideReset(["fill"])
                AddButton(label: L("Add Fill")) { update("Add Fill") { $0.fill = .white } }
            }) { EmptyView() }
        }
        if let stroke = node.stroke {
            InspectorSection(L("Stroke"), accessory: { overrideReset(node.overrides.filter { $0 == "stroke" || $0.hasPrefix("stroke.") }) }) {
                ColorField(label: L("Stroke"), color: stroke.color, removeLabel: L("Remove stroke"), remove: { update("Remove Stroke") { $0.stroke = nil } }) { c in
                    update("Change Stroke", "stroke") { $0.stroke?.color = c }
                }
                HStack(spacing: InspectorMetrics.gap) {
                    NumberField(label: L("Weight|stroke"), value: stroke.width, minimum: 0) { v in update("Change Stroke") { $0.stroke?.width = v } }
                    if node.type == .shape {
                        Picker(L("Stroke style"), selection: Binding(get: { stroke.dash }, set: { v in update("Change Stroke") { $0.stroke?.dash = v } })) {
                            Text(L("Solid|stroke")).tag([Double]())
                            Text(L("Dashed|stroke")).tag([6.0, 4.0])
                            Text(L("Dotted|stroke")).tag([2.0, 2.0])
                            // A pattern an Agent set stays selectable, so the layer's setting is shown as it is.
                            if ![[], [6, 4], [2, 2]].contains(stroke.dash) { Text(L("Custom|stroke")).tag(stroke.dash) }
                        }
                        .labelsHidden()
                    }
                    // Lines the box up with the color box above, which leaves room for the remove button.
                    Color.clear.frame(width: 20, height: 1)
                }
            }
        } else {
            InspectorSection(L("Stroke"), accessory: {
                overrideReset(node.overrides.filter { $0 == "stroke" || $0.hasPrefix("stroke.") })
                AddButton(label: L("Add Stroke")) { update("Add Stroke") { $0.stroke = DesignStroke(color: .black, width: 1) } }
            }) { EmptyView() }
        }
        if let connector = node.connector { ConnectorSection(store: store, id: node.id, connector: connector) { overrideReset(["connector"]) } }
        if node.type.hasEffects { EffectsSection(node: node, update: update) }
        SelectionColorsSection(store: store, displayed: displayed, ids: [node.id])
        if let text = node.text {
            textSection(text)
        } else if node.type == .shape {
            InspectorSection(L("Text"), accessory: {
                overrideReset(["text"])
                AddButton(label: L("Add Text")) { update("Add Text") { $0.text = DesignText(content: "", fontSize: 14, align: .center, autoResize: .none) } }
            }) { EmptyView() }
        }
        if let image = node.image {
            InspectorSection(L("Image")) {
                Picker(L("Scaling"), selection: Binding(get: { image.fit }, set: { v in update("Change Image Scaling") { $0.image?.fit = v } })) {
                    Text(L("Fill|image scaling")).tag(ImageFit.fill)
                    Text(L("Fit|image scaling")).tag(ImageFit.fit)
                    Text(L("Stretch")).tag(ImageFit.stretch)
                }
                // A version snapshot's picture is what the frame looked like; replacing it would contradict its record.
                if node.versionSnapshot == nil {
                    Button(L("Replace Image…")) { replaceImage() }
                    ImageSequenceEditor(store: store, node: node, image: image)
                }
            }
        }
        if let icon = node.icon {
            InspectorSection(L("Icon")) {
                HStack(spacing: InspectorMetrics.gap) {
                    LabeledContent(L("Icon name")) { Text(icon.name).textSelection(.enabled).monospaced() }
                    overrideReset(["icon.name"])
                }
                HStack(spacing: InspectorMetrics.gap) {
                    ColorField(label: L("Icon color"), color: icon.color) { c in update("Change Icon Color", "icon.color") { $0.icon?.color = c } }
                    overrideReset(["icon.color"])
                }
                Button(L("Replace Icon…")) { replacingIcon = true }
                    .popover(isPresented: $replacingIcon, arrowEdge: .leading) {
                        IconPicker(current: icon.name) { store.replaceIcon(node.id, with: $0) }
                    }
            }
        }
        if let table = node.table {
            InspectorSection(L("Entity Table"), accessory: { overrideReset(node.overrides.filter { $0 == "table" || $0.hasPrefix("table.") }) }) {
                EntityTableSection(store: store, node: node, table: table)
            }
        }
        if let snapshot = node.versionSnapshot { versionSnapshotSection(snapshot) }
        if node.type == .frame { frameSnapshotsSection }
    }

    /// For a component set, its variant properties; for a main component, its instances (and for a variant, its values); for an
    /// instance, its main component, its variant values, and the commands that act on the whole instance.
    @ViewBuilder private var componentSection: some View {
        if let properties = node.componentSet {
            InspectorSection(L("Variant Properties"), accessory: { AddButton(label: L("Add Property")) { store.addVariantProperty(to: node.id) } }) {
                ForEach(properties, id: \.self) { property in
                    HStack(spacing: InspectorMetrics.gap) {
                        FieldBox { CommitText(label: L("Property Name"), value: property) { store.renameVariantProperty(property, to: $0, in: node.id) } }
                        RemoveButton(label: L("Remove Property")) { store.removeVariantProperty(property, from: node.id) }
                    }
                }
                Button(L("Add Variant")) { store.addVariant(from: node.id) }
            }
        } else if node.component {
            let count = Self.instanceCount(of: node.id, in: displayed.document)
            InspectorSection(L("Main Component")) {
                Text(L("%d Instances", count)).foregroundStyle(.secondary)
                Button(L("Select Instances")) { store.selectInstances(of: node.id) }.disabled(count == 0)
            }
            if let properties = store.variantProperties(of: node.id) {
                InspectorSection(L("Variant")) {
                    ForEach(properties, id: \.self) { property in
                        LabeledContent(property) {
                            FieldBox {
                                CommitText(label: property, value: node.variant?[property] ?? "") { store.setVariantValue(node.id, property: property, value: $0) }
                            }
                        }
                    }
                    Button(L("Add Variant")) { store.addVariant(from: node.id) }
                }
            }
        } else if let component = node.instance, node.source == component {
            let main = displayed.index.node(component).flatMap { $0.component ? $0 : nil }
            let resettable = store.canResetOverrides(node.id)
            InspectorSection(L("Instance")) {
                LabeledContent(L("Main Component")) { Text(main?.name ?? L("Deleted")).lineLimit(1) }
                VariantPickers(store: store, ids: [node.id], choices: store.variantChoices(of: [node.id]))
                Button(L("Go to Main Component")) { store.goToMainComponent(of: node.id) }.disabled(main == nil)
                Button(L("Reset All Overrides")) { store.resetOverrides(of: node.id, nil) }.disabled(!resettable || !FudehandStore.hasOverrides(node))
                Button(L("Detach Instance")) { store.detachInstances(from: [node.id]) }
            }
        } else if store.showsResetOverrides(node.id) {
            // A layer below an instance's root that overrides properties, or a nested instance's root with overrides below it.
            InspectorSection(L("Instance")) {
                Button(L("Reset Overrides")) { store.resetOverrides(of: node.id, nil) }.disabled(!store.canResetOverrides(node.id))
            }
        }
    }

    /// Counts layers only, without collecting ids or the other main components' instances.
    private nonisolated static func instanceCount(of id: String, in document: DesignDocument) -> Int {
        var count = 0
        document.forEach { if $0.instance == id { count += 1 } }
        return count
    }

    /// A reset control for the properties among `paths` that the selected layer overrides; nothing when it overrides none.
    @ViewBuilder private func overrideReset<Paths: Sequence<String>>(_ paths: Paths) -> some View {
        let overridden = Set(paths).intersection(node.overrides)
        if !overridden.isEmpty {
            Button { store.resetOverrides(of: node.id, overridden) } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 11)).iconHitTarget()
            }
            .buttonStyle(.borderless).foregroundStyle(.secondary)
            .disabled(!store.canResetOverrides(node.id))
            .help(L("Reset Override")).accessibilityLabel(L("Reset Override"))
        }
    }

    private static let snapshotTime = Date.FormatStyle.dateTime.year().month().day().hour().minute()

    /// A frame's version snapshots, oldest first: choosing one selects it and brings it into view.
    private var frameSnapshotsSection: some View {
        InspectorSection(L("Version Snapshots")) {
            ForEach(displayed.document.versionSnapshots(of: node.id)) { layer in
                if let snapshot = layer.versionSnapshot {
                    Button { store.setSelection([layer.id]); store.focus(layer.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.createdAt, format: Self.snapshotTime)
                            if !snapshot.note.isEmpty { Text(snapshot.note).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Button(L("Save Version Snapshot")) { store.saveVersionSnapshotOfSelection() }
        }
    }

    /// A version snapshot's frame, time, and note, and the switch between laying it over its frame and placing it beside.
    private func versionSnapshotSection(_ snapshot: VersionSnapshot) -> some View {
        let frame = displayed.index.worldRect(snapshot.frame)
        let here = displayed.index.worldRect(node.id)
        let overlaid = frame.map { frame in here.map { abs($0.x - frame.x) < 0.5 && abs($0.y - frame.y) < 0.5 } ?? false } ?? false
        return InspectorSection(L("Version Snapshot")) {
            LabeledContent(L("Frame")) { Text(displayed.index.node(snapshot.frame)?.name ?? L("Deleted")) }
            LabeledContent(L("Saved|version snapshot time")) { Text(snapshot.createdAt, format: Self.snapshotTime) }
            TextField(L("Note"), text: $note).textFieldStyle(.roundedBorder)
                .onSubmit { update("Edit Snapshot Note") { $0.versionSnapshot?.note = note.trimmingCharacters(in: .whitespacesAndNewlines) } }
                .onAppear { note = snapshot.note }
                .onChange(of: snapshot.note) { _, next in note = next }
                .accessibilityLabel(L("Snapshot note"))
            if frame != nil {
                Button(overlaid ? L("Place Beside Frame") : L("Overlay on Frame")) { store.compareVersionSnapshot(node.id, overlay: !overlaid) }
            }
        }
    }

    private func textSection(_ text: DesignText) -> some View {
        InspectorSection(L("Text"), accessory: { overrideReset(["text.content"]) }) {
            TextEditor(text: $content)
                .font(.system(size: 12)).frame(minHeight: 54, maxHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                .onAppear { content = text.content }
                .onChange(of: text.content) { _, next in if next != content { content = next } }
                .onChange(of: content) { _, next in
                    if next != node.text?.content { update("Change Text", "text.content") { $0.text?.content = next } }
                }
                .accessibilityLabel(L("Text content"))
            HStack(spacing: InspectorMetrics.gap) {
                Picker(L("Font"), selection: Binding(get: { text.fontFamily ?? "" }, set: { v in update("Change Font") { $0.text?.fontFamily = v.isEmpty ? nil : v } })) {
                    Text(L("System Default")).tag("")
                    // A family this Mac does not have stays selectable, so the layer's setting is shown as it is.
                    if let family = text.fontFamily, !store.fontFamilies.contains(where: { $0.name == family }) {
                        Text(L("%@ (missing)", family)).tag(family)
                    }
                    Divider()
                    ForEach(store.fontFamilies, id: \.name) { Text($0.name).tag($0.name) }
                }
                overrideReset(["text.fontFamily"])
            }
            HStack(spacing: InspectorMetrics.gap) {
                NumberField(label: L("Font size"), symbol: "textformat.size", value: text.fontSize, minimum: 1) { v in update("Change Font Size") { $0.text?.fontSize = v } }
                Picker(L("Weight|font"), selection: Binding(get: { text.fontWeight }, set: { v in update("Change Font Weight") { $0.text?.fontWeight = v } })) {
                    ForEach([100, 200, 300, 400, 500, 600, 700, 800, 900], id: \.self) { Text(Self.weightName($0)).tag($0) }
                }.labelsHidden()
                // Line height has no field of its own; it is reset with the other type metrics.
                overrideReset(["text.fontSize", "text.fontWeight", "text.lineHeight"])
            }
            HStack(spacing: InspectorMetrics.gap) {
                Toggle(L("Italic"), isOn: Binding(get: { text.italic }, set: { v in update("Change Italic") { $0.text?.italic = v } }))
                Toggle(L("Underline"), isOn: Binding(get: { text.underline }, set: { v in update("Change Underline") { $0.text?.underline = v } }))
                Spacer(minLength: 0)
                overrideReset(["text.italic", "text.underline"])
            }
            .toggleStyle(.checkbox)
            HStack(spacing: InspectorMetrics.gap) {
                ColorField(label: L("Text color"), color: text.color) { c in update("Change Text Color", "text.color") { $0.text?.color = c } }
                overrideReset(["text.color"])
            }
            HStack(spacing: InspectorMetrics.gap) {
                Picker(L("Alignment"), selection: Binding(get: { text.align }, set: { v in update("Change Alignment") { $0.text?.align = v } })) {
                    Image(systemName: "text.alignleft").accessibilityLabel(L("Left")).tag(TextAlign.left)
                    Image(systemName: "text.aligncenter").accessibilityLabel(L("Center")).tag(TextAlign.center)
                    Image(systemName: "text.alignright").accessibilityLabel(L("Right")).tag(TextAlign.right)
                }.pickerStyle(.segmented)
                overrideReset(["text.align"])
            }
            // A shape's text is laid out in the shape and has no size, sequence, or timer of its own.
            if node.type != .shape { HStack(spacing: InspectorMetrics.gap) {
                Picker(L("Sizing"), selection: Binding(get: { text.autoResize }, set: { v in update("Change Text Sizing") { $0.text?.autoResize = v } })) {
                    Text(L("Auto width and height")).tag(TextAutoResize.widthAndHeight)
                    Text(L("Auto height")).tag(TextAutoResize.height)
                    Text(L("Fixed")).tag(TextAutoResize.none)
                }
                overrideReset(["text.autoResize"])
            } }
            Button(L("Import Font…")) { store.importFontFiles() }
            if node.type != .shape { sequenceEditor(text) }
        }
    }

    @ViewBuilder private func sequenceEditor(_ text: DesignText) -> some View {
        Divider()
        if let sequence = text.sequence {
            Text(L("Text Sequence")).foregroundStyle(.secondary)
            TextEditor(text: $sequenceItems)
                .font(.system(size: 12)).monospacedDigit().frame(minHeight: 54, maxHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
                .onAppear { sequenceItems = sequence.items.joined(separator: "\n") }
                .onChange(of: node.id) { sequenceItems = node.text?.sequence?.items.joined(separator: "\n") ?? "" }
                .onChange(of: sequence.items) { _, next in if next != Self.items(sequenceItems) { sequenceItems = next.joined(separator: "\n") } }
                .onChange(of: sequenceItems) { _, next in
                    let items = Self.items(next)
                    if !items.isEmpty, items != node.text?.sequence?.items {
                        update("Change Text Sequence", "text.sequence.items") { $0.text?.sequence?.items = items }
                    }
                }
                .accessibilityLabel(L("Text sequence items"))
            Text(L("One item per line, shown in turn during playback.")).font(.caption).foregroundStyle(.secondary)
            NumberField(label: L("Interval (s)"), value: sequence.interval, minimum: TextSequence.minimumInterval) { seconds in
                update("Change Text Sequence") { $0.text?.sequence?.interval = min(seconds, TextSequence.maximumInterval) }
            }
            Toggle(L("Loop"), isOn: Binding(get: { sequence.loop }, set: { loop in update("Change Text Sequence") { $0.text?.sequence?.loop = loop } }))
            Button(L("Remove Text Sequence")) { update("Remove Text Sequence") { $0.text?.sequence = nil } }
        } else if let timer = text.timer {
            timerControls(timer)
        } else {
            Button(L("Add Text Sequence")) { update("Add Text Sequence") { $0.text?.sequence = Self.defaultSequence(text.content) } }
            Text(L("During playback, shows a list of texts in turn, such as a countdown."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(L("Add Timer")) { update("Add Timer") { $0.text?.timer = TextTimer(direction: .up) } }
            Text(L("During playback, shows a time that counts up or down."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func timerControls(_ timer: TextTimer) -> some View {
        let change = { (edit: @escaping (inout TextTimer) -> Void) in
            update("Change Timer") { node in
                guard var next = node.text?.timer else { return }
                edit(&next)
                node.text?.timer = next
            }
        }
        Text(L("Timer")).foregroundStyle(.secondary)
        Picker(L("Direction|timer"), selection: Binding(get: { timer.direction }, set: { direction in
            // A countdown needs a time to count down from.
            change { $0.direction = direction; if direction == .down, $0.from == 0 { $0.from = 60 } }
        })) {
            Text(L("Count up")).tag(TimerDirection.up)
            Text(L("Count down")).tag(TimerDirection.down)
        }
        NumberField(label: L("Starts at (s)"), value: timer.from, minimum: timer.direction == .down ? 0.01 : 0) { seconds in
            change { $0.from = min(seconds, TextTimer.maximumSeconds) }
        }
        Picker(L("Format|timer"), selection: Binding(get: { timer.format }, set: { format in change { $0.format = format } })) {
            ForEach(TimerFormat.allCases, id: \.self) { Text(verbatim: $0.rawValue).tag($0) }
        }
        Picker(L("Starts|animation"), selection: Binding(get: { timer.start }, set: { start in change { $0.start = start } })) {
            Text(L("When it appears")).tag(AnimationStart.appear)
            Text(L("By an interaction")).tag(AnimationStart.interaction)
        }
        Button(L("Remove Timer")) { update("Remove Timer") { $0.text?.timer = nil } }
    }

    private func timerRotationSection(_ rotation: TimerRotation?) -> some View {
        InspectorSection(L("Timer Rotation")) {
            if let rotation {
                Picker(L("Timer"), selection: Binding(get: { rotation.timer }, set: { id in update("Change Timer Rotation") { $0.timerRotation?.timer = id } })) {
                    ForEach(timerLayers) { Text($0.name).tag($0.id) }
                    if !timerLayers.contains(where: { $0.id == rotation.timer }) {
                        Text(displayed.index.node(rotation.timer)?.name ?? L("Missing layer")).tag(rotation.timer)
                    }
                }
                NumberField(label: L("Seconds per turn"), value: rotation.secondsPerTurn, minimum: TimerRotation.minimumSecondsPerTurn) { seconds in
                    update("Change Timer Rotation") { $0.timerRotation?.secondsPerTurn = min(seconds, TextTimer.maximumSeconds) }
                }
                Button(L("Remove Timer Rotation")) { update("Remove Timer Rotation") { $0.timerRotation = nil } }
            } else {
                Button(L("Follow Timer")) {
                    if let timer = timerLayers.first { update("Add Timer Rotation") { $0.timerRotation = TimerRotation(timer: timer.id) } }
                }
                .disabled(timerLayers.isEmpty)
                Text(L("During playback, turns about the layer's center with a timer in the same frame, like a clock hand."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The items typed one per line; blank lines at the end are dropped.
    static func items(_ text: String) -> [String] {
        var lines = text.components(separatedBy: "\n")
        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
        return Array(lines.prefix(TextSequence.maximumItems))
    }

    /// A countdown to 0 when the text is a whole number up to 999, otherwise the text itself.
    static func defaultSequence(_ content: String) -> TextSequence {
        guard let start = Int(content.trimmingCharacters(in: .whitespaces)), (1..<TextSequence.maximumItems).contains(start) else {
            return TextSequence(items: [content])
        }
        return TextSequence(items: (0...start).reversed().map(String.init))
    }

    private func animationSection(_ animation: LayerAnimation?) -> some View {
        InspectorSection(L("Animation")) {
            if let animation {
                let change = { (edit: @escaping (inout LayerAnimation) -> Void) in
                    update("Change Animation") { node in
                        guard var next = node.animation else { return }
                        edit(&next)
                        node.animation = next
                    }
                }
                Picker(L("Type|animation"), selection: Binding(get: { animation.type }, set: { type in
                    change { var next = LayerAnimation(type: type); next.delay = $0.delay; next.start = $0.start; $0 = next }
                })) {
                    SwiftUI.Section(L("Entrance")) { ForEach(AnimationType.allCases.filter(\.isEntrance), id: \.self) { Text(Self.animationName($0)).tag($0) } }
                    SwiftUI.Section(L("Loop|animation")) { ForEach(AnimationType.allCases.filter { !$0.isEntrance && $0 != .progress }, id: \.self) { Text(Self.animationName($0)).tag($0) } }
                    if AnimationType.progress.supports(node.type) { Divider(); Text(Self.animationName(.progress)).tag(AnimationType.progress) }
                }
                Picker(L("Starts|animation"), selection: Binding(get: { animation.start }, set: { start in change { $0.start = start } })) {
                    Text(L("When it appears")).tag(AnimationStart.appear)
                    Text(L("By an interaction")).tag(AnimationStart.interaction)
                }
                if animation.type == .slideIn || animation.type == .progress {
                    Picker(L("From|slide in"), selection: Binding(get: { animation.from }, set: { edge in change { $0.from = edge } })) {
                        Text(L("Left|edge")).tag(AnimationEdge.left)
                        Text(L("Right|edge")).tag(AnimationEdge.right)
                        Text(L("Top|edge")).tag(AnimationEdge.top)
                        Text(L("Bottom|edge")).tag(AnimationEdge.bottom)
                    }
                }
                if animation.type == .slideIn {
                    NumberField(label: L("Distance"), value: animation.distance, minimum: 0) { v in change { $0.distance = min(v, LayerAnimation.maximumDistance) } }
                }
                if animation.type == .move {
                    Picker(L("Direction"), selection: Binding(get: { animation.direction }, set: { v in change { $0.direction = v } })) {
                        Text(L("Left|move")).tag(MoveDirection.left)
                        Text(L("Right|move")).tag(MoveDirection.right)
                        Text(L("Up|move")).tag(MoveDirection.up)
                        Text(L("Down|move")).tag(MoveDirection.down)
                    }
                    NumberField(label: L("Distance"), value: animation.distance, minimum: 0) { v in change { $0.distance = min(v, LayerAnimation.maximumDistance) } }
                    Toggle(L("Back and forth"), isOn: Binding(get: { animation.alternate }, set: { v in change { $0.alternate = v } }))
                }
                if animation.type == .pulse {
                    Picker(L("Pulses"), selection: Binding(get: { animation.property }, set: { p in change { $0.property = p } })) {
                        Text(L("Scale|pulse")).tag(PulseProperty.scale)
                        Text(L("Opacity")).tag(PulseProperty.opacity)
                    }
                }
                if animation.type == .progress {
                    NumberField(label: L("Start|progress"), value: animation.startRatio, minimum: 0, percent: true) { v in change { $0.startRatio = min(v, 1) } }
                    NumberField(label: L("End|progress"), value: animation.endRatio, minimum: 0, percent: true) { v in change { $0.endRatio = min(v, 1) } }
                }
                NumberField(label: L("Duration (s)"), value: animation.duration, minimum: 0.01) { v in change { $0.duration = min(v, LayerAnimation.maximumDuration) } }
                NumberField(label: L("Delay (s)"), value: animation.delay, minimum: 0) { v in change { $0.delay = min(v, LayerAnimation.maximumDelay) } }
                Picker(L("Easing"), selection: Binding(get: { animation.easing }, set: { easing in change { $0.easing = easing } })) {
                    Text(L("Linear")).tag(TransitionEasing.linear)
                    Text(L("Ease In")).tag(TransitionEasing.easeIn)
                    Text(L("Ease Out")).tag(TransitionEasing.easeOut)
                    Text(L("Ease In and Out")).tag(TransitionEasing.easeInOut)
                }
                HStack {
                    Toggle(L("Repeat forever"), isOn: Binding(get: { animation.repeatCount == nil }, set: { forever in change { $0.repeatCount = forever ? nil : 1 } }))
                    if let count = animation.repeatCount {
                        NumberField(label: L("Times"), value: Double(count), minimum: 1) { v in
                            change { $0.repeatCount = min(max(Int(v.rounded()), 1), LayerAnimation.maximumRepeat) }
                        }
                    }
                }
                HStack {
                    Button(L("Preview")) { previewing = true }
                        .popover(isPresented: $previewing, arrowEdge: .bottom) { AnimationPreview(node: node) }
                    Button(L("Remove Animation")) { update("Remove Animation") { $0.animation = nil } }
                }
            } else {
                HStack {
                    Button(L("Add Animation")) { update("Add Animation") { $0.animation = LayerAnimation(type: .fadeIn) } }
                    if TextSequence.hasSequences(in: node) || !ImageSequence.runs(in: node, start: 0).isEmpty {
                        Button(L("Preview")) { previewing = true }
                            .popover(isPresented: $previewing, arrowEdge: .bottom) { AnimationPreview(node: node) }
                    }
                }
                Text(L("Plays when the layer appears during playback, or when an interaction plays it: an entrance, a loop such as a spinner, or a progress bar."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    static func animationName(_ type: AnimationType) -> String {
        switch type {
        case .fadeIn: return L("Fade In")
        case .slideIn: return L("Slide In")
        case .scaleIn: return L("Scale In")
        case .spin: return L("Spin")
        case .pulse: return L("Pulse")
        case .shimmer: return L("Shimmer")
        case .move: return L("Move|animation")
        case .progress: return L("Progress")
        }
    }

    static func weightName(_ weight: Int) -> String {
        [100: L("Thin"), 200: L("Extra Light"), 300: L("Light|font weight"), 400: L("Regular"), 500: L("Medium"), 600: L("Semibold"), 700: L("Bold"), 800: L("Extra Bold"), 900: L("Black")][weight] ?? "\(weight)"
    }

    private func setLayout(_ action: String, _ next: AutoLayout) { update(action) { $0.layout = next } }

    private func layoutSection(_ layout: AutoLayout?) -> some View {
        InspectorSection(L("Auto Layout")) {
            overrideReset(["layout"])
            if layout != nil {
                Button(L("Remove")) { update("Remove Auto Layout") { $0.layout = nil } }
                    .buttonStyle(.borderless).font(.system(size: 11)).help(L("Remove Auto Layout")).accessibilityLabel(L("Remove Auto Layout"))
            } else {
                AddButton(label: L("Add Auto Layout")) { update("Add Auto Layout") { $0.layout = AutoLayout(direction: .vertical, spacing: 8) } }
            }
        } content: {
            if let layout {
                HStack(spacing: InspectorMetrics.gap) {
                    Picker(L("Direction"), selection: Binding(get: { layout.direction }, set: { v in update("Change Layout Direction") { $0.layout?.direction = v } })) {
                        Label(L("Vertical"), systemImage: "arrow.down").tag(LayoutDirection.vertical)
                        Label(L("Horizontal"), systemImage: "arrow.right").tag(LayoutDirection.horizontal)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    overrideReset(["layout.direction"])
                }
                HStack(alignment: .top, spacing: InspectorMetrics.gap) {
                    AlignmentGridView(layout: layout) { setLayout("Change Alignment", $0) }
                    VStack(spacing: 4) {
                        NumberField(label: L("Gap"), value: layout.spacing) { v in update("Change Spacing") { $0.layout?.spacing = v } }
                        // Each holds one axis of the grid: space between the main axis, stretch the cross axis.
                        let horizontal = layout.direction == .horizontal
                        Toggle(isOn: Binding(get: { layout.align == .spaceBetween }, set: { setLayout("Change Alignment", AlignmentGrid.settingSpaceBetween($0, in: layout)) })) {
                            Label(L("Space between"), systemImage: horizontal ? "arrow.left.and.right" : "arrow.up.and.down")
                        }
                        Toggle(isOn: Binding(get: { layout.crossAlign == .stretch }, set: { setLayout("Change Alignment", AlignmentGrid.settingStretch($0, in: layout)) })) {
                            Label(L("Stretch"), systemImage: horizontal ? "arrow.up.and.down" : "arrow.left.and.right")
                        }
                    }
                    .toggleStyle(BoxToggleStyle())
                    overrideReset(["layout.spacing", "layout.align", "layout.crossAlign"])
                }
                HStack(spacing: InspectorMetrics.gap) {
                    Text(L("Padding")).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    overrideReset(["layout.padding"])
                }
                HStack(spacing: 4) {
                    NumberField(label: L("Top"), caption: L("T|padding"), value: layout.padding.top, minimum: 0) { v in update("Change Padding") { $0.layout?.padding.top = v } }
                    NumberField(label: L("Right"), caption: L("R|padding"), value: layout.padding.right, minimum: 0) { v in update("Change Padding") { $0.layout?.padding.right = v } }
                    NumberField(label: L("Bottom"), caption: L("B|padding"), value: layout.padding.bottom, minimum: 0) { v in update("Change Padding") { $0.layout?.padding.bottom = v } }
                    NumberField(label: L("Left"), caption: L("L|padding"), value: layout.padding.left, minimum: 0) { v in update("Change Padding") { $0.layout?.padding.left = v } }
                }
            }
            Toggle(L("Clip content"), isOn: Binding(get: { node.clipsContent }, set: { v in update("Change Clipping") { $0.clipsContent = v } }))
                .toggleStyle(.checkbox)
        }
    }

    private func layoutGuidesSection(_ guides: [LayoutGuide]) -> some View {
        InspectorSection(L("Layout Guides"), accessory: {
            AddButton(label: L("Add layout guide")) { update("Add Layout Guide") { $0.layoutGuides.append(LayoutGuide(type: .grid)) } }
        }) {
            ForEach(Array(guides.enumerated()), id: \.offset) { index, guide in
                LayoutGuideRow(guide: guide, change: { action, key, change in
                    update(action, key.map { "layoutGuides.\(index).\($0)" }) { node in
                        if node.layoutGuides.indices.contains(index) { change(&node.layoutGuides[index]) }
                    }
                }, remove: {
                    update("Remove Layout Guide") { node in if node.layoutGuides.indices.contains(index) { node.layoutGuides.remove(at: index) } }
                })
            }
        }
    }

    /// The top-level frames an interaction can go to; the frame holding this layer comes last, since going to it is rarely meant.
    private var destinations: [DesignNode] {
        let own = displayed.index.ancestry(of: node.id).first
        let frames = displayed.document.nodes.filter { $0.type == .frame }
        return frames.filter { $0.id != own } + frames.filter { $0.id == own }
    }

    /// The default destination: the first top-level frame other than the one holding this layer.
    private var otherFrame: String? {
        let own = displayed.index.ancestry(of: node.id).first
        return displayed.document.nodes.first { $0.type == .frame && $0.id != own }?.id
    }

    /// Layers a visibility toggle can show and hide: the others in the top-level frame holding this layer, depth first.
    private var toggleCandidates: [DesignNode] {
        guard let top = displayed.index.ancestry(of: node.id).first.flatMap({ displayed.index.node($0) }) else { return [] }
        var result: [DesignNode] = []
        DesignDocument(nodes: top.children).forEach { if $0.id != node.id { result.append($0) } }
        return result
    }

    /// Whether this layer sits directly in a frame that scrolls during playback.
    private var inScrollingFrame: Bool {
        guard let parent = displayed.index.parentID(of: node.id) ?? nil else { return false }
        return (displayed.index.node(parent)?.scroll ?? .none) != .none
    }

    /// The layers whose animation an interaction can play or wait for: those in the top-level frame holding this layer, itself
    /// included, that have one.
    private var animatedLayers: [DesignNode] { layersInFrame { $0.animation != nil } }

    /// The text layers with a timer in the top-level frame holding this layer, itself included.
    private var timerLayers: [DesignNode] { layersInFrame { $0.text?.timer != nil } }

    /// Those that count down, so that they end.
    private var countdownLayers: [DesignNode] { layersInFrame { $0.text?.timer?.direction == .down } }

    private func layersInFrame(where matches: (DesignNode) -> Bool) -> [DesignNode] {
        guard let top = displayed.index.ancestry(of: node.id).first.flatMap({ displayed.index.node($0) }) else { return [] }
        var result: [DesignNode] = []
        DesignDocument(nodes: [top]).forEach { if matches($0) { result.append($0) } }
        return result
    }

    private static func trigger(_ trigger: InteractionTrigger) -> String {
        switch trigger {
        case .click: return "click"
        case .delay: return "after-delay"
        case .animationEnd: return "animation-end"
        case .timerEnd: return "timer-end"
        }
    }

    /// The trigger a newly chosen one starts with; nil when there is no animation or timer to wait for.
    private func trigger(for trigger: String) -> InteractionTrigger? {
        switch trigger {
        case "click": return .click
        case "after-delay": return .delay(1)
        case "timer-end": return countdownLayers.first.map { .timerEnd(layer: $0.id) }
        default: return animatedLayers.first.map { .animationEnd(layer: $0.id) }
        }
    }

    private static func action(_ action: InteractionAction) -> String {
        switch action {
        case .navigate: return "navigate"
        case .back: return "back"
        case .openOverlay: return "open-overlay"
        case .closeOverlay: return "close-overlay"
        case .toggleVisibility: return "toggle-visibility"
        case .playAnimation: return "play-animation"
        case .timer(let what, _): return what.rawValue
        }
    }

    /// What a newly chosen action starts with; nil when it has nothing to point at.
    private func action(for action: String) -> InteractionAction? {
        switch action {
        case "back": return .back
        case "close-overlay": return .closeOverlay
        case "navigate": return destinations.first.map { .navigate(destination: $0.id, transition: PrototypeTransition()) }
        case "open-overlay":
            // The frame holding the layer cannot be opened over itself.
            return otherFrame.map {
                .openOverlay(destination: $0, overlay: OverlaySettings(background: DesignColor(r: 0, g: 0, b: 0, a: 0.4)),
                             transition: PrototypeTransition(type: .dissolve))
            }
        case "play-animation": return animatedLayers.first.map { .playAnimation(targets: [$0.id]) }
        case "toggle-visibility": return toggleCandidates.first.map { .toggleVisibility(targets: [$0.id]) }
        default: return TimerAction(rawValue: action).flatMap { what in timerLayers.first.map { .timer(what, targets: [$0.id]) } }
        }
    }

    private func setAction(_ index: Int, _ action: InteractionAction, coalescing key: String? = nil) {
        update("Change Interaction", key.map { "interaction.\(index).\($0)" }) { node in
            if node.interactions.indices.contains(index) { node.interactions[index].action = action }
        }
    }

    private func setTrigger(_ index: Int, _ trigger: InteractionTrigger) {
        update("Change Interaction") { node in
            if node.interactions.indices.contains(index) { node.interactions[index].trigger = trigger }
        }
    }

    private func interactionSection(_ interactions: [DesignInteraction]) -> some View {
        InspectorSection(L("Prototype")) {
            if node.type == .frame {
                Picker(L("Scrolling"), selection: Binding(get: { node.scroll }, set: { v in update("Change Scrolling") { $0.scroll = v } })) {
                    Text(L("None|scrolling")).tag(ScrollDirection.none)
                    Text(L("Vertical")).tag(ScrollDirection.vertical)
                    Text(L("Horizontal")).tag(ScrollDirection.horizontal)
                }
            }
            if inScrollingFrame || node.fixedOnScroll {
                Toggle(L("Fix position when scrolling"), isOn: Binding(get: { node.fixedOnScroll }, set: { v in update("Change Scrolling") { $0.fixedOnScroll = v } }))
            }
            ForEach(Array(interactions.enumerated()), id: \.offset) { index, interaction in
                interactionControls(index, interaction)
                    // Rows are told apart by index, so a draft typed in one is dropped once the list changes.
                    .environment(\.inspectedLayer, "\(node.id) \(index)/\(interactions.count)")
                Divider()
            }
            Button(L("Add Interaction")) {
                update("Add Interaction") {
                    $0.interactions.append(DesignInteraction(otherFrame.map { .navigate(destination: $0, transition: PrototypeTransition()) } ?? .back))
                }
            }
            Text(interactions.isEmpty
                 ? L("A click, a delay, or the end of an animation or timer goes to another frame or back, opens or closes an overlay, shows and hides layers, plays animations, or controls timers.")
                 : L("Interactions with the same trigger are performed in this order."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            stateControls(L("While hovered"), L("Add Hover State"), node.states?.hover, key: "hover") { $0.hover = $1 }
            stateControls(L("While pressed"), L("Add Pressed State"), node.states?.pressed, key: "pressed") { $0.pressed = $1 }
        }
    }

    @ViewBuilder
    private func interactionControls(_ index: Int, _ interaction: DesignInteraction) -> some View {
        Picker(L("Trigger"), selection: Binding(get: { Self.trigger(interaction.trigger) }, set: { trigger in
            if let next = self.trigger(for: trigger) { setTrigger(index, next) }
        })) {
            Text(L("On click")).tag("click")
            Text(L("After delay")).tag("after-delay")
            if !animatedLayers.isEmpty || Self.trigger(interaction.trigger) == "animation-end" { Text(L("Animation ends")).tag("animation-end") }
            if !countdownLayers.isEmpty || Self.trigger(interaction.trigger) == "timer-end" { Text(L("Timer ends")).tag("timer-end") }
        }
        switch interaction.trigger {
        case .click: EmptyView()
        case .delay(let seconds):
            NumberField(label: L("Delay (s)"), value: seconds, minimum: 0) { setTrigger(index, .delay(min($0, InteractionTrigger.maximumDelay))) }
        case .animationEnd(let layer):
            layerPicker(layer, animatedLayers) { setTrigger(index, .animationEnd(layer: $0)) }
        case .timerEnd(let layer):
            layerPicker(layer, countdownLayers) { setTrigger(index, .timerEnd(layer: $0)) }
        }
        Picker(L("Action"), selection: Binding(get: { Self.action(interaction.action) }, set: { action in
            if let next = self.action(for: action) { setAction(index, next) }
        })) {
            Text(L("Navigate to|prototype")).tag("navigate")
            Text(L("Back|prototype")).tag("back")
            Text(L("Open Overlay")).tag("open-overlay")
            Text(L("Close Overlay")).tag("close-overlay")
            Text(L("Toggle Visibility")).tag("toggle-visibility")
            if !animatedLayers.isEmpty || Self.action(interaction.action) == "play-animation" { Text(L("Play Animation")).tag("play-animation") }
            if !timerLayers.isEmpty || TimerAction(rawValue: Self.action(interaction.action)) != nil {
                Text(L("Start Timer")).tag(TimerAction.start.rawValue)
                Text(L("Pause Timer")).tag(TimerAction.pause.rawValue)
                Text(L("Resume Timer")).tag(TimerAction.resume.rawValue)
                Text(L("Reset Timer")).tag(TimerAction.reset.rawValue)
            }
        }
        switch interaction.action {
        case .navigate(let destination, let transition):
            destinationPicker(index, destination) { .navigate(destination: $0, transition: transition) }
            transitionControls(index, transition) { .navigate(destination: destination, transition: $0) }
        case .openOverlay(let destination, let overlay, let transition):
            destinationPicker(index, destination) { .openOverlay(destination: $0, overlay: overlay, transition: transition) }
            overlayControls(index, overlay) { .openOverlay(destination: destination, overlay: $0, transition: transition) }
            transitionControls(index, transition) { .openOverlay(destination: destination, overlay: overlay, transition: $0) }
        case .toggleVisibility(let targets):
            targetControls(index, L("Shows the hidden and hides the shown among:"), targets, toggleCandidates) { .toggleVisibility(targets: $0) }
        case .playAnimation(let targets):
            targetControls(index, L("Plays from the start the animation of:"), targets, animatedLayers) { .playAnimation(targets: $0) }
        case .timer(let what, let targets):
            targetControls(index, L("Acts on the timers of:"), targets, timerLayers) { .timer(what, targets: $0) }
        case .back, .closeOverlay:
            EmptyView()
        }
        Button(L("Remove Interaction")) {
            update("Remove Interaction") { node in if node.interactions.indices.contains(index) { node.interactions.remove(at: index) } }
        }
    }

    private func layerPicker(_ layer: String, _ candidates: [DesignNode], _ set: @escaping (String) -> Void) -> some View {
        Picker(L("Layer"), selection: Binding(get: { layer }, set: set)) {
            ForEach(candidates) { Text($0.name).tag($0.id) }
            if !candidates.contains(where: { $0.id == layer }) { Text(displayed.index.node(layer)?.name ?? L("Missing layer")).tag(layer) }
        }
    }

    private func destinationPicker(_ index: Int, _ destination: String, _ make: @escaping (String) -> InteractionAction) -> some View {
        Picker(L("Destination"), selection: Binding(get: { destination }, set: { setAction(index, make($0)) })) {
            ForEach(destinations) { Text($0.name).tag($0.id) }
            if !destinations.contains(where: { $0.id == destination }) { Text(L("Missing frame")).tag(destination) }
        }
    }

    @ViewBuilder
    private func transitionControls(_ index: Int, _ transition: PrototypeTransition, _ make: @escaping (PrototypeTransition) -> InteractionAction) -> some View {
        Picker(L("Transition"), selection: Binding(get: { transition.type }, set: { type in
            var next = transition
            next.type = type
            setAction(index, make(next))
        })) {
            ForEach(TransitionType.allCases, id: \.self) { Text(Self.transitionName($0)).tag($0) }
        }
        if transition.type != .none {
            NumberField(label: L("Duration (s)"), value: transition.duration, minimum: 0) { seconds in
                var next = transition
                next.duration = min(seconds, PrototypeTransition.maximumDuration)
                setAction(index, make(next))
            }
            Picker(L("Easing"), selection: Binding(get: { transition.easing }, set: { easing in
                var next = transition
                next.easing = easing
                setAction(index, make(next))
            })) {
                Text(L("Linear")).tag(TransitionEasing.linear)
                Text(L("Ease In")).tag(TransitionEasing.easeIn)
                Text(L("Ease Out")).tag(TransitionEasing.easeOut)
                Text(L("Ease In and Out")).tag(TransitionEasing.easeInOut)
            }
        }
    }

    @ViewBuilder
    private func overlayControls(_ index: Int, _ overlay: OverlaySettings, _ make: @escaping (OverlaySettings) -> InteractionAction) -> some View {
        Picker(L("Position|overlay"), selection: Binding(get: { overlay.position }, set: { position in
            var next = overlay
            next.position = position
            setAction(index, make(next))
        })) {
            Text(L("Center|overlay position")).tag(OverlayPosition.center)
            Text(L("Bottom|overlay position")).tag(OverlayPosition.bottom)
            Text(L("Below Layer")).tag(OverlayPosition.belowTrigger)
        }
        if let background = overlay.background {
            ColorField(label: L("Background"), color: background, removeLabel: L("Remove background"), remove: {
                var next = overlay
                next.background = nil
                setAction(index, make(next))
            }) { color in
                var next = overlay
                next.background = color
                // A drag in the color picker is one undo step.
                setAction(index, make(next), coalescing: "overlay.background")
            }
        } else {
            Button(L("Add Background")) {
                var next = overlay
                next.background = DesignColor(r: 0, g: 0, b: 0, a: 0.4)
                setAction(index, make(next))
            }
        }
        Toggle(L("Close when clicking outside"), isOn: Binding(get: { overlay.closeOnOutsideClick }, set: { value in
            var next = overlay
            next.closeOnOutsideClick = value
            setAction(index, make(next))
        }))
    }

    @ViewBuilder
    private func targetControls(_ index: Int, _ title: String, _ targets: [String], _ candidates: [DesignNode],
                                _ make: @escaping ([String]) -> InteractionAction) -> some View {
        Text(title).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(targets, id: \.self) { id in
            HStack {
                Text(displayed.index.node(id)?.name ?? L("Missing layer")).lineLimit(1)
                Spacer()
                if targets.count > 1 {
                    Button { setAction(index, make(targets.filter { $0 != id })) } label: { Image(systemName: "minus").iconHitTarget() }
                        .buttonStyle(.borderless).help(L("Remove layer")).accessibilityLabel(L("Remove layer"))
                }
            }
        }
        let available = candidates.filter { !targets.contains($0.id) }
        Menu(L("Add Layer")) {
            ForEach(available) { candidate in
                Button(candidate.name) { setAction(index, make(targets + [candidate.id])) }
            }
        }
        .disabled(available.isEmpty)
    }

    /// One state's look: its own fill (or the layer's) and opacity, added and removed as a whole.
    private func changeState(_ action: String, _ key: String?, _ next: LayerStyle?, _ set: @escaping (inout LayerStates, LayerStyle?) -> Void) {
        update(action, key) { node in
            var states = node.states ?? LayerStates()
            set(&states, next)
            node.states = states == LayerStates() ? nil : states
        }
    }

    @ViewBuilder
    private func stateControls(_ title: String, _ add: String, _ style: LayerStyle?, key state: String,
                               _ set: @escaping (inout LayerStates, LayerStyle?) -> Void) -> some View {
        // Coalescing keys name the state, so hover and pressed edits stay separate undo steps.
        let change = { (action: String, key: String?, next: LayerStyle?) in changeState(action, key.map { $0.replacingOccurrences(of: "states.", with: "states.\(state).") }, next, set) }
        if let style {
            Text(title).foregroundStyle(.secondary)
            if let fill = style.fill {
                ColorField(label: L("Fill"), color: fill, removeLabel: L("Remove fill"), remove: { var next = style; next.fill = nil; change("Change State", nil, next) }) { color in
                    var next = style
                    next.fill = color
                    change("Change State", "states.fill", next)
                }
            } else {
                Button(L("Add Fill")) { var next = style; next.fill = node.fill ?? .white; change("Change State", nil, next) }
            }
            SliderRow(label: L("Opacity"), value: style.opacity ?? node.opacity) { value in
                var next = style
                next.opacity = value
                change("Change State", "states.opacity", next)
            }
            Button(L("Remove State")) { change("Remove State", nil, nil) }
        } else {
            Button(add) { change("Add State", nil, LayerStyle(opacity: 0.8)) }
        }
    }

    static func transitionName(_ type: TransitionType) -> String {
        switch type {
        case .none: return L("None|transition")
        case .dissolve: return L("Dissolve")
        case .pushLeft: return L("Push Left")
        case .pushRight: return L("Push Right")
        case .pushUp: return L("Push Up")
        case .pushDown: return L("Push Down")
        case .sheet: return L("Bottom Sheet")
        }
    }

    private func replaceImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .svg, .gif]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url), DesignRenderer.imageSize(data) != nil else { return }
        store.replaceImage(node.id, with: data)
    }
}

/// The layer's effects: one row per effect, the frontmost at the top like the layers panel, each with its type, settings that
/// expand below it, show or hide, and remove; a row's context menu moves it. Empty, the section folds to its title row and `+`.
private struct EffectsSection: View {
    let node: DesignNode
    let update: (String, String?, @escaping (inout DesignNode) -> Void) -> Void
    /// The rows whose settings are shown, by effect index.
    @State private var expanded: Set<Int> = []
    /// The effect count this view's own add or remove leads to; any other change to the count (undo, the Agent) collapses
    /// every row, since the indexes no longer name the same effects.
    @State private var expectedCount: Int?
    /// Bumped to rebuild the type menus after choosing Texture was cancelled.
    @State private var typeMenuRefresh = 0
    @Environment(\.inspectedLayer) private var layer

    var body: some View {
        InspectorSection(L("Effects"), accessory: { addMenu }) {
            if !node.effects.isEmpty {
                ForEach(node.effects.indices.reversed(), id: \.self) { index in row(index, node.effects[index]) }
            }
        }
        .onChange(of: layer) { expanded = []; expectedCount = nil }
        .onChange(of: node.effects.count) { _, count in
            if count != expectedCount { expanded = [] }
            expectedCount = nil
        }
    }

    /// The effect types this layer takes (noise, texture, and glass only on frames, rectangles, and ellipses), for a new effect
    /// or for the one at `index`: glass at most once, and not with a background blur, as `DesignJSON` requires.
    private func types(replacing index: Int? = nil) -> [EffectType] {
        let others = node.effects.indices.filter { $0 != index }.map { node.effects[$0].type }
        return EffectType.allCases.filter { type in
            guard type.supports(node.type) else { return false }
            if type == .glass { return !others.contains(.glass) && !others.contains(.backgroundBlur) }
            if type == .transform3D || type == .perspective { return !others.contains(type) }
            if type == .backgroundBlur { return !others.contains(.glass) }
            return true
        }
    }

    private var addMenu: some View {
        Menu {
            // As in the effects menu design: the established effects, Shader, then the Beta ones, divided.
            let groups = Dictionary(grouping: types(), by: \.menuGroup).sorted { $0.key < $1.key }.map(\.value)
            ForEach(groups.indices, id: \.self) { index in
                if index > 0 { Divider() }
                ForEach(groups[index], id: \.self) { type in add(type) }
            }
        } label: { MenuIcon(symbol: "plus", label: L("Add Effect")) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(L("Add Effect")).accessibilityLabel(L("Add Effect"))
    }

    private func add(_ type: EffectType) -> some View {
        Button {
            var effect = DesignEffect(type: type)
            // A texture needs its image first; cancelling the open panel adds nothing.
            if type == .texture {
                guard let data = Self.chooseTexture() else { return }
                effect.texture = data
            }
            let index = node.effects.count
            expectedCount = index + 1
            update("Add Effect", nil) { $0.effects.append(effect) }
            expanded.insert(index)
        } label: {
            Text(type.isBeta ? L("%@ (Beta)", Self.name(type)) : Self.name(type))
        }
    }

    @ViewBuilder private func row(_ index: Int, _ effect: DesignEffect) -> some View {
        let change = { (edit: @escaping (inout DesignEffect) -> Void) in
            update("Change Effect", nil) { node in if node.effects.indices.contains(index) { edit(&node.effects[index]) } }
        }
        let open = expanded.contains(index)
        HStack(spacing: 4) {
            Button { if open { expanded.remove(index) } else { expanded.insert(index) } } label: {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 11)).iconHitTarget()
            }
            .buttonStyle(.borderless)
            .help(open ? L("Hide effect settings") : L("Show effect settings"))
            .accessibilityLabel(open ? L("Hide effect settings") : L("Show effect settings"))
            Picker(L("Effect type"), selection: Binding(get: { effect.type }, set: { type in
                var texture: Data?
                if type == .texture, effect.type != .texture {
                    // Cancelled: the menu already shows Texture, so it is rebuilt to show the unchanged type again.
                    guard let data = Self.chooseTexture() else { typeMenuRefresh += 1; return }
                    texture = data
                }
                change { current in
                    guard current.type != type else { return }
                    var next = current.type.isShadow && type.isShadow ? current : DesignEffect(type: type, texture: texture)
                    next.type = type
                    next.visible = current.visible
                    current = next
                }
            })) {
                ForEach(types(replacing: index), id: \.self) { Text(Self.name($0)).tag($0) }
            }
            .labelsHidden()
            .id(typeMenuRefresh)
            Button { change { $0.visible.toggle() } } label: {
                Image(systemName: effect.visible ? "eye" : "eye.slash").font(.system(size: 11)).iconHitTarget()
            }
            .buttonStyle(.borderless)
            .help(effect.visible ? L("Hide effect") : L("Show effect"))
            .accessibilityLabel(effect.visible ? L("Hide effect") : L("Show effect"))
            RemoveButton(label: L("Remove effect")) {
                expectedCount = node.effects.count - 1
                update("Remove Effect", nil) { if $0.effects.indices.contains(index) { $0.effects.remove(at: index) } }
                expanded = Set(expanded.compactMap { $0 < index ? $0 : $0 > index ? $0 - 1 : nil })
            }
        }
        .contextMenu {
            // Up brings the effect forward, drawn later.
            Button(L("Move Up")) { move(index, by: 1) }.disabled(index == node.effects.count - 1)
            Button(L("Move Down")) { move(index, by: -1) }.disabled(index == 0)
        }
        if open {
            VStack(alignment: .leading, spacing: InspectorMetrics.gap) {
                if effect.type == .texture {
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Tile size"), caption: L("Size|texture"), value: effect.size) { v in
                            change { $0.size = min(DesignEffect.textureSizes.upperBound, max(DesignEffect.textureSizes.lowerBound, v)) }
                        }
                        NumberField(label: L("Opacity"), symbol: "circle.lefthalf.filled", value: effect.opacity, percent: true) { v in
                            change { $0.opacity = v }
                        }
                    }
                    Picker(L("Blend"), selection: Binding(get: { effect.blend }, set: { v in change { $0.blend = v } })) {
                        ForEach(TextureBlend.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
                    }
                    Button(L("Replace Image…")) {
                        guard let data = Self.chooseTexture() else { return }
                        change { $0.texture = data }
                    }
                }
                if effect.type == .noise {
                    ColorField(label: L("Noise color"), color: effect.color) { c in
                        update("Change Effect", "effects.\(index).color") { node in if node.effects.indices.contains(index) { node.effects[index].color = c } }
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Grain size"), caption: L("Size|noise"), value: effect.size) { v in
                            change { $0.size = min(DesignEffect.noiseSizes.upperBound, max(DesignEffect.noiseSizes.lowerBound, v)) }
                        }
                        NumberField(label: L("Density"), value: effect.density, percent: true) { v in change { $0.density = v } }
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Seed"), value: Double(effect.seed), minimum: 0) { v in change { $0.seed = Int(v.rounded()) } }
                        Spacer().frame(maxWidth: .infinity)
                    }
                }
                if effect.type == .shader, let entry = ShaderCatalog.entry(effect.shader) {
                    Picker(L("Shader"), selection: Binding(get: { effect.shader }, set: { id in
                        guard let next = ShaderCatalog.entry(id) else { return }
                        change { $0.shader = next.id; $0.shaderParams = next.defaults }
                    })) {
                        ForEach(ShaderCatalog.all, id: \.id) { Text(L($0.name)).tag($0.id) }
                    }
                    ForEach(entry.parameters, id: \.name) { parameter in
                        switch effect.shaderParams[parameter.name] ?? parameter.defaultValue {
                        case .number(let number):
                            NumberField(label: L(parameter.label), value: number) { v in
                                let range = parameter.range ?? -DesignJSON.maximumMagnitude...DesignJSON.maximumMagnitude
                                change { $0.shaderParams[parameter.name] = .number(min(range.upperBound, max(range.lowerBound, v))) }
                            }
                        case .color(let color):
                            ColorField(label: L(parameter.label), color: color) { c in
                                update("Change Effect", "effects.\(index).\(parameter.name)") { node in
                                    if node.effects.indices.contains(index) { node.effects[index].shaderParams[parameter.name] = .color(c) }
                                }
                            }
                        }
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Opacity"), symbol: "circle.lefthalf.filled", value: effect.opacity, percent: true) { v in
                            change { $0.opacity = v }
                        }
                        Spacer().frame(maxWidth: .infinity)
                    }
                    Picker(L("Blend"), selection: Binding(get: { effect.blend }, set: { v in change { $0.blend = v } })) {
                        ForEach(TextureBlend.allCases, id: \.self) { Text(Self.name($0)).tag($0) }
                    }
                }
                if effect.type == .transform3D {
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("X rotation"), caption: "X°", value: effect.rotateX) { v in
                            change { $0.rotateX = min(DesignEffect.maximumRotation, max(-DesignEffect.maximumRotation, v)) }
                        }
                        NumberField(label: L("Y rotation"), caption: "Y°", value: effect.rotateY) { v in
                            change { $0.rotateY = min(DesignEffect.maximumRotation, max(-DesignEffect.maximumRotation, v)) }
                        }
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Depth"), caption: "Z", value: effect.translateZ) { v in
                            change { $0.translateZ = min(DesignEffect.maximumDepth, max(-DesignEffect.maximumDepth, v)) }
                        }
                        Spacer().frame(maxWidth: .infinity)
                    }
                }
                if effect.type == .perspective {
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Distance"), value: effect.distance) { v in
                            let range = DesignEffect.perspectiveDistances
                            change { $0.distance = min(range.upperBound, max(range.lowerBound, v)) }
                        }
                        Spacer().frame(maxWidth: .infinity)
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Origin X"), value: effect.originX, percent: true) { v in change { $0.originX = v } }
                        NumberField(label: L("Origin Y"), value: effect.originY, percent: true) { v in change { $0.originY = v } }
                    }
                }
                if effect.type == .glass {
                    ColorField(label: L("Tint"), color: effect.color) { c in
                        update("Change Effect", "effects.\(index).color") { node in if node.effects.indices.contains(index) { node.effects[index].color = c } }
                    }
                }
                if effect.type.isShadow {
                    ColorField(label: L("Shadow color"), color: effect.color) { c in
                        update("Change Effect", "effects.\(index).color") { node in if node.effects.indices.contains(index) { node.effects[index].color = c } }
                    }
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: "X", value: effect.x) { v in change { $0.x = v } }
                        NumberField(label: "Y", value: effect.y) { v in change { $0.y = v } }
                    }
                }
                if [.dropShadow, .innerShadow, .layerBlur, .backgroundBlur, .glass].contains(effect.type) {
                    HStack(spacing: InspectorMetrics.gap) {
                        NumberField(label: L("Blur"), value: effect.radius, minimum: 0) { v in change { $0.radius = min(v, DesignEffect.maximumRadius) } }
                        // Text and icon shadows follow the glyphs, which spread does not grow.
                        if effect.type.isShadow, node.type != .text, node.type != .icon {
                            NumberField(label: L("Spread"), value: effect.spread) { v in change { $0.spread = v } }
                        } else if effect.type == .glass {
                            NumberField(label: L("Saturation"), value: effect.saturation, minimum: 0) { v in change { $0.saturation = min(v, 2) } }
                        } else {
                            Spacer().frame(maxWidth: .infinity)
                        }
                    }
                    if effect.type == .glass {
                        HStack(spacing: InspectorMetrics.gap) {
                            NumberField(label: L("Highlight"), value: effect.highlight, percent: true) { v in change { $0.highlight = v } }
                            Spacer().frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .padding(.leading, 20)
        }
    }

    private func move(_ index: Int, by offset: Int) {
        let target = index + offset
        guard node.effects.indices.contains(target) else { return }
        update("Reorder Effects", nil) { node in
            guard node.effects.indices.contains(index), node.effects.indices.contains(target) else { return }
            node.effects.swapAt(index, target)
        }
        let wasOpen = expanded.contains(index), otherOpen = expanded.contains(target)
        expanded.remove(index); expanded.remove(target)
        if wasOpen { expanded.insert(target) }
        if otherOpen { expanded.insert(index) }
    }

    static func name(_ type: EffectType) -> String {
        switch type {
        case .dropShadow: return L("Drop Shadow")
        case .innerShadow: return L("Inner Shadow")
        case .layerBlur: return L("Layer Blur")
        case .backgroundBlur: return L("Background Blur")
        case .noise: return L("Noise")
        case .texture: return L("Texture")
        case .glass: return L("Glass")
        case .shader: return L("Shader")
        case .transform3D: return L("3D Transform")
        case .perspective: return L("Perspective")
        }
    }

    static func name(_ blend: TextureBlend) -> String {
        switch blend {
        case .normal: return L("Normal|blend")
        case .multiply: return L("Multiply")
        case .screen: return L("Screen|blend")
        case .overlay: return L("Overlay|blend")
        case .softLight: return L("Soft Light")
        }
    }

    /// Asks for the PNG, JPEG, or SVG a texture repeats; nil when cancelled or unreadable.
    static func chooseTexture() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .svg]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url), DesignRenderer.imageSize(data) != nil else { return nil }
        return data
    }
}

/// One layout guide in the properties panel: its type icon, a summary that opens its settings, show/hide, and remove.
private struct LayoutGuideRow: View {
    let guide: LayoutGuide
    /// Applies a change as one undo step named by the first argument; the second, when given, coalesces repeated changes.
    let change: (String, String?, @escaping (inout LayoutGuide) -> Void) -> Void
    let remove: () -> Void
    @State private var editing = false

    static func symbol(_ type: LayoutGuideType) -> String {
        switch type {
        case .grid: return "grid"
        case .columns: return "rectangle.split.3x1"
        case .rows: return "rectangle.split.1x2"
        }
    }

    static func typeName(_ type: LayoutGuideType) -> String {
        switch type {
        case .grid: return L("Grid|layout guide")
        case .columns: return L("Columns")
        case .rows: return L("Rows")
        }
    }

    static func summary(_ guide: LayoutGuide) -> String {
        switch guide.type {
        case .grid: return L("Grid %@", NumberInput.format(guide.size))
        case .columns: return L("Columns %d", guide.count)
        case .rows: return L("Rows %d", guide.count)
        }
    }

    var body: some View {
        HStack(spacing: InspectorMetrics.gap) {
            Button { editing = true } label: {
                FieldBox {
                    Image(systemName: Self.symbol(guide.type)).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 14)
                    Text(Self.summary(guide)).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(guide.visible ? .primary : .secondary)
            .popover(isPresented: $editing, arrowEdge: .leading) { editor.padding(12).frame(width: 220) }
            Button { change(guide.visible ? "Hide Layout Guide" : "Show Layout Guide", nil) { $0.visible.toggle() } } label: {
                Image(systemName: guide.visible ? "eye" : "eye.slash").font(.system(size: 11)).iconHitTarget()
            }
            .buttonStyle(.borderless)
            .help(guide.visible ? L("Hide layout guide") : L("Show layout guide"))
            .accessibilityLabel(guide.visible ? L("Hide layout guide") : L("Show layout guide"))
            RemoveButton(label: L("Remove layout guide"), action: remove)
        }
    }

    @ViewBuilder private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(L("Type|layout guide"), selection: Binding(get: { guide.type }, set: { v in change("Change Layout Guide", nil) { $0.type = v } })) {
                ForEach(LayoutGuideType.allCases, id: \.self) { Text(Self.typeName($0)).tag($0) }
            }
            if guide.type == .grid {
                NumberField(label: L("Size|layout guide"), value: guide.size, minimum: 1) { v in change("Change Layout Guide", nil) { $0.size = v } }
            } else {
                NumberField(label: L("Count"), value: Double(guide.count), minimum: 1) { v in
                    change("Change Layout Guide", nil) { $0.count = min(LayoutGuide.maximumCount, max(1, Int(v.rounded()))) }
                }
                Picker(L("Alignment"), selection: Binding(get: { guide.align }, set: { v in change("Change Layout Guide", nil) { $0.align = v } })) {
                    Text(L("Stretch")).tag(LayoutGuideAlign.stretch)
                    Text(L("Start")).tag(LayoutGuideAlign.start)
                    Text(L("Center")).tag(LayoutGuideAlign.center)
                    Text(L("End")).tag(LayoutGuideAlign.end)
                }
                if guide.align != .stretch {
                    NumberField(label: guide.type == .columns ? L("Width") : L("Height"), value: guide.width, minimum: 1) { v in
                        change("Change Layout Guide", nil) { $0.width = v }
                    }
                }
                NumberField(label: L("Gutter"), value: guide.gutter, minimum: 0) { v in change("Change Layout Guide", nil) { $0.gutter = v } }
                NumberField(label: L("Margin"), value: guide.margin, minimum: 0, disabled: guide.align == .center) { v in
                    change("Change Layout Guide", nil) { $0.margin = v }
                }
            }
            ColorField(label: L("Color"), color: guide.color) { c in change("Change Layout Guide", "color") { $0.color = c } }
        }
        .font(.system(size: 12))
    }
}
