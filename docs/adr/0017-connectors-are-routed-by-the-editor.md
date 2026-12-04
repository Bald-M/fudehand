# Connectors Are Layers Routed by the Editor

2026-12-02 (#264). Status: **accepted**. The design is in the [connectors spec](../superpowers/specs/2026-12-02-connectors-design.md).

Diagrams need lines that join layers and follow them. Fudehand has a **connector** layer type whose ends attach to layers or to other connectors.

## Decisions

- **The route is materialized on the layer by the editor.** `ConnectorSync` runs in `DesignEditor` after layout, for `perform`, `applyLive`, and `replace`, resolves attached ends, routes, and writes the route and bounding box onto the connector, so drawing, hit testing, snapshots, playback, and HTML export read a finished path. An edit and the rerouting it causes are one undo step and one drag frame.
- **The route is a function of the document.** It never depends on the previous route, so saving and reopening gives the same path. What a person bends is stored as waypoints.
- **Points are relative to the connector's own origin.** Moving, grouping, reparenting, pasting, and mirroring into instances leave them valid. Their place is therefore the points together with that origin: inside an instance the two are one override, `connector`, taken over, reset, and carried to another variant together (#293).
- **Orthogonal routes avoid the layers of the connector's frame, lazily.** Simple elbows are tried first; only when one is blocked does an A* search run, on a grid of the blocking layers alone. Groups and container shapes count as the layers in them. Layers that overlap a target are never obstacles, so a copy pasted over its original keeps its path.
- **Broken attachments free the end** where it was; no file fails to open because of them.
- **The connector's fields share `DesignNode`'s out-of-line storage** with the component fields, so layers that are not connectors do not grow. `ComponentSync.reconcile` already walks the changed subtrees and reports whether any layers were added or removed; documents without connectors are searched for connectors only then.

## Rejected Alternatives

- **Routing at draw time**: every reader of the tree would need the whole document; a snapshot of one layer could not draw its connectors.
- **A separate list of connections on the document** (as annotations are): connectors need stacking order, selection, visibility, locking, copy and paste, and components like any layer.
- **Keeping the previous route while it still fits**: smoother while dragging, but the path would depend on the editing history.

## Consequences

- A connector's `x`, `y`, `width`, and `height` are derived; Agents move its ends instead.
- In a document with connectors, every edit resolves all of them.
