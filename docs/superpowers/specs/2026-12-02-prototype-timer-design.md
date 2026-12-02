# Prototype timers and clock hands

Issue: [#272](https://github.com/Bald-M/fudehand/issues/272). Depends on [#269](https://github.com/Bald-M/fudehand/issues/269); implementation starts once it is merged and uses its action list and end trigger.

## Intent

Screens built around time (a stopwatch, a focus timer, a verification-code countdown) must be playable in a prototype, so reviewers experience the states instead of looking at a static number.

## Goals

- A text layer can be a timer: count up or down, start duration, format, start on appear or wait.
- Start, pause, resume, and reset actions, triggered by #269's interactions.
- A countdown stops at 0 and triggers #269's end actions exactly once.
- A layer can turn with a timer (a clock hand), with its own seconds per turn.
- All of the issue's acceptance criteria, including Agent parity, undo, copies, instances, variants, docs, and evidence.

## Non-goals

Counting to a real date, showing the current time, lap lists, background timing, notifications, ring progress (from the issue). A pivot field for hands.

## Anti-goals

- Playback that writes to the document or undo history, or moves anything on the editing canvas or in `design_snapshot`.
- Any change to text sequences or to existing files' behavior.

## Approaches

1. **`text.timer` plus `timerRotation` on layers (chosen).** Fields move, copy, and delete with their layer and use the existing partial-update path, like `interaction`, `animation`, and `text.sequence`.
2. **A document-level list of timers.** Every layer edit would have to keep it consistent; rejected for the reason in ADR 0007 (prototype interactions).
3. **Reuse Spin for hands.** It cannot pause and has its own clock, so it drifts from the number.

## Design (approved 2026-12-02)

- **`text.timer`** — direction (up or down), start duration, format (`mm:ss`, `hh:mm:ss`, `mm:ss.SS`), and whether it starts on appear. It and `text.sequence` both replace the text, so a layer has at most one of them. Editing shows the layer's own text.
- **Actions** — in #269's action list: start (always from the start duration), pause, resume, reset.
- **Clock** — the value comes from elapsed media time minus paused time, never from counting timer ticks. While paused it does not grow.
- **Rounding** — `mm:ss` and `hh:mm:ss` countdowns round up, so 25:00 shows for a full second and 00:00 appears exactly at 0.
- **End** — a countdown reaching 0 stops and triggers #269's end actions once.
- **`timerRotation`** — the timer's layer id and seconds per turn, on any layer; it turns about the layer's center. An off-center hand sits in a frame concentric with the dial.
- **Ids** — the references join the places that already rewrite `toggle-visibility` targets: `ComponentSync`, `LayerClipboard`, `ComponentVariants`.
- **Lifetime** — leaving the frame or closing the window stops timers; returning or replaying starts from the initial state.
- **Format version** — decided when #269 is merged, since other open work may take the next number.

## Left to the builder

Field names inside the timer and rotation objects, limits, tie to #269's player structure, and how the panel lays out its controls.
