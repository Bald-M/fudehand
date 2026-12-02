# Connector layers (#264)

Issue: [#264](https://github.com/Bald-M/fudehand/issues/264). Decision record: [ADR 0017](../../adr/0017-connectors-are-routed-by-the-editor.md).

## Intent

ER diagrams, flowcharts, and mind maps need a line that joins two layers and stays joined when they move. Fudehand has no such layer. A **connector** (连接线 / 連接線) is that layer: people draw it on the canvas, Agents state "A connects to B", and the App routes it.

## Goals, non-goals

The acceptance criteria and non-goals of the issue. Layers have no rotation in Fudehand, so "follows rotation" has nothing to act on; the 3D transform effect only changes drawing, and connectors, like selection and hit testing, use the flat rectangle (ADR 0012).

## Anti-goals

- A connector whose path depends on editing history: the same document always gives the same path.
- A file that fails to open because a connector's target is gone.
- Documents without connectors getting slower to edit.

## Approaches

1. **Materialized route (chosen).** The connector stores its settings; after layout, the editor resolves ends and route and writes them onto the layer. Renderer, hit testing, snapshots, playback, HTML export, and the Agent read a finished path.
2. **Route at draw time.** Each reader of the tree would need the whole document and the router; a snapshot of one layer could not draw its connectors.
3. **Image or rectangle layers kept in place by an Agent.** What people do now; nothing follows.

## Model

Layer type `connector`, leaf, no fill, corner radius, effects, or children. `x`, `y`, `width`, `height` are the bounding box of its route and are written by the editor. The line's color and width are the layer's `stroke`. The rest is `connector`:

| Field | Meaning |
|---|---|
| `start`, `end` | `x`, `y` (relative to the connector's own `x`, `y`; derived while attached), `node` (attached layer; absent = free), `anchor {x, y}` 0–1 (fixed; absent = smart), `position` 0–1 (only when `node` is a connector), `side` (free ends only: the direction the line leaves), `marker` `none`/`arrow`/`hollow-arrow`/`circle`/`square`/`diamond`, `markerSize` 1–100 (default 10) |
| `routing` | `straight`, `orthogonal` (default), `curved` |
| `cornerRadius` | Orthogonal corners, default 0 |
| `waypoints` | Points the line passes through, in order, in the connector's coordinates |
| `dash` | Alternating dash and gap lengths; empty = solid |
| `double` | Two parallel lines |
| `labels` | `{text, position 0–1, placement center/left/right, fontSize (default 12), color}` |
| `jump` | `none`/`arc`/`gap`; absent = the document's setting |
| `route` | Read only: the path's points (for `curved`, a cubic Bézier sequence) |

The document gains `connectorStyle` (what a new connector starts with) and `connectorJumps` (default `none`). Format version 13; older files open unchanged.

Node coordinates relative to the connector itself make moving, grouping, reparenting, pasting, and mirroring into instances work without touching the points.

## Rules

- **Attaching.** A connector cannot attach to itself or, through connectors, in a cycle; naming a missing layer is an error for Agents. When a target disappears (deleted, or missing in a file or after a paste) the end becomes free where it was.
- **Smart end.** Leaves the middle of the side that faces the other end: the axis with the larger gap between the two rectangles, horizontal on ties.
- **Fixed end.** Stays at its fraction of the target's rectangle; it leaves through the nearest side.
- **End on a connector.** Stays at its fraction of that connector's length; targets are routed first.
- **Orthogonal.** Without waypoints: the shortest path with the fewest bends, from a 20-point stub at each end, that keeps 10 points away from the layers in the connector's frame (groups expanded; hidden layers, connectors, the targets' own ancestors, and layers overlapping a target excluded); when every way is blocked, the plain elbow. With waypoints: through them in order, elbows between, no avoidance.
- **Tidying.** Routes never hold duplicate points, zero-length segments, or collinear middle points. A finished bend gesture drops waypoints that no longer change the route.
- **Jumps.** Where an orthogonal or straight connector with jumps crosses an earlier one (below it in the document), it draws an arc or leaves a gap.
- **Layout.** A connector in an auto layout frame is not laid out and takes no space.
- **Split.** Inserting a layer into a connector keeps the connector from its start to the layer and adds a second one from the layer to the old end; both keep the style, labels and waypoints go to the half they are on, and connectors attached to it move with their place.
- **Copies.** Copied with its targets, a connector attaches to the copies; a target not copied leaves the end free. Copied alone or with both targets, it keeps its path: where the layers around the copy would reroute it, its bends become waypoints.
- **Instances.** Attachments inside a main component point at the instance's own layers in each instance.

## Gestures

- Hovering or selecting a layer shows four connection points 12 points outside its sides (not on layers under 24 screen points). Dragging from one draws a connector with a fixed start; the **Connector tool** (L) draws from anywhere: smart on a layer, free elsewhere.
- Dropping an end on a layer: within 10 screen points of a side midpoint, or on a side, is fixed; elsewhere inside is smart (free in a frame that holds the other end); on a connector attaches to it; with ⌃ or on nothing, free. Dropping onto nothing is allowed.
- Shift holds a free end to multiples of 45° from the other end. Escape puts everything back.
- A selected connector shows its ends, its waypoints, and a handle at each segment's middle and, on straight and curved lines, quarter points; handles that would overlap on screen are not shown. Dragging a middle adds a bend; on an orthogonal line it moves the segment.
- Right-click: Delete Bend, Add Label, Swap Ends, Reset Line. Double-click adds a label; dragging a label moves it along the line.
- Dropping one moved layer with its center on a connector inserts it into the line (the connector is highlighted while dragging; hold ⌃ to drop without inserting).
- Each gesture is one undo step.

## Agent tools

`design_create_node`/`design_update_node` carry the fields; `design_split_connector` inserts a layer into a connector; `design_set_connector_defaults` sets the document's default style and jumps; `design_get_document` returns them. `canvas_set_view` gains the `connector` tool.
