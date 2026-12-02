# Connector Layers Implementation Plan

> **For agentic workers:** executed natively (superpowers:executing-plans), one commit per task.

**Goal:** A connector layer that joins layers, routes itself, and can be drawn by people and Agents.

**Architecture:** `DesignConnector` holds settings plus derived geometry; `ConnectorSync`, run by `DesignEditor` after layout, resolves ends and routes. The App draws the geometry, and one Core function turns each pointer drag into a document computed from the gesture's start.

**Tech Stack:** Swift 6 (Swift 5 mode), Core Animation, SwiftUI, Node tools, Vitest.

**Spec:** [connectors design](../specs/2026-12-02-connectors-design.md)

## Global Constraints

- Core holds every testable rule, without AppKit. English comments, errors, and docs; UI copy through `L` in four tables.
- Format version 12. Agent parity (ADR 0007). Icon buttons have labels and 16×16 targets.
- No visible cost for documents without connectors (`pnpm bench:native`).

## Review Focus

- A target that contains the other end (frame to its own child): a line is drawn, nothing hangs.
- Coincident ends and zero-size targets: finite points, no NaN.
- Thousands of layers as obstacles: a drag frame stays interactive.
- A connector inside an instance, a group, or an auto layout frame: right place after every edit.
- Undo, redo, and an Agent edit in the middle of a drag: the history stays one step per gesture.

## Tasks

1. **Model and JSON** — `DesignConnector.swift`, `DesignDocument`, `DesignJSON`, `ComponentProperty`. Tests `ConnectorModelTests`: round trip, defaults, every field's bad value, version 11 file, update merging, read-only `route`/`width`/`height`.
2. **Routing** — `ConnectorRouter.swift` (`route(_:) -> [Point]`, pure geometry), `ConnectorPath.swift` (commands, flattening, length, distance, offset, markers, trimming, jumps). Tests `ConnectorRouterTests`, `ConnectorPathTests`.
3. **Sync** — `ConnectorSync.swift`; `DesignEditor`, `DesignLayout`, `ComponentSync`, `LayerClipboard`, `PaintBounds`, `DesignHitTest`. Tests `ConnectorSyncTests`: follow, side change, fixed on resize, attach to a connector, deleted target, group, auto layout, instance, paste, undo, save and reopen.
4. **Editing** — `ConnectorEditing.swift`: drag targets, handles, create, reconnect, bend, label, reset, swap, split; `CanvasInteraction` states. Tests `ConnectorEditingTests`, `CanvasInteractionTests`.
5. **Drawing** — `ConnectorLayer.swift`, renderer, overlay, HTML export. Tests in `ConnectorRendererTests`, `DesignHTMLTests`.
6. **Canvas and panels** — canvas events, context menu, toolbar, properties panel, document section, four string tables. Tests in `CanvasInputTests`, `ConnectorStoreTests`.
7. **Agent tools** — protocol, dispatch, `fudehand-tools.mjs`, `docs/agent-tools.md`, GLOSSARY, `docs/macos.md`, CHANGELOG. Tests listed in agent-tools §6.
8. **Evidence** — full suites, benchmarks against the base commit, light and dark screenshots.
