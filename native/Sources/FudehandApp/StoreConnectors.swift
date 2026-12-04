import AppKit
import FudehandCore

/// Connectors: canvas gestures, the right-click menu, and the commands shared with the properties panel and the control channel.
extension FudehandStore {
    func canvasBeginConnector(_ drag: ConnectorDrag) {
        canvasBeginGesture(drag.stepName)
        connectorDrag = (index, DesignDocument.newID(existing: editor.document.allIDs()), false)
    }

    func canvasDragConnector(_ drag: ConnectorDrag, to point: Point, scale: Double, constrained: Bool, freely: Bool) {
        guard let current = connectorDrag else { return }
        // Something else (an Agent) edited the document during the drag: it goes on from there.
        if let start = editor.gestureStart, start != current.start.document {
            connectorDrag = (DesignIndex(start), current.id, true)
        }
        guard let (start, id, rebased) = connectorDrag else { return }
        var drag = drag
        if rebased, case .segment(let connector, let segment, _) = drag {
            // The bend pulled out so far is in the document: it is the bend that goes on moving. An orthogonal line's segments
            // have been renumbered, so it stays as it is.
            guard start.node(connector)?.connector?.routing != .orthogonal else { return }
            drag = .waypoint(connector, segment)
        }
        let next = ConnectorEditing.applying(drag, at: point, to: start, scale: scale, constrained: constrained, freely: freely, newID: id)
        applyLive { $0 = next }
    }

    func canvasEndConnector(_ drag: ConnectorDrag, scale: Double) {
        guard let (_, id, _) = connectorDrag else { return }
        let connector = drag.connector ?? id
        applyLive { ConnectorEditing.tidy(connector, in: &$0, tolerance: 4 / scale) }
        canvasEndGesture()
        if editor.document.node(connector) != nil { setSelection([connector]) }
        if drag.isNew { tool = .move }
    }

    func canvasCancelConnector() {
        let id = connectorDrag?.id
        cancelGesture()
        // An Agent's edit during the drag recorded the connector drawn so far.
        if let id, editor.document.node(id) != nil { edit("Delete Layers") { try $0.delete([id]) } }
    }

    func canvasInsert(_ id: String, into connector: String) {
        applyLive { document in
            var next = document
            if (try? ConnectorEditing.insert(id, into: connector, of: &next)) != nil { document = next }
        }
    }

    func canvasAddLabel(_ connector: String, at point: Point) { addConnectorLabel(connector, at: point) }

    func canvasConnectorMenu(_ id: String, waypoint: Int?, at point: Point) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, enabled: Bool = true, _ action: @escaping @MainActor () -> Void) {
            let item = ActionMenuItem(title: title, perform: action)
            item.isEnabled = enabled
            menu.addItem(item)
        }
        let connector = index.node(id)?.connector
        if let waypoint { add(L("Delete Bend")) { [weak self] in self?.deleteBend(waypoint, of: id) } }
        add(L("Add Label")) { [weak self] in self?.addConnectorLabel(id, at: point) }
        add(L("Swap Ends")) { [weak self] in self?.swapConnectorEnds(id) }
        add(L("Reset Line"), enabled: connector?.waypoints.isEmpty == false) { [weak self] in self?.resetConnector(id) }
        return menu
    }

    // MARK: Commands

    func updateConnector(_ id: String, _ name: String, coalescing: String? = nil, _ change: @escaping (inout DesignConnector) -> Void) {
        updateNode(id, name, coalescing: coalescing) { node in
            guard var connector = node.connector else { return }
            change(&connector)
            node.connector = connector
        }
    }

    func deleteBend(_ waypoint: Int, of id: String) {
        updateConnector(id, "Delete Bend") { if $0.waypoints.indices.contains(waypoint) { $0.waypoints.remove(at: waypoint) } }
    }

    func resetConnector(_ id: String) { updateConnector(id, "Reset Line") { $0.waypoints = [] } }

    func swapConnectorEnds(_ id: String) { updateConnector(id, "Swap Ends") { $0.swapEnds() } }

    /// Adds a label on the line nearest `point` (canvas coordinates), or in its middle, and selects the connector so it can be edited.
    func addConnectorLabel(_ id: String, at point: Point? = nil) {
        guard let rect = index.worldRect(id) else { return }
        updateConnector(id, "Add Connector Label") { connector in
            let path = ConnectorPath.flattened(connector.geometry.route, connector.routing)
            let position = point.map { ConnectorPath.nearest(Point(x: $0.x - rect.x, y: $0.y - rect.y), on: path).position } ?? 0.5
            connector.labels.append(ConnectorLabel(text: L("Label"), position: position))
        }
        setSelection([id])
        inspectorTab = .design
    }

    /// Makes an attached end smart, or fixed where it is now; an end on a field row stays on it, fixed at the side it is at.
    func setConnectorEnd(_ id: String, _ end: ConnectorEndpoint, fixed: Bool) {
        guard let connector = index.node(id)?.connector, let box = index.worldRect(id), let attachment = connector.end(end).attachment,
              let rect = index.worldRect(attachment.node) else { return }
        let point = connector.end(end).point
        // A rotated shape can reach past its rectangle, so its end keeps a fraction outside 0–1.
        let turned = (index.node(attachment.node)?.shape?.rotation ?? 0) != 0
        func fraction(_ value: Double, _ start: Double, _ length: Double) -> Double {
            guard length > 0 else { return 0.5 }
            return turned ? ConnectorEditing.fraction((value - start) / length) : min(max((value - start) / length, 0), 1)
        }
        let anchor = Point(x: fraction(box.x + point.x, rect.x, rect.width), y: fraction(box.y + point.y, rect.y, rect.height))
        let next: ConnectorAttachment
        if case .field(let node, let field, _) = attachment {
            next = .field(node, field, fixed ? (anchor.x < 0.5 ? .left : .right) : nil)
        } else {
            next = fixed ? .fixed(attachment.node, anchor) : .smart(attachment.node)
        }
        updateConnector(id, "Change Connector End") { $0[keyPath: end.keyPath].attachment = next }
    }

    /// Inserts layer `id` into connector `connector` as one undo step, and returns the id of the second connector.
    @discardableResult
    func insert(_ id: String, into connector: String, step: String) throws -> String {
        var second = ""
        try perform(step) { second = try ConnectorEditing.insert(id, into: connector, of: &$0) }
        return second
    }

    /// Sets the document's connector style and jumps (nil leaves them) as one undo step.
    func setConnectorDefaults(style: ConnectorStyle? = nil, jumps: ConnectorJump? = nil, step: String = "Change Connector Defaults") throws {
        try perform(step) { document in
            if let style { document.connectorStyle = style }
            if let jumps { document.connectorJumps = jumps }
        }
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let perform: @MainActor () -> Void

    init(title: String, perform: @escaping @MainActor () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func run() { MainActor.assumeIsolated { perform() } }
}
