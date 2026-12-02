# 0016. Entity tables are one layer

Status: accepted (2026-12-02)

## Context

ER diagrams need tables whose field rows can be edited, validated, and (with connectors, #264) connected to. Field rows could be child layers in an auto layout frame, or data inside one layer.

## Decision

An entity table is a layer of type `entity-table` with a `table` object; its field rows are data, not layers. Each row has an id, unique within the table, so a reference to a row is a layer id and a row id. The title is the layer's name. Every row and the title bar share one `rowHeight`, and the layer's height is derived from it by layout, so resizing keeps rows even and collapsing needs no remembered height.

There is no tool per row: Agents send `table.fields` whole through `design_update_node`, as with `effects` and `layoutGuides`, and keep the ids of the rows that stay.

A connector end on a row is a fourth kind of attachment beside smart, fixed, and line (ADR 0017): layer id, row id, and optionally the left or right side. `ConnectorSync` resolves it on every edit like the others, and frees the end when the row is gone.

## Consequences

- Rows cannot be selected, styled, or moved as layers; the canvas edits their cells in place.
- Components override `table.fields` as a whole.
- The file format version becomes 12. Older files open unchanged.
