# Shapes Are a Layer Type Drawn From a Built-In Catalog

2026-12-02 (#265). Flowchart symbols, containers, and common shapes could only be imitated with images, which cannot be recolored and hold no editable text. Fudehand now has a **shape layer** and a **shape library** of 48 shapes in three categories.

## Decisions

- **A shape is a layer type of its own.** A shape layer (`type: "shape"`) has `shape: { kind, rotation }` next to the fields other layers have (fill, stroke, effects, …). The document stores the kind, never a path: `ShapeKind.outline(in:)` computes the outline from the layer's size each time it is drawn, so a resized shape keeps its proportions (a stadium stays a stadium). The project file format moves to version 15; versions 1–14 open unchanged.
- **An outline has a filled area and drawn lines.** They differ where a shape has inner lines (a database's lid) or open sides (an annotation's bracket). Effects follow the filled area. Geometry is in `FudehandCore` as `CGPath`, so the canvas, snapshots, HTML export, the panel's thumbnails, and connectors use the same outline.
- **Text is on the shape itself**, optional, and centered both ways in the kind's text area (a header in a container). It is the same `text` object text layers have, without `autoResize` and `sequence`, since the shape decides its box. Italic and underline were missing from `text` and are added for text layers too; stroke dashes (`stroke.dash`) are accepted on shape layers only (a connector has its own `connector.dash`), because the other layers draw their strokes as Core Animation borders, which cannot be dashed.
- **Any shape layer can hold child layers; containers take them by position.** Children move with the shape as a group's do, and shapes never clip or lay them out. Layers drawn, dropped, inserted, or pasted over a container kind go into it, as into a frame. Allowing children on every kind keeps a change of kind from ever making a document invalid.
- **Rotation turns the drawing, not the layer.** The outline and the text turn about the layer's center; the layer's rectangle, its children, the selection box, the handles, snapping, and auto layout stay unrotated, as for 3D transforms (ADR 0012). Clicks follow the rotated shape.
- **The library is a tab of the left sidebar.** A panel stays open while shapes are dragged out one after another; a popover closes at the first drag. Search matches the names in all UI languages at once, so Chinese and English both work.

## Rejected Alternatives

- **A shape property on rectangles**: rectangle fields and effects (corner radius, noise, glass) mean nothing for most shapes, and every reader of a rectangle would have to ask which outline it has.
- **Containers as frames with an outline**: frames bring auto layout, clipping, scrolling, name labels, and the role of prototype screens, none of which a swimlane wants.
- **Storing the path**: it would not adapt to the size, and it opens the way to free path editing, which is out of scope.
- **Rotating the layer itself**: every rectangle-based rule (layout, snapping, resizing, hit testing of children) would need a rotated counterpart.

## Consequences

- Noise, texture, glass, and shader effects stay limited to frames, rectangles, and ellipses.
- Smart connector ends (ADR 0017) meet a shape's outline: `DesignNode.outlinePoint(_:)` gives where the line from the layer's center toward a side last crosses it. Fixed ends stay fractions of the layer's rectangle; those dragged from a connection point start on the outline, so where a rotated shape reaches past its rectangle their fractions lie outside 0–1 (project file format version 20, #299). Such a fraction is kept when the shape is later resized or turned, so the end leaves the outline then, as other fixed ends on a rotated shape do; an end dropped on a rotated shape is still fixed only on its rectangle, and a fixed end leaves toward the nearest side of the rectangle rather than of the turned outline.
