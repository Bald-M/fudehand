# Timers Are Text Fields Computed from Elapsed Time

2026-12-02 (#272). [ADR 0008](0008-layer-animations.md) left real timers out; stopwatches, focus timers, and code-resend countdowns need one that people can start, pause, and reset, and clock hands that keep up with it. This builds on the triggers and the playback clock of [ADR 0018](0018-interaction-triggers.md).

## Decisions

- **`text.timer` on a text layer, `timerRotation` on any layer.** Like `interaction` and `text.sequence`, they move, copy, and delete with their layer and ride the partial-update path (both replaced whole). Validation is in `DesignJSON` only.
- **A text layer has a sequence or a timer, never both.** Both replace its text, so a file or an update with both is refused. In an instance they are one override, `text.sequence`: with two, an instance that overrides its sequence could take a timer from its main component, and its file would no longer open.
- **The value is computed, never counted.** `PrototypePlayer` holds for each timer what it had run before and since when it runs; the window's timer only decides when to draw. A countdown's end is a pending event like an animation's end, so it comes once and waits for transitions. Pausing, resetting, or restarting replaces it.
- **Four actions and a trigger in the existing list**: `start-timer`, `pause-timer`, `resume-timer`, `reset-timer`, and `timer-end`. Toggling one button between start and pause is done with Toggle Visibility on two.
- **Timers exist whether or not their layer is visible**, like delays: a button can show a countdown and start it in either order. Only starting by appearing needs a visible layer.
- **Hands are Core Animation rotations** (`transform.rotation.z`, as Spin) made from the timer's state, replaced only when it changes, so nothing runs per frame. Only the text needs the main thread: once a second, or 60 times a second with hundredths.
- **`timerRotation` is held out of line with the component fields**, so layers without one do not grow.
- **The project file format moves to version 19.** Older files open unchanged; older builds refuse version 19 with their "newer version" message.

## Rejected Alternatives

- **A document-level list of timers** — every layer edit would have to keep it consistent (as ADR 0007 of prototype interactions and ADR 0008 found for links and timelines).
- **Reusing Spin for hands** — it has its own clock and cannot pause, so it would drift from the number.
- **A pivot for hands** — a frame centered on the dial does it without giving layers a rotation origin.

## Consequences

- Counting to a date, the current time, lap lists, background timing, notifications, and ring progress remain out of scope.
