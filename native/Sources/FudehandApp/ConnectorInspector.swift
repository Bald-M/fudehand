import FudehandCore
import SwiftUI

/// The properties panel's sections for a connector: how it runs, its ends, and its labels.
struct ConnectorSection<Reset: View>: View {
    @ObservedObject var store: FudehandStore
    let id: String
    let connector: DesignConnector
    @ViewBuilder let reset: Reset

    private func update(_ name: String, _ key: String? = nil, _ change: @escaping (inout DesignConnector) -> Void) {
        store.updateConnector(id, name, coalescing: key, change)
    }

    var body: some View {
        InspectorSection(L("Connector"), accessory: { reset }) {
            Picker(L("Routing"), selection: Binding(get: { connector.routing }, set: { v in update("Change Routing") { $0.routing = v } })) {
                Text(L("Straight")).tag(ConnectorRouting.straight)
                Text(L("Orthogonal")).tag(ConnectorRouting.orthogonal)
                Text(L("Curved")).tag(ConnectorRouting.curved)
            }
            HStack(spacing: InspectorMetrics.gap) {
                if connector.routing == .orthogonal {
                    NumberField(label: L("Corner radius"), symbol: "square.dashed", value: connector.cornerRadius, minimum: 0) { v in
                        update("Change Corner Radius") { $0.cornerRadius = v }
                    }
                }
                Toggle(isOn: Binding(get: { connector.isDouble }, set: { v in update("Change Double Line") { $0.isDouble = v } })) {
                    Text(L("Double Line"))
                }
                .toggleStyle(BoxToggleStyle())
            }
            Picker(L("Dash"), selection: Binding(get: { Dash(connector.dash) }, set: { v in update("Change Dash") { $0.dash = v.pattern(keeping: $0.dash) } })) {
                Text(L("Solid|dash")).tag(Dash.solid)
                Text(L("Dashed")).tag(Dash.dashed)
                Text(L("Dotted")).tag(Dash.dotted)
                Text(L("Custom|dash")).tag(Dash.custom)
            }
            if !connector.dash.isEmpty {
                FieldBox {
                    Text(L("Pattern")).font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
                    CommitText(label: L("Dash pattern"), value: connector.dash.map(NumberInput.format).joined(separator: ", ")) { text in
                        if let pattern = Dash.parse(text) { update("Change Dash") { $0.dash = pattern } }
                    }
                }
            }
            Picker(L("Line Jumps"), selection: Binding(get: { connector.jump }, set: { v in update("Change Line Jumps") { $0.jump = v } })) {
                Text(L("Document Default")).tag(ConnectorJump?.none)
                JumpOptions<ConnectorJump?>()
            }
        }
        endSection(.start, L("Start"))
        endSection(.end, L("End"))
        InspectorSection(L("Labels"), accessory: { AddButton(label: L("Add Label")) { store.addConnectorLabel(id) } }) {
            ForEach(connector.labels.indices, id: \.self) { number in
                if connector.labels.indices.contains(number) { labelRow(number, connector.labels[number]) }
            }
        }
        InspectorSection(L("Line")) {
            HStack(spacing: InspectorMetrics.gap) {
                Button(L("Swap Ends")) { store.swapConnectorEnds(id) }
                Button(L("Reset Line")) { store.resetConnector(id) }.disabled(connector.waypoints.isEmpty)
            }
            Button(L("Use as Default Style")) {
                guard let node = store.editor.document.node(id), let style = ConnectorStyle(of: node) else { return }
                try? store.setConnectorDefaults(style: style)
            }
        }
    }

    private func endSection(_ which: ConnectorEndpoint, _ title: String) -> some View {
        let end = connector.end(which)
        return InspectorSection(title) {
            HStack(spacing: InspectorMetrics.gap) {
                Picker(L("%@ marker", title), selection: Binding(get: { end.marker }, set: { v in update("Change Marker") { $0[keyPath: which.keyPath].marker = v } })) {
                    Text(L("None|connector")).tag(ConnectorMarker.none)
                    Text(L("Solid Arrow")).tag(ConnectorMarker.arrow)
                    Text(L("Hollow Arrow")).tag(ConnectorMarker.hollowArrow)
                    Text(L("Circle|marker")).tag(ConnectorMarker.circle)
                    Text(L("Square|marker")).tag(ConnectorMarker.square)
                    Text(L("Diamond|marker")).tag(ConnectorMarker.diamond)
                    Divider()
                    Text(L("One|cardinality")).tag(ConnectorMarker.one)
                    Text(L("Many|cardinality")).tag(ConnectorMarker.many)
                    Text(L("Only One|cardinality")).tag(ConnectorMarker.onlyOne)
                    Text(L("Zero or One|cardinality")).tag(ConnectorMarker.zeroOrOne)
                    Text(L("One or Many|cardinality")).tag(ConnectorMarker.oneOrMany)
                    Text(L("Zero or Many|cardinality")).tag(ConnectorMarker.zeroOrMany)
                }
                .labelsHidden()
                NumberField(label: L("Marker size"), symbol: "arrow.up.left.and.arrow.down.right", value: end.markerSize, minimum: 1) { v in
                    update("Change Marker Size", "\(which.rawValue).markerSize") { $0[keyPath: which.keyPath].markerSize = min(v, ConnectorEnd.markerSizes.upperBound) }
                }
                .disabled(end.marker == .none)
            }
            if let attachment = end.attachment {
                LabeledContent(L("Attached to")) { Text(attachedName(attachment)).lineLimit(1) }
                if attachment.isOnLayer {
                    Picker(L("Attachment"), selection: Binding(get: { attachment.isFixed }, set: { store.setConnectorEnd(id, which, fixed: $0) })) {
                        Text(L("Smart")).tag(false)
                        Text(L("Fixed")).tag(true)
                    }
                    .pickerStyle(.segmented)
                }
            }
        }
    }

    /// The layer an end is attached to, with the field when it is on a field row.
    private func attachedName(_ attachment: ConnectorAttachment) -> String {
        guard let node = store.documentIndex.node(attachment.node) else { return L("Deleted") }
        guard case .field(_, let field, _) = attachment, let name = node.table?.text(field, .name) else { return node.name }
        return "\(node.name).\(name)"
    }

    private func labelRow(_ number: Int, _ label: ConnectorLabel) -> some View {
        func change(_ name: String, _ key: String? = nil, _ body: @escaping (inout ConnectorLabel) -> Void) {
            update(name, key.map { "label\(number).\($0)" }) { if $0.labels.indices.contains(number) { body(&$0.labels[number]) } }
        }
        return VStack(alignment: .leading, spacing: InspectorMetrics.gap) {
            HStack(spacing: InspectorMetrics.gap) {
                FieldBox { CommitText(label: L("Label text"), value: label.text) { text in change("Change Label") { $0.text = text } } }
                RemoveButton(label: L("Remove Label")) { update("Remove Label") { if $0.labels.indices.contains(number) { $0.labels.remove(at: number) } } }
            }
            Picker(L("Placement"), selection: Binding(get: { label.placement }, set: { v in change("Change Label Placement") { $0.placement = v } })) {
                Text(L("On Line")).tag(ConnectorLabelPlacement.center)
                Text(L("Left|of a line")).tag(ConnectorLabelPlacement.left)
                Text(L("Right|of a line")).tag(ConnectorLabelPlacement.right)
            }
            HStack(spacing: InspectorMetrics.gap) {
                NumberField(label: L("Position on line"), symbol: "arrow.left.and.right", value: label.position, percent: true, scrub: 0.01) { v in
                    change("Move Connector Label", "position") { $0.position = v }
                }
                NumberField(label: L("Font size"), symbol: "textformat.size", value: label.fontSize, minimum: 1) { v in change("Change Font Size") { $0.fontSize = v } }
            }
            ColorField(label: L("Label color"), color: label.color) { c in change("Change Label Color", "color") { $0.color = c } }
            if number < connector.labels.count - 1 { Divider() }
        }
    }
}

/// The dash patterns the panel offers by name.
private enum Dash: Hashable {
    case solid, dashed, dotted, custom

    init(_ pattern: [Double]) {
        switch pattern {
        case []: self = .solid
        case [6, 4]: self = .dashed
        case [1, 3]: self = .dotted
        default: self = .custom
        }
    }

    func pattern(keeping current: [Double]) -> [Double] {
        switch self {
        case .solid: return []
        case .dashed: return [6, 4]
        case .dotted: return [1, 3]
        case .custom: return Dash(current) == .custom ? current : [8, 4, 2, 4]
        }
    }

    /// Numbers separated by commas or spaces; nil when they are not a dash pattern.
    static func parse(_ text: String) -> [Double]? {
        let parts = text.split { ", ，".contains($0) }
        let values = parts.compactMap { Double($0) }
        guard values.count == parts.count, values.count <= DesignConnector.maximumDashes,
              values.allSatisfy({ (0...DesignJSON.maximumMagnitude).contains($0) }), values.contains(where: { $0 > 0 }) else { return nil }
        return values
    }
}

private struct JumpOptions<Tag: Hashable>: View {
    var body: some View {
        Text(L("None|connector")).tag(ConnectorJump.none as! Tag)
        Text(L("Arc|line jump")).tag(ConnectorJump.arc as! Tag)
        Text(L("Gap|line jump")).tag(ConnectorJump.gap as! Tag)
    }
}

private extension ConnectorAttachment {
    var isFixed: Bool {
        switch self {
        case .fixed, .field(_, _, .some): return true
        default: return false
        }
    }
    var isOnLayer: Bool { if case .line = self { return false } else { return true } }
}

/// The document's connector settings, shown while nothing is selected.
struct ConnectorDefaultsSection: View {
    @ObservedObject var store: FudehandStore
    let document: DesignDocument

    var body: some View {
        InspectorSection(L("Connectors")) {
            Picker(L("Line Jumps"), selection: Binding(get: { document.connectorJumps }, set: { try? store.setConnectorDefaults(jumps: $0) })) {
                JumpOptions<ConnectorJump>()
            }
            Text(L("New connectors use the document’s default style. Set it from a selected connector.")).font(.caption)
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(L("Reset Default Style")) { try? store.setConnectorDefaults(style: ConnectorStyle()) }
                .disabled(document.connectorStyle == ConnectorStyle())
        }
    }
}
