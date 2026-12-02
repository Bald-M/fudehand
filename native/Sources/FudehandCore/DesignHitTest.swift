import Foundation

/// Which layer a click on the canvas selects (Figma-style rules), with no AppKit dependency.
public enum DesignHitTest {
    /// The id path, from the top level to the deepest level, of the topmost visible, unlocked layer under a point in canvas coordinates. Locked or hidden layers and their children are skipped;
    /// children outside a frame that clips its content cannot be hit.
    /// A connector is hit on its line (within `tolerance`) and its labels. `ignored` is never hit.
    public static func path(at point: Point, in document: DesignDocument, tolerance: Double = 4, ignoring ignored: String? = nil) -> [String] {
        func search(_ nodes: [DesignNode], origin: Point) -> [String]? {
            // Indexing reads the fields in place, where `for node in` would copy every layer it passes.
            for i in nodes.indices.reversed() where nodes[i].visible && !nodes[i].locked && nodes[i].id != ignored {
                let rect = Rect(x: origin.x + nodes[i].x, y: origin.y + nodes[i].y, width: nodes[i].width, height: nodes[i].height)
                if nodes[i].type == .connector {
                    if hits(nodes[i], at: Point(x: point.x - rect.x, y: point.y - rect.y), tolerance) { return [nodes[i].id] }
                    continue
                }
                let inside = nodes[i].shape == nil ? rect.contains(point) : nodes[i].covers(Point(x: point.x - rect.x, y: point.y - rect.y))
                let clips = nodes[i].type == .frame && nodes[i].clipsContent
                if !clips || inside, let deeper = search(nodes[i].children, origin: Point(x: rect.x, y: rect.y)) {
                    return [nodes[i].id] + deeper
                }
                // A group has no content of its own and can only be hit through its children.
                if inside, nodes[i].type != .group { return [nodes[i].id] }
            }
            return nil
        }
        return search(document.nodes, origin: Point(x: 0, y: 0)) ?? []
    }

    static func hits(_ node: DesignNode, at point: Point, _ tolerance: Double) -> Bool {
        guard let connector = node.connector else { return false }
        if connector.geometry.labelFrames.contains(where: { $0.contains(point) }) { return true }
        let reach = max(tolerance, (node.stroke?.width ?? 0) * (connector.isDouble ? 1.5 : 0.5))
        // Cheap first: most connectors are nowhere near.
        guard point.x >= -reach, point.y >= -reach, point.x <= node.width + reach, point.y <= node.height + reach else { return false }
        return ConnectorPath.nearest(point, on: ConnectorPath.flattened(connector.geometry.route, connector.routing)).distance <= reach
    }

    /// Decides which level of the hit path to select given the current selection: inside a top-level frame or container shape its children are selected directly; siblings of a selected layer can be hit directly;
    /// `deep` (⌘-click) selects the deepest level.
    public static func selectable(path: [String], selection: Set<String>, document: DesignDocument, deep: Bool) -> String? {
        selectable(path: path, selection: selection, index: DesignIndex(document), deep: deep)
    }

    public static func selectable(path: [String], selection: Set<String>, index: DesignIndex, deep: Bool) -> String? {
        guard !path.isEmpty else { return nil }
        if deep { return path.last }
        var depth = 0
        if path.count > 1, let top = index.node(path[0]), top.type == .frame || top.shape?.kind.isContainer == true { depth = 1 }
        for id in selection {
            let ancestry = index.ancestry(of: id)
            let level = ancestry.count - 1
            if level > depth, path.count > level, Array(path.prefix(level)) == Array(ancestry.prefix(level)) { depth = level }
        }
        return path[min(depth, path.count - 1)]
    }

    /// Double-clicking a selected layer: selects its next-level child under the pointer; returns nil when there is none.
    public static func enter(_ id: String, at point: Point, in document: DesignDocument) -> String? {
        let hit = path(at: point, in: document)
        guard let index = hit.firstIndex(of: id), index + 1 < hit.count else { return nil }
        return hit[index + 1]
    }
}
