# Prototype Timers and Clock Hands Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Text layers that count up or down during playback, actions that control them, a trigger for a countdown's end, and layers that turn with a timer.

**Architecture:** The rules are in `PrototypePlayer` beside #269's animation runs (ADR 0018): a `TimerRun` per timer on show, whose value is computed from elapsed time. Texts are substituted where text sequences are; hands are Core Animation rotations built by `LayerAnimationPlayer`.

**Tech Stack:** Swift 6 toolchain (Swift 5 mode), Core Animation, SwiftUI; Node/Vitest for the tools.

**Spec:** [2026-12-02-prototype-timer-design.md](../specs/2026-12-02-prototype-timer-design.md)

## Global Constraints

- Docs, comments, tests, tool copy in English; UI copy through `L(…)` in all four tables.
- Validation only in `DesignJSON`. Playback never writes to the document.
- Text sequences: files and behavior unchanged.
- Format version: 14 → 15 (renumbered if another PR takes 15 first).
- Run Swift with `FUDEHAND_SWIFT_SCRATCH=/private/tmp/fudehand-native-272` and `FUDEHAND_SWIFT_MODULE_CACHE=/private/tmp/fudehand-native-272-modules`.

## Review Focus

- A main component swaps its sequence for a timer while an instance overrides one of them: the instance must never hold both, or its file would not open. One override path covers both.
- Pausing in the transition that brings the frame in, before the clock starts: no negative time.
- A countdown that ends while a transition plays: its end actions run after it, once.
- Resume after the end, start twice, reset while running: no second end event from an old run.
- A hand whose timer is deleted, or that follows a timer in another frame: stays still.

## Task 1: Model, JSON, references (Core)

**Files:** create `FudehandCore/PrototypeTimer.swift`; modify `DesignDocument`, `DesignJSON`, `ComponentProperty`, `ComponentSync`, `ComponentVariants`, `LayerClipboard`, `Prototype.checkDestinations`, `ControlCommands`; tests in new `PrototypeTimerTests.swift` plus one test each in `ComponentSyncTests`, `ComponentVariantsTests`, `LayerClipboardTests`.

**Interfaces (produces):**
- `TextTimer(direction: TimerDirection, from: Double, format: TimerFormat, start: AnimationStart)`: `.up`/`.down`; `mm:ss`/`hh:mm:ss`/`mm:ss.SS`; `from` 0…359999, above 0 for down; `text(at elapsed:) -> String`, `seconds(at elapsed:) -> Double`, `nextChange(after elapsed:) -> Double?`.
- `DesignText.timer: TextTimer?`; `DesignText.playback` (sequence + timer) is the override path `text.sequence`.
- `TimerRotation(timer: String, secondsPerTurn: Double)`; `DesignNode.timerRotation` in `ComponentFields`; `retargeted(_:)`.
- `InteractionAction.timer(TimerAction, targets: [String])`, `TimerAction` raw `start-timer`, `pause-timer`, `resume-timer`, `reset-timer`; `InteractionTrigger.timerEnd(layer:)`, JSON `timer-end`.
- JSON: `text.timer {direction, from, format, start}` (replaced whole; refused together with `text.sequence`), `timerRotation {timer, secondsPerTurn}`.

- [ ] Tests: round trip; every refusal message; 25:00 at 0 s and 0.4 s, 24:59 at 1 s, 00:00 at 1500 s; 01:05:09 `hh:mm:ss`; 01:02.34; 61 min in `mm:ss` is `61:00`; `nextChange`; references follow copies, instances, variant switches, and are dropped on paste elsewhere; instance never holds both.
- [ ] Run, see them fail; implement; run; commit.

## Task 2: Playback rules (Core)

**Files:** `Prototype.swift`, `LayerAnimation.swift` (`TextSequence.playing` takes `texts: [String: String]`); tests in `PrototypeTimerTests.swift`.

**Interfaces (produces):** `TimerRun(timer, elapsed, since, frame)`, `PrototypePlayer.timers: [String: TimerRun]`, `PrototypePlayer.hands(in:) -> [String: TimerHand]`, `TimerHand(run: TimerRun, secondsPerTurn: Double)`, `Effect.timer`.

Rules: every timer of a frame on show exists, hidden or not; one that starts on appear starts when the frame has appeared if its layer is visible, and again from its start value when a toggle shows it; hiding does not stop it. Start restarts from the start value, pause holds, resume continues, reset stops at the start value. A countdown's end stops it and queues `timer-end` interactions once. Leaving the frame, closing its overlay, or cancel drops them.

- [ ] Tests for each rule and Review Focus line; fail; implement; pass; commit.

## Task 3: Hands and window (App)

**Files:** `LayerAnimationPlayer.swift` (`sync(_ runs:, hands:)`, key `fudehand.timer`), `PrototypeWindow.swift`; tests in `PrototypeStageTests.swift`: running, paused, reset, and ended hands' Core Animation values; a click starts and pauses the text.

- [ ] Tests; fail; implement; pass; commit.

## Task 4: Properties panel

**Files:** `InspectorPanel.swift`, four `Localizable.strings`. *Add Timer* beside *Add Text Sequence* (shown when neither is set): Direction, Starts at (s), Format, Starts, Remove. *Follow Timer* section in the Prototype tab: Timer, Seconds per turn, Remove. Timer trigger and actions in the interaction menus when the top-level frame has a timer.

- [ ] Implement; localization and accessibility tests pass; commit.

## Task 5: Agent tools and docs

**Files:** `scripts/fudehand-tools.mjs`, `tests/control-tools.test.ts`, `docs/agent-tools.md`, `docs/macos.md`, `GLOSSARY.md`, `docs/adr/0019-prototype-timers.md`, `CHANGELOG.md`.

- [ ] Failing Vitest test; tool copy; docs; commit.

## Task 6: Verify and deliver

- [ ] `pnpm test:native`, `pnpm check`, `pnpm bench:native` against the base commit; real app in light and dark with a stopwatch, a countdown, and hands; screenshots in `docs/evidence/`; review; PR.
