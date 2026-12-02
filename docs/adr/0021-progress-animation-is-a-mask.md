# The Progress Animation Is a Growing Mask

2026-12-02 (#270). A layer can grow from one edge during prototype playback, for progress bars. It is one more `type` of the layer animation in [ADR 0008](0008-layer-animations.md), so it is validated, copied, synced to component instances, and started the same way.

## Decisions

- **Two ratios and an edge**: `startRatio` and `endRatio` (0–1) and `from`, the edge that stays put, as Slide In has. An end below the start shrinks the layer, which a countdown bar needs; it takes no extra rule.
- **The layer's own size is the full size.** A bar is drawn finished and uncovered during playback. Layout, hit testing, and the document never see a smaller layer.
- **A mask, not a scale or a resize.** Core Animation grows a mask with the layer's corner radius from the starting edge. A scale would squash the corners and the children. The mask's key frames are the start, the end, and the length from which full corners fit, so the size and the corners are linear between them and the layer's easing covers the whole cycle.
- **It stays where it ends** because the mask's own values are the end; the animation only fills backwards, through the delay and the incoming transition. When the layer's size changes during playback (a text sequence re-flowing it), the mask is set up again at the same starting time. At 100 % the mask ends far larger than the layer, so the layer then shows exactly as designed.
- **A background blur changes its own bounds instead**: it is a separate layer that already uses its mask for its shape. Its movement is added to its position, so it follows a layer that scrolls.
- **Text, group, and connector layers refuse it.** Their size follows what they hold or join; a text sequence even changes it during playback. Switching an instance to a variant whose paired layer is of such a type drops a Progress override.
- **The project file format moves to version 18.** Older files open unchanged; older builds refuse version 18 with their "newer version" message.

## Rejected Alternatives

- **Animating the layer's bounds** — stretches images, icons, and ellipses, needs clipping turned on for frames, and misses the effect layers.
- **Rendering a smaller layer every frame** — costs main-thread time every frame (ADR 0008 rejected it for the same reason).

## Consequences

- While it plays, what a layer paints outside its box (drop shadows, overflowing children) is hidden, and a stroke is not drawn along the growing end.
- A background blur on a layer with a 3D transform is turned about the center of the part shown while it grows.
