# Interactions Get Triggers, and Playback Time Lives in PrototypePlayer

2026-12-02 (#269). Building on [ADR 0007](0007-prototype-interactions.md), [ADR 0008](0008-layer-animations.md), and [ADR 0009](0009-in-screen-prototype-interactions.md), a prototype can now show what follows an action: a click starts a progress bar and hides its button, and the bar's end goes to the next screen.

## Decisions

- **A layer has a list of interactions, each a trigger and one action.** The triggers are a click, a delay after the layer's frame has appeared, and the end of a layer's animation. Several actions on one click are several click interactions, performed in list order, so there is no second list inside an interaction.
- **The field keeps its name, `interaction`, and holds one object or an array.** One interaction is written as an object, so files and Agent calls with a single click interaction read and write exactly as before, and the override path `interaction` that instances store keeps its meaning. The trigger's fields (`trigger`, `delay`, `layer`) sit beside the action's; a click leaves them out.
- **`animation.start` says whether an animation starts when its layer appears or waits for an interaction**, and the new action `play-animation` plays any visible layer's animation from the start.
- **Time is a rule of `PrototypePlayer`, not of the window.** The player holds which animations run since when (`runs`), what is pending, and a queue of actions. The window passes the time in (`advance`), takes the changes one at a time (`next`), and sets one timer for `nextDue`; the rules are tested without a window or a clock. `LayerAnimationPlayer.sync` makes Core Animation match `runs`; a waiting animation is one that begins far in the future, whose backwards fill shows its starting state.
- **The queue waits for transitions; leaving a frame empties it.** An action due during a transition runs after it instead of being lost. Navigating drops the rest of the list, since the layer holding it is gone; closing an overlay does not, so a dialog's button can close it and go on.
- **Delays and animation ends ignore the visibility of the layer holding them.** A button may hide itself and still hold what happens when the animation it started ends. Clicks still need a visible layer.
- **Text sequences are timed per layer**: from when the frame or overlay has appeared, or from when a toggle last showed the layer or one holding it. They run before scrolling is applied, so laying out again does not undo it.
- **Every place that rewrites layer ids goes through `DesignInteraction.retargeted`** (copy and paste, new instances, instance sync, variant switches), for toggle and play targets and for the awaited layer alike.
- **The project file format moves to version 14.** Older files open unchanged; older builds refuse version 14 with their "newer version" message.

## Rejected Alternatives

- **A new `interactions` field beside `interaction`** — two names for one thing, and stored overrides would need migrating.
- **A list of actions inside each interaction** — a second level of editing in the panel for what a list of interactions already says.
- **Timers in the window per layer** — cancelling and ordering rules would live where they cannot be tested.
- **Cancelling a delay whose layer is hidden** — it would break a button that hides itself.

## Consequences

- Play Animation restarts only the layer's own animation: not those of the layers in it, nor text sequences.
- Two screens that send to each other with no delay take turns, one move per timer tick.
- Scroll, drag, and gesture triggers, variables, conditions, and timelines remain out of scope.
