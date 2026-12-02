# Diagram Templates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Searchable launch-window templates, plus five diagram templates.

**Architecture:** Search rules and template copy live in FudehandCore; the launch window and the `list_templates` command share them.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, Node tools with Vitest.

**Spec:** docs/superpowers/specs/2026-12-02-diagram-templates-design.md

## Global Constraints

- All UI copy through `L(…)` with entries in all four tables; code, docs, and tool descriptions in English.
- Agent parity (ADR 0007): tool, tests, and the table in `docs/agent-tools.md` change together.

## Review Focus

- A blank or whitespace-only query lists every template (Task 1).
- A person's own template without table entries is found by its file name (Task 1).
- Case, accents, and surrounding spaces are ignored (Task 1).
- A query with no match shows a message, not an empty strip (Task 2, checked in the App).
- A non-string `query` is refused by the protocol (Task 2).

### Task 1: Search rules

**Files:** Create `native/Sources/FudehandCore/TemplateCatalog.swift`; test `native/Tests/FudehandCoreTests/TemplateCatalogTests.swift`; modify the four `Localizable.strings`.

**Interfaces — Produces:** `TemplateCatalog.details: [String: Details]` (`Details.description`, `Details.keywords`, string-table keys), `TemplateCatalog.description(of: String) -> String?` (current language), `TemplateCatalog.matches(_ name: String, query: String) -> Bool`.

- [ ] Failing tests: Chinese and English keywords find Mind Map, Basic Flowchart, and E-commerce ER Model; blank query matches; own templates match by name; every entry is translated
- [ ] Implement, run `pnpm test:native --filter TemplateCatalog`, commit

### Task 2: Launch window and Agent tool

**Files:** `ControlProtocol.swift` (`case listTemplates(query: String?)`), `ControlCommands.swift`, `FudehandStore.swift`, `LaunchView.swift`, `scripts/fudehand-tools.mjs`, `docs/agent-tools.md`, `docs/macos.md`, their tests.

- [ ] Failing tests: protocol decodes `query` and refuses a number; the store filters and returns `description`; the tool forwards `query`
- [ ] Implement, run `pnpm test:native` and `pnpm check`, commit

### Task 3: Design foundations

- [ ] Add the branch colors to `docs/design-foundations.md`, commit

### Task 4: The five templates (after #264, #265, #266 merge)

- [ ] Rebase on `main`; extend `BundledTemplateTests` (expected names, diagram exemptions, branch colors, Mind Map branches curved, without end symbols, one color each, both ends connected) and see it fail
- [ ] Author and save the five templates in the App; tests pass
- [ ] Test that opening a bundled diagram and moving a branch card re-routes its connector, and that the Agent can list and create from each
- [ ] Light and dark screenshots in `docs/evidence/`; `CHANGELOG.md`, `GLOSSARY.md`, the templates README; full gate
