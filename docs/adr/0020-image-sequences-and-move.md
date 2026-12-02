# Image Sequences Belong to the Image, and Move Is One More Loop

2026-12-02 (#271). Status: **accepted**. It extends [ADR 0008](0008-layer-animations.md).

Status illustrations show that something is in progress with motion inside the picture: a truck's wheels turn while it drives along a route, a sound wave rises and falls while a voice page listens. ADR 0008's loops move a whole layer and cannot do either.

## Decisions

- **`image.sequence` on image layers: `{ items: [{ data, duration }], loop }`**, the counterpart of `text.sequence` (replaced whole by an update). Files hold PNG, JPEG, or SVG items; the first item is the layer's still image, so `image.data` is left out of files that have a sequence, and giving a different one is an error. Everything that draws still (canvas, snapshots, thumbnails, HTML export) reads the still image and needs no change.
- **A GIF is an input, not a stored format.** `DesignJSON`, the one validation for files and Agents, expands a GIF item into PNG frames, full-size with transparency, with the GIF's own durations. The App's *Add Images…*, *Insert Image…*, and *Replace Image…* go through the same function. A GIF given as a plain `image.data` still means its first frame, as before.
- **Limits: 240 items, 20 MB, 64 megapixels.** Bytes bound the project file and fit one Agent request (32 MB of base64). Pixels bound playback: Core Animation holds every frame decoded (4 bytes a pixel, so 256 MB), which file sizes do not bound. Counts and pixels are checked before a frame is decoded. SVG items have no pixels; they are rasterized at the layer's size, reduced when needed to stay within the same total.
- **Core Animation plays it** as a discrete keyframe animation of the image layer's `contents`, with its own key, so it runs beside the layer's one animation. `contentsGravity` scales every frame as the layer's fit says. It is timed as [ADR 0018](0018-interaction-triggers.md) times text sequences: `PrototypePlayer.imageRuns` says what plays since when, and `LayerAnimationPlayer.sync` makes Core Animation match, so overlays and layers shown by a toggle start theirs when they appear.
- **`move` is one more loop type** (`direction`, `distance`, `alternate`), an additive position animation, so it composes with scrolling and layout. Duration is one cycle, as for Pulse: there and back when `alternate`. A one-way move that ends stays where it arrived, because jumping back would undo what it shows; it returns when the frame comes back.
- **Component overrides treat the picture as one property.** The `image.data` path covers the still image and the sequence: overriding them apart would let an instance hold a sequence that does not start with its still image.
- **Agents read each item as `<image N: B bytes>`** and may send that text back at any place in the list, so they can reorder, drop, and retime images without having the files. The text holds for the latest read only. A still image's `<N bytes>` works the same way when the layer becomes a sequence. Reading the bytes themselves stays out, as for `image.data`.
- **The format version moves to 17.** Older files open unchanged; a still image is written as before.

## Rejected Alternatives

- **Storing the GIF and decoding it on playback**: durations and order could not be edited, and images from files would need a second representation.
- **A timer that swaps the image**: main-thread work on every frame, rejected in ADR 0008.
- **A list of animations per layer, with frames as one type**: only frame playback needs to run beside another animation, and it belongs to the picture.

## Consequences

- PNG frames can be larger than the GIF they came from; the 20 MB limit applies to the frames.
- Expanding a GIF or adding files re-encodes the sequence on the main thread, as any image update does.
