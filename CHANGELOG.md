# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). Pull requests should first record notable changes under
`Unreleased`; they are moved into the matching version on release. Write all entries in English. When an entry
names a menu, panel, or button, use its US English label, e.g. *File menu → Open Recent*. Use the English term
names from [GLOSSARY.md](GLOSSARY.md).

## [Unreleased]

## [0.0.7] - 2026-12-05

### Summary

A release on top of v0.0.6, mostly fixes. Instances keep their overrides, ids, and links through more edits to the main component, and interactions, connectors, and timer rotations follow copies and resets. Connectors route around the layers in containers, attach to steps inside swimlanes, and start on the outline of rotated shapes. Prototype playback clicks where re-flowed layers are drawn, and *Progress* animations keep glass and background blur inside the part shown. *Find* (⌘F) also matches connector labels. The *Prototype* tab draws interaction lines on the canvas that you can drag to add, change, or remove *Navigate to* and *Open Overlay* interactions, and the window toolbar now spans the whole window with the inspector below it. *Export as HTML…* keeps layer effects as CSS, the chat panel's default DeepSeek model is now `deepseek-flash`, and a goal set with `/goal` no longer ends early on an empty model reply. Project files are now format version 20; older files still open, and earlier versions of Fudehand cannot open files saved by this one.

### Added

- *Edit → Find* (⌘F) and `design_find_nodes` also find connectors by the text of their labels (#301).
- Interaction lines: while the inspector shows its *Prototype* tab, the canvas draws a line from each layer to the frame its *Navigate to* or *Open Overlay* interaction goes to, with the selection's lines standing out and a mark where the frame was deleted. Dragging the selected layer's handle to a frame adds an interaction; dragging a line's arrowhead to another frame changes it, and to empty canvas removes it (#327).
- *File → Export as HTML…* and `design_export_html` now export layer effects as CSS: drop and inner shadows become `box-shadow` (`text-shadow` on text, `filter: drop-shadow()` on icons and shapes), *Layer Blur* and *Background Blur* become `filter: blur()` and `backdrop-filter: blur()` at the same Gaussian blur as the canvas, *Glass* becomes `backdrop-filter: saturate() blur()` with its tint as a background layer and its highlight as an inset shadow, *3D Transform* becomes `transform: rotateX() rotateY() translateZ()`, and a frame's *Perspective* becomes `perspective` and `perspective-origin`. *Noise*, *Texture*, *Shader*, and the shadows and blurs CSS cannot draw on text, icons, and shapes are named with their parameters in an HTML comment before the element; hidden effects are left out (#225).

### Changed

- The window toolbar now spans the whole window, and the inspector sits below it, its top edge level with the canvas (#328).

### Fixed

- A connector drawn from a connection point of a rotated shape starts on the shape's outline where the shape reaches past its rectangle, instead of inside the shape, and the connection point sits outside the outline there and stays shown while the pointer moves out to it; making such a shape's smart end *Fixed* keeps it on the outline. The project file format moves to version 20; earlier versions of Fudehand cannot open files saved by this one (#299).
- A *Progress* animation on an ellipse with a glass effect, or on an icon with a background blur, keeps the glass or the blur to the part of the layer shown instead of letting it cover the whole layer (#318).
- An image sequence that mixes bitmaps and SVG images now stays within its pixel limit while playing: the SVG images share what the bitmaps leave instead of an even part of the whole limit (#297).
- A *Progress* animation on a shape with a background blur, rotated or not, keeps the blur to the part of the shape shown instead of letting it spill past the edge or shift aside, and the blur covers the whole shape again when it ends at 100% (#296).
- Creating a document, using a template, going back to the current file, or closing the editor window while a large file is still being read no longer ends with that file replacing your choice or opening the editor window again (#286).
- Orthogonal connectors go around the layers in container shapes such as swimlanes, both inside a container and across containers, and no longer go around a whole container (#292).
- In the prototype window, clicks, hover, scrolling, and the position of overlays now follow the layout on screen when a timer or text sequence re-flows an auto layout frame; they used the document's own layout, so buttons moved by the text could not be clicked where they were drawn (#285).
- Duplicating or pasting layers together with their main component keeps the interactions, timer rotations, and connectors that point at it: they follow the copy and its layers (#288).
- Moving a layer to another parent inside a main component keeps the matching layer of every instance, with its id, overrides, and annotations, instead of replacing it with a new one (#289).
- Removing a stroke or auto layout from a main component and adding it again no longer leaves its instances with overrides that have no effect: removing it also clears the overrides of its fields (#290).
- A connector end dropped on a layer in a swimlane or other container shape inside a frame, as in the *Sequence Flow* template, attaches to that layer instead of the whole container, and hovering the layer shows its own connection points (#291).
- Dropping a layer on a connector no longer inserts it into a connector inside a locked frame or group (#294).
- A connector moved inside an instance no longer springs back on the next edit or after reopening, and one that was moved or bent keeps its bends and free ends when the instance switches variants. Moving or bending a connector inside an instance overrides the connector as a whole (so it then keeps its routing, markers, and labels too), never its position or size apart, and *Reset Override* puts it back where the main component has it (#293).
- Duplicating several variants together, or variants with other layers, points the interactions, timer rotations, and connectors of each new variant at the copies of the layers duplicated with it instead of the originals (#309).
- Resetting the interaction, connector, or timer rotation of a layer inside an instance points it at the instance's own layers instead of the main component's, and it follows the main component again (#287).
- A layer with both a drop shadow and a layer blur keeps the blurred edge of its shadow: the canvas measured how far the layer paints by the larger of the two instead of adding the blur to the shadow, so a canvas bitmap could cut off the shadow's blur and a layer whose shadow was still in view could be left out (#295).
- A main component cut and then pasted into a selected component set keeps its id, so its instances stay linked to the new variant instead of becoming ordinary layers when the file is opened again (#300).
- Opening a document again after the canvas ran out of its pixel budget for bitmaps no longer composites its glass and blur effects live at once: its layers wait for their bitmaps again and show without effects until then (#298).
- Chat panel with DeepSeek: the default model is now `deepseek-flash`. The previous default, `deepseek-chat`, was discontinued by DeepSeek on 2026-07-24 and is not in its model list, so the context ring had no context window for it (#169).
- Chat panel goal mode (`/goal`): a reply from the model with no text and no tool calls no longer ends the goal before it is done; the Agent is told to go on, as after a progress note (#332).

## [0.0.6] - 2026-12-02

### Summary

Reuse a design with components, instances, and variants, and draw diagrams: connectors, a library of 48 shapes, entity tables with Crow's Foot relations, *Export SQL…* for four databases, and five diagram templates. Prototypes gain delayed and animation-end triggers, several interactions per layer, *Play Animation*, progress and move animations, image sequences, and timers. *Find* (⌘F) goes from match to match on the canvas, and project files show the Fudehand icon in Finder. Large designs, and designs with many glass layers, open, pan, and select without long freezes. Project files are now format version 19; older files still open, and earlier versions of Fudehand cannot open files saved by this one.

### Added

- Components: *Edit → Create Component* (⌥⌘K) makes a layer a main component, the bottom toolbar's *Insert Component* places instances of it anywhere in the document, and editing the main component changes every instance in the same undo step. An instance keeps its own overrides (text, colors, visibility, size, and more), which *Reset Override* and *Reset All Overrides* take back, and *Detach Instance* (⌥⌘B) turns it into ordinary layers. *Edit → Combine as Variants* puts main components into a component set whose variants differ in variant properties; an instance switches variants in the properties panel and keeps the overrides that still apply. Agents use `design_create_component`, `design_create_instance`, `design_list_components`, `design_reset_overrides`, `design_detach_instance`, `design_combine_as_variants`, `design_set_variant_properties`, `design_set_variant`, `design_add_variant`, and `design_switch_variant` (project file format versions 10 and 11, #256).
- *Edit → Find* (⌘F) opens a find bar that finds layers by their text or name, ignoring case and accents, and shows the number of matches. Return or ⌘G and ⇧Return or ⇧⌘G step through the matches, selecting each layer and bringing it into view. Agents use `design_find_nodes` (#257).
- *Progress* animation for prototypes: grows a frame, rectangle, ellipse, image, icon, shape, or entity table from its left, right, top, or bottom edge between a *Start* and an *End* percentage, keeping its corners, and stays where it ends — for progress bars such as a download or the steps of an onboarding flow. Agents set it with `animation` (`type` `progress`, `from`, `startRatio`, `endRatio`). Project files are now format version 18; older files still open (#270).
- Diagram templates: *Mind Map*, *Concept Map*, *Basic Flowchart*, *Sequence Flow*, and *E-commerce ER Model* in the launch window, built from connectors, shapes, and entity tables. The Templates section gains a search field that matches names, descriptions, and keywords in every UI language, and shows each template's description as a tooltip; Agents pass `query` to `app_list_templates`, which returns `description` (#268).
- Text layers can be timers that count up or down during prototype playback (*Inspector → Design → Text → Add Timer*), controlled by the new *Start Timer*, *Pause Timer*, *Resume Timer*, and *Reset Timer* actions and the *Timer ends* trigger, and any layer can turn with one like a clock hand (*Inspector → Prototype → Timer Rotation → Follow Timer*). The project file format moves to version 19 (#272).
- Shapes: the left sidebar gains a *Shapes* tab with 48 flowchart symbols, containers, and basic shapes, searched in English or Chinese and dragged (or clicked) onto the canvas. A shape layer keeps its outline right at any size and has a fill, a solid or dashed stroke, a rotation, and centered text; layers put into a container move with it. Text gains *Italic* and *Underline*. Agents use `type: "shape"` and the new `design_list_shapes`, and `canvas_set_view` gains `sidebarTab` (project file format version 15, #265).
- Prototype interactions can be triggered by a click, after a delay, or when a layer's animation ends, a layer can have several, and the new *Play Animation* action plays layers' animations from the start. An animation can wait for an interaction to start it (*Inspector → Prototype → Animation → Starts*). The project file format moves to version 14 (#269).
- Connectors: a new layer that joins two layers with a line and is rerouted as they move. Drag from a connection point beside a hovered or selected layer, or use the *Connector* tool (L). Ends are smart, fixed, free, or attached to another connector; the line runs straight, orthogonal (around the other layers of its frame), or curved, with bends, rounded corners, dashes, double lines, end markers, labels, and line jumps, set in the properties panel. Dropping a layer on a connector inserts it into the line. Saved in the project file (format version 13). Agents use `design_create_node` and `design_update_node`, `design_split_connector`, and `design_set_connector_defaults` (#264).
- Entity tables for ER diagrams: the bottom toolbar's *Insert Entity Table* offers four presets of a new layer with a title bar and field rows (key, name, data type). Double-click a cell to edit it, move with Tab and Return, insert and delete rows, collapse the table, and set its columns, row height, and colors in the properties panel; Agents use `design_create_node` and `design_update_node` with `table`. The format version becomes 12 (#266).
- Relations between entity tables: a connector end can join a field row and stays with it as the table moves, is resized, or changes its rows; connectors between two entity tables start as one-to-many, and either end can show any of the six Crow's Foot cardinalities. Agents set `connector.start.field` and the `er-*` markers. The format version becomes 16 (#266).
- *File → Export SQL…* writes the selected entity tables (or all in the document) as CREATE TABLE statements with primary and foreign keys for MySQL, PostgreSQL, SQL Server, or Oracle, to copy or save as a file. Data types are mapped to the database and never copied as written, and names are quoted and escaped. Agents use the new `design_export_sql` tool (#267).
- GitHub Actions runs the Node checks, the Swift tests, and the release build and packaging on every pull request and push to `main`, and a pushed `vX.Y.Z` tag builds `Fudehand-X.Y.Z.dmg` into a draft GitHub Release.
- Image sequences and a *Move* animation for prototypes. An image layer's *Add Images…* (or *Insert Image…* / *Replace Image…* with an animated GIF) gives it a list of images, each with its own duration, that play in turn when its frame appears, looping or stopping on the last one; a GIF keeps its frame durations and transparency. The canvas and snapshots show the first image. *Move* is a loop that shifts a layer left, right, up, or down by a distance, back and forth or one way, and plays together with an image sequence. Agents set `image.sequence` (from local file paths) and the `move` animation with `design_create_node` and `design_update_node`. Project files are now format version 17; older files still open (#271).

### Changed

- Entering the editor from the launch window no longer holds the main thread in one go: opening a small document drops from about 0.4 s to about 0.2 s, a 16,000-layer one from about 0.7 s to about 0.5 s, and the longest freeze from about 0.5 s to about 0.2 s (#252).
- Large project files open faster and hold the main thread for less of the time: the file is read and checked off the main thread, the text a layout needs is measured in parallel and kept for documents with tens of thousands of texts, and an SVG image placed many times is parsed once and drawn once per size, also after a zoom. A design of more than 6,000 layers is built onto the canvas a part at a time, nearest the view first, so the editor shows at once and the rest fill in without freezing the App. On a 16,000-layer phone design, opening from the launch window drops from about 1.4 s before these changes to about 0.7 s, and the longest freeze from about 2.2 s to about 0.5 s, the time it takes to open the editor window for any document; `pnpm bench:native` now measures opening (#248).

### Fixed

- Panning a design with many glass layers or blurs stays smooth: while the view moves, top-level layers with effects show as bitmaps drawn beforehand, and layers out of view are not composited. `pnpm bench:native` now measures the GPU time per pan frame (#241).
- Opening or zooming a large design no longer freezes the App for seconds while those bitmaps are drawn: they are rendered off the main thread, pause during input, and stay within a memory limit (#243).
- Selecting and hovering layers in a design with many glass layers no longer lag when zoomed out: the bitmaps also stand in at rest. Glows and glass spread slightly wider in a bitmap than in the live layer (#245).
- Animations and text sequences play in prototype overlays and in layers that *Toggle Visibility* shows (#269).
- Rebuilding Fudehand while it is running no longer overwrites the signed App in place, which could cause macOS to terminate it unexpectedly (#262).
- Project files (`.fudehand`) show the Fudehand document icon in Finder instead of a blank page with their JSON text as the thumbnail, so they are easy to tell apart and double-click open in Fudehand (#254).
- Opening a large design with many glass layers and layer blurs no longer keeps the system busy for half a minute or freezes the App for seconds at a time: until a top-level layer's canvas bitmap is drawn, the layer shows without its effects (#247).

## [0.0.5] - 2026-11-21

### Summary

Every App feature now has an Agent tool, including the launch window and templates, the prototype window, the chat panel's conversations, the canvas view, and settings. The properties panel is redesigned, with *Design*, *Prototype*, and *Chat* tabs and a *Selection Colors* section. Layers gain effects: shadows, blurs, noise, texture, glass, built-in shaders, and 3D transforms. The canvas adds copy, cut, paste, and duplicate, annotations, version snapshots, and layout guides; the launch window offers starter templates; and *Export as HTML…* hands a design to an agent as a reference web page. The disk image includes the MCP server and the chat panel's Agent harness, closing the editor returns to the launch window, and edits stay responsive in large documents. Project files are now format version 9; older files still open.

### Added

- `pnpm package:native` builds `dist/Fudehand-<version>.dmg`, an App that does not depend on the source checkout (#236).
- Selection colors: the properties panel gains a *Selection Colors* section listing every color the selected layers and all their child layers use — fills, strokes, text colors, and icon colors — merged and ordered by how often each is used, with a *+N* tile that shows the rest. Changing a color replaces it everywhere in the selection as one undo step. Agents read and replace them with `design_list_colors` and `design_replace_color` (#191).
- Starter templates: the launch window's Templates section now offers *Mobile App*, *Web Page*, and *Dashboard*, each with a *Design system* frame showing the shared [design foundations](docs/design-foundations.md) (colors, Avenir Next type scale, spacing scale, corner radii) that all three follow. Template names show in the UI language, and `app_list_templates` returns that title next to the name (#22).
- Agents can use the launch window: `app_show_launch_window` brings it to the front, `app_list_recents` lists the recent files (marking those deleted or moved), `app_open_recent`, `app_remove_recent`, and `app_clear_recents` open, remove, and clear them, and `app_list_templates` and `app_new_document_from_template` create an untitled document from a template. Like `design_new_document`, opening a recent file or creating from a template refuses to drop unsaved changes unless `discard` is true, and none of these tools shows a dialog (#179).
- Agent tools for the chat panel's conversations: `chat_list_conversations` and `chat_get_conversation` read the conversations and their messages, tool calls, and question cards; `chat_open_conversation`, `chat_new_conversation`, `chat_close_conversation`, `chat_delete_conversation`, and `chat_clear_conversation` manage them; `chat_send_message` (with context tags and plan or goal mode), `chat_set_mode`, `chat_run_plan`, `chat_stop_reply`, `chat_regenerate_reply`, `chat_edit_last_message`, `chat_answer_question`, and `chat_compact_conversation` act on a reply as the panel does. An external Agent connected over MCP can now use the App's conversations; the Agent inside a conversation cannot stop, delete, or reconfigure that conversation (#181).
- Settings tools for Agents (#180): `settings_get_interface` / `settings_update_interface` read and change the UI language and appearance; `settings_get_models`, `settings_update_model_provider`, and `settings_list_models` read and change each model provider's base URL and model, choose the provider in use, and fetch the model list (which also tests the connection); `settings_set_api_key` / `settings_delete_api_key` save or delete a key in the Keychain; `settings_get_connectors` / `settings_set_connector` read, connect, and disconnect the MCP connectors and report the command run or file changed. They write the same storage as the menus, *Model Settings…*, and *MCP Connectors…*, return the previous values, and never return a key: reads show only whether one is saved and its masked hint, and the chat panel shows a key set through a tool as `***`.
- Version snapshots: *Canvas → Save Version Snapshot* (⌥⌘S) or *Save Version Snapshot* in a frame's properties saves the selected frame as it looks now into a read-only image beside it, with the time and an optional note, as one undoable step. A frame's properties list its snapshots; a snapshot's properties show its frame, time, and note, and *Overlay on Frame* lays it over the frame at 50% opacity (the opacity slider adjusts it) while *Place Beside Frame* puts it back. Snapshots are image layers saved in the project file and deleted like any other layer. Agents get `design_save_version_snapshot` and `design_list_version_snapshots`. Project files are now format version 6; older files still open (#20).
- Annotations: the *Annotate* tool (C) in the bottom canvas toolbar pins a plain-text note to a point inside a layer. Its marker opens a thread where you reply, edit, and delete; annotations follow their layer, are deleted with it, share the undo history, and are saved in the project file (format version 7). Agents read and write them with `design_list_annotations`, `design_add_annotation`, `design_update_annotation`, and `design_delete_annotation` (#19).
- Layout guides: a frame can show a *Grid*, *Columns*, or *Rows* over its content on the canvas, each with its own color and a show/hide toggle, added and edited in the new *Layout Guides* section of the properties panel. Columns and rows stretch between margins or keep a fixed width at the start, center, or end, with a gutter between them. Layers moved or resized inside the frame snap to the edges of its visible columns and rows, and resize handles now snap like moving does (hold ⌃ to turn it off). Guides never show in snapshots, thumbnails, or prototype playback. Agents read and set `layoutGuides` through `design_get_node`, `design_create_node`, and `design_update_node`. Project files are now format version 8; older files open unchanged (#192).
- *File → Export as HTML…* (⇧⌘E, also in the layers panel's context menu) writes the selected layer as a reference web page, `index.html` with its images and icons under `assets/`, into an empty folder, so an agent can implement the design in front-end code. Auto layout becomes flexbox, icons keep their color through a CSS mask, and each element carries its layer id. Agents use the new `design_export_html` tool, and the README describes the prototype-to-code workflow (#202).
- Effects: layers other than groups gain an *Effects* section in the properties panel. Its `+` menu adds a *Drop Shadow* or *Inner Shadow* (color, X/Y offset, blur, spread), a *Layer Blur*, or a *Background Blur*, which blurs the layers under it in the same parent. Effects stack in list order, can be hidden, removed, and reordered (*Move Up* / *Move Down* in a row's context menu), and draw alike on the canvas, in snapshots, and in prototype playback. Agents read and set `effects` through `design_get_node`, `design_create_node`, and `design_update_node`. Project files are now format version 9; older files open unchanged (#190).
- *Noise* effect: frames, rectangles, and ellipses can add *Noise* from the *Effects* `+` menu, fixed grain drawn over the fill and under the child layers, with a color, grain size, density, and seed. The same seed gives the same grains on the canvas, in snapshots, and in prototype playback. Agents set it as `{"type": "noise"}` in `effects` (#193).
- *Texture* effect: frames, rectangles, and ellipses can add *Texture* from the *Effects* `+` menu, which asks for a PNG, JPEG, or SVG and repeats it over the layer from its top-left corner, above the fill and under the child layers, with a tile size, opacity, and blend mode (*Normal*, *Multiply*, *Screen*, *Overlay*, *Soft Light*). Agents set it in `effects` with `image.path` or `image.data` (#193).
- *Glass* effect: frames, rectangles, and ellipses can add *Glass* from the *Effects* `+` menu, frosted glass in one effect: it blurs and saturates the layers under it in the same parent, then draws a *Tint* and a *Highlight* along the inside of its top edge. A layer has at most one, and not together with a *Background Blur*. Agents set it in `effects` (#193).
- *Shader* effect: frames, rectangles, and ellipses can add *Shader* from the *Effects* `+` menu, one of Fudehand's built-in shaders (*Waves*, *Mesh Gradient*, *Halftone*) drawn over the fill and under the child layers, with its own parameters, an opacity, and a blend mode. Shaders are static and run on the GPU once per change; there is no way to supply shader code. Agents list them with `design_list_shaders` and set them in `effects` (#193).
- *3D Transform* and *Perspective* effects (Beta): any layer but a group can be turned in 3D (X and Y rotation, Z depth), and a frame's *Perspective* (distance and origin) sets how its children are seen, as in CSS. They are visual only: layout, selection, and hit testing still use the unturned rectangle. Prototype animations such as *Scale In* and *Spin* play on top of the turn. Agents set them in `effects` (#193).
- Copy, cut, and paste layers: with the canvas focused, *Edit → Copy* (⌘C), *Cut* (⌘X), and *Paste* (⌘V) act on the selected layers, and the new *Edit → Duplicate* (⌘D) places a copy above each one; the layers panel's context menu offers the same four. Pasted layers get new ids and keep their child layers, images, effects, and prototype settings, and can be pasted into another open document. Pasting into a selected frame puts the layers inside it; otherwise they go back into their original parent, offset by 10 pt each time, or to the viewport center when that place is out of view. Each paste, cut, and duplicate is one undo step. Agents use `design_copy_nodes` (with `cut`), `design_paste`, and `design_duplicate_nodes` (#226).
- Agent tools for the prototype window: `prototype_play` opens it and plays from the selected top-level frame or a given one, `prototype_get_playback` reports whether it is open and which frame is on show, and `prototype_close` closes it (#178).
- Agent tools for the canvas view and editor panels: `canvas_set_view` chooses the canvas tool, shows or hides the inspector and switches its tab, and expands or collapses layers in the layers panel, and `design_get_state` reports these under `view`; `canvas_focus_node` takes `ids` to zoom to several layers, like *Zoom to Selection* (#177).

### Changed

- Closing the editor window returns to the launch window, where you can create a document, reopen a recent file, or choose a template. Unsaved changes are confirmed first. Agents can close the editor with `app_close_editor_window` (#235).
- Edits stay fast in large documents: an edit lays out only the top-level layers it changed, the canvas skips layers whose children did not change, and the layers panel, the window title, and the toolbar update only when what they show changes. On a 5,100-layer document, nudging 50 layers with an arrow key drops from about 65 ms to under 3 ms, and undo, redo, and releasing a drag from about 25 ms to under 3 ms; `pnpm bench:native` now measures them (#228).
- The properties panel is redesigned: the inspector has *Design*, *Prototype*, and *Chat* tabs, and the prototype settings (interaction, states, scrolling, animation) move to the *Prototype* tab. The *Design* tab opens with a layer header (type, name, show/hide), puts X/Y and W/H in rows with a sizing chip (*Fixed*, *Hug*, *Fill*) inside W and H, sets auto layout alignment with a 3×3 grid plus *Space between* and *Stretch*, shows fills and strokes as swatch, hex, and opacity, and folds an empty fill or stroke into a row with `+`. Dragging the opacity icon changes the opacity (#189).
- Changing a conversation's model settings or API key while its reply is running no longer stops the reply: the reply finishes, and the change applies from the next message.
- Chat panel: *Model settings* shows each provider's icon (DeepSeek, Claude, ChatGPT) with its API key status as a dot on the icon's corner, as in the *MCP Connectors* window (#200).

### Fixed

- The App installed from a disk image can connect Claude Code, Codex, and DeepSeek Harness: it carries its MCP server and the chat panel's Agent harness, copies them to `~/Library/Application Support/fudehand/tools`, and finds Node.js and the agents' commands when opened from Finder. *MCP Connectors* explains a missing or too old Node.js, and *Update* points a registration made elsewhere at this App (#236).
- The *Appearance* setting (System, Light, Dark) now also applies to open and save panels (*File → Open…*, *Save As…*, *Insert Image…*, font import) and alerts, which used to follow the system appearance (#216).
- Selecting many layers, ⌘A, and nudging no longer stall the properties panel: it looks the selected layers up in the shared layer index instead of searching the whole tree for each one (#227).
- Launching no longer restores windows from the last session, such as an empty prototype window or the editor window on another desktop Space: the launch window, or the editor window when a file opens Fudehand, now appears on the current Space (#229).

## [0.0.4] - 2026-11-20

### Summary

This is the first release under the name Fudehand; see the breaking rename under *Changed* for what to move by hand. Designs become clickable prototypes: layers navigate between frames with transitions, frames scroll, layers react to hover and press, overlays open and close, and layers animate, all played in a prototype window. The canvas gains icon layers with four built-in icon libraries and an icon picker, SVG images, and a font menu with font import. The chat panel keeps each document's conversations, can ask you a question with options, shows its context use, compacts long conversations, predicts your next message, and adds slash commands with plan and goal modes. Agents get a style library and design principles. Selection is faster in large documents, and the canvas works with VoiceOver and Reduce Motion.

### Added

- Prototype interactions: a layer can have an *On click* interaction that goes to another top-level frame (*Navigate to*) or back to the previous one (*Back*), with a *Transition* (*None*, *Dissolve*, *Push Left* / *Right* / *Up* / *Down*, or *Bottom Sheet*), duration, and easing; *Back* plays the transition it came with in reverse. Interactions are added in the new Prototype section of the properties panel and share the undo history. *Canvas → Play Prototype* (⌥⌘↩) or the ▶ toolbar button opens a prototype window that starts from the selected layer's frame (or the first frame), plays at the frame's real size, and follows edits; Esc or ⌘W closes it. Agents set `interaction` through `design_create_node` / `design_update_node`. Project files are now format version 2; older files still open (#149).
- Chat panel: when a request is ambiguous or missing key information, the AI can pause and ask you a question with two to four options, the first marked as recommended. Pick an option, type your own answer, or choose *Skip, let AI decide*; the card then folds into the question and answer and the AI carries on. While it waits it runs no tools, the panel shows *Waiting for your answer*, and an unanswered question is saved with the conversation (#106).
- An icon picker: the *Insert Icon* button on the bottom canvas toolbar opens a popover that switches between SF Symbols, Material Symbols (with an *Outlined* / *Rounded* / *Sharp* style menu), WeUI, and Lucide, searches by keyword, and shows the icons in a grid. Clicking an icon inserts a 24 × 24 icon layer and selects it; *Replace Icon…* in the properties panel opens the same picker to swap the icon of the selected icon layer, keeping its position, size, and color; a layer still named after the old icon takes the new icon's name, and the picker opens scrolled to the current icon. With an empty search, SF Symbols lists localized variants (such as `0.circle.ar`) after the base names (#156).
- A style library for the Agent: when you name a style or ask for a design like a known product (for example Linear, Stripe, or Notion), the Agent reads that style's colors, fonts, type scale, spacing, and corner radius before building, and says so when the library has none. Ten styles are included, adapted from VoltAgent/awesome-design-md with macOS fonts; they are third-party analyses, not official brand systems. Both the chat panel and the MCP server get the new `style_list` and `style_read` tools.
- Icon layers with four built-in icon libraries: SF Symbols (`sf`, drawn by the system), Material Symbols in three styles (`material-outlined`, `material-rounded`, `material-sharp`, with `.fill` variants), WeUI (`weui`), and Lucide (`lucide`). An icon layer stores only `library/name` and a color, is drawn sharp at any zoom, and shows a placeholder when this Mac does not have the icon. The layers panel lists icon layers, and the properties panel shows the icon name and changes its color. Agents search with `design_search_icons` and create icon layers through `design_create_node`; an unknown icon name is an error that lists similar names, and the design guidance tells Agents to use real icons from the library of the prototype's platform. Project files are now format version 5; older files still open (#155).
- Prototype animation: any layer can have an *Animation* — an entrance (*Fade In*, *Slide In*, *Scale In*) or a loop (*Spin*, *Pulse*, *Shimmer*) with a duration, delay, easing, and repeat count — and a text layer can have a *Text Sequence* that shows a list of texts in turn, such as a countdown. They play in the prototype window when the layer's frame appears, and *Preview* in the properties panel plays them without the prototype; the canvas and snapshots stay still. Agents set `animation` and `text.sequence` through `design_create_node` / `design_update_node`. Project files are now format version 3; older files still open (#151).
- Prototypes now work within a screen: a frame can scroll vertically or horizontally in the prototype window, with layers fixed in place above the content; layers can have *While hovered* and *While pressed* looks; *Open Overlay* shows a frame over the current one (center, bottom, or below the clicked layer, with an optional background and click-outside-to-close) and *Close Overlay* closes it; *Toggle Visibility* shows and hides layers for tabs, switches, and checkboxes. All of it is set in the Prototype section of the properties panel or by Agents through `design_create_node` / `design_update_node`. Project files are now format version 4; older files open unchanged (#150).

- A *Font* menu in the text section of the properties panel, listing *System Default*, the installed font families, and those in the font library; a family the Mac does not have is shown as missing. *Import Font…* adds `.ttf`, `.otf`, and `.ttc` files to the font library, which only Fudehand uses. Agents get `design_list_fonts` and `design_import_font`.
- Next-message prediction in the chat panel: after a reply ends, the empty input shows the message you are likely to send next as its placeholder, and Tab puts it in the input to edit or send. The prediction is a separate short model request that is kept out of the conversation.
- Slash commands in the chat panel: typing `/` at the start of the input opens a command menu that narrows as you type and is driven by the arrow keys, Return, Esc, or the mouse. `/plan` switches the conversation to plan mode, where the Agent can only read the design document and replies with a plan that *Run Plan* carries out; `/goal` switches to goal mode, where the Agent keeps working on the goal until it reports it done or is stopped; `/new` starts a conversation, `/clear` empties the current one, `/compact` compacts it, and `/model` lists the models to switch to. A tag above the input shows the mode and leaves it. An unknown command is reported under the input and is not sent to the model.
- Chat panel: a context ring in the input shows how much of the model's context window the conversation takes up, with the numbers on hover; it turns orange and then red near the limit and follows the selected model. The window comes from the provider's model list, so use *Reload Model List* once to fill it in (#104).
- Image layers accept SVG as well as PNG and JPEG, for brand icons and other vector art. *Canvas → Insert Image…*, the inspector's replace-image button, and the Agent's `image.path` / `image.data` take `.svg`; the SVG source is saved in the project file unchanged and redrawn sharp as you zoom in. A new SVG layer starts at the size the SVG declares (#148).
- Chat panel: the `/compact` slash command replaces the earlier messages the model sees with a summary, so a long conversation can continue; the messages stay in the panel, under a *Context compacted* row that shows the summary (#104).

### Changed

- The Agent's design guidance gains design principles (content, hierarchy and rhythm, type and color, tropes to avoid, simplicity, contrast and tap-target size) and a self-review checklist to go through after building a screen, adapted from the community-reconstructed Claude Design system prompt in Trystan-SA/claude-design-system-prompt (MIT). The chat panel gets all of it; MCP clients that cut a server's instructions off at about 2,048 characters, such as Claude Code, still get the earlier process and quality floor whole, since those come first.
- Conversations now belong to the design document they were held about. Opening a project file restores its conversation tabs, with their messages and each conversation's model, and no other document's conversations are shown; an untitled document keeps its conversations until it is replaced or the App quits, and takes them along on its first save. Conversations saved by earlier versions are not attached to any document and no longer appear in *Conversation history*.
- **Breaking:** the product is renamed from ui-atlas to Fudehand. The App is now `Fudehand.app` (bundle identifier `local.fudehand.native`), project files use the `.fudehand` extension, the MCP server is registered as `fudehand`, the control channel and saved conversations live under `~/Library/Application Support/fudehand`, and the `UI_ATLAS_*` environment variables are now `FUDEHAND_*`. Nothing is migrated: rename existing `.uiatlas` files to `.fudehand` to open them, reconnect Agents in *MCP Connectors…*, and enter API keys again in *Model settings*. Earlier entries below keep the old name.
- The app icon is now an ink-wash painting: mountains receding in three ink tones under a red sun.
- *MCP Connectors…* shows each Agent's icon (Claude, Codex, the DeepSeek whale) beside its name, with the status dot as a badge on the icon; an Agent whose CLI is not installed has a dimmed, gray icon (#153).
- Selecting a layer is faster, most noticeably in large documents: the properties panel keeps its controls when the selection moves to another layer instead of rebuilding them, and only the layer rows on screen and the inspector redraw. On a 5,100-layer document a selection now settles in about 10 ms instead of about 40 ms. `pnpm bench:native` also measures it.
- Accessibility: VoiceOver reads the canvas as a layout area whose items are the visible top-level layers and the selected nested layers, with name, type, position, and selection; VO-Space selects a layer as a click would, and panning, zooming, and selection changes are announced. With *Reduce Motion* on, *Fit All*, *Zoom to Layer*, focusing a frame, and the zoom buttons jump straight to the result. Icon-only buttons and menus in the chat, layers, and properties panels and the launch window have larger click targets (at least 20 × 20 points) and spoken labels, including the *Appearance* menu (#174).

### Fixed

- `design_snapshot` drew image layers upside down; images now appear upright in snapshots.

## [0.0.3] - 2026-11-18

### Summary

This release rounds out the in-app chat panel: replies stream in and render Markdown, conversations open in tabs and are saved, several model providers can be set up side by side, and each reply shows its token usage. Agents get shared design guidance, and DeepSeek Harness joins the MCP connectors. The canvas tools moved to a toolbar at the bottom of the canvas, dragging stays fast in large documents, and a batch of properties panel, layout, canvas, file, and validation defects found after v0.0.2 is fixed.

### Added

- MCP connector: *MCP Connectors…* now lists DeepSeek Harness too. *Connect* adds the MCP server to its home patch file (`~/.dsh/cordis.patch.yml`) in a marked block and *Disconnect* removes only that block; the app is found in `/Applications` even when `dsh` is not on the `PATH` (#74).
- Chat panel: replies stream in as they are generated, and stopping a reply keeps the text received so far (#29).
- Chat panel: assistant replies render Markdown — headings, lists, inline code, links, quotes, and code blocks with a *Copy code* button (#29).
- Chat panel: conversations are saved on this Mac (`~/Library/Application Support/ui-atlas/chats`) and reopened after a relaunch; the header has *New conversation* and a *Conversation history* menu (#29).
- Chat panel: the selected layers appear above the input as removable context tags and are passed to the Agent with the message (#29).
- Chat panel: *Copy message* and *Regenerate* on assistant replies, and *Edit and resend* on the last user message (#29).
- Chat panel: *Model settings* lists every model provider with its own API key, base URL, and model, and *Test* checks a key; the model menu lists every provider that has a key and switches provider and model in one step (#133).
- Agent: the chat panel's Agent and Agents connected through the MCP server now get the same design guidance. For a new or redone screen the Agent states what it assumes about the product, plans the colors, fonts, and layout, checks that plan against the request, builds, and then reviews the result; real copy, at most two font families, readable contrast, and consistent spacing apply however short the request is. A visual direction given in the request always takes precedence. The guidance is adapted from the `frontend-design` skill in [anthropics/skills](https://github.com/anthropics/skills/tree/main/skills/frontend-design) (Apache-2.0) (#108).
- Chat panel: conversations open in tabs at the top of the panel, with *New conversation* (+), switching, and *Close conversation*. Each open conversation has its own messages, context, and model, and a new one starts without the others' context. One conversation can keep replying while you work in another, its tab showing a dot; stopping, regenerating, and editing act only on the current conversation. Closing a tab stops its reply but keeps the conversation in *Conversation history* (#100).
- Chat panel: each reply shows its total tokens (input plus output across all of that reply's model requests) at the end of its action row, with input, cached, and output on hover. The numbers are the usage the model API reports; a reply shows none when a request did not report usage. Usage is saved with the conversation (#139).

### Changed

- Dragging and hovering on the canvas stay fast in large documents: layers are looked up in an index built once per document change instead of by searching the whole tree for each one. On a 5,100-layer document a drag event drops from about 39 ms to under 4 ms and a hover hit test from 0.65 ms to 0.01 ms; `pnpm bench:native` reruns the measurement (#52).
- Chat panel: a tool call and its result are one card with a running, succeeded, or failed state, opening to show the arguments and the result; consecutive calls fold into "Ran N steps" (#29).
- Chat panel: the input is a bordered box that grows up to 8 lines, with the model menu and the send button below it. Return sends and Shift-Return starts a new line (#29).
- Chat panel: model providers are shown as DeepSeek, Claude, and ChatGPT (#133).
- Chat panel: changes in *Model settings*, including removing a key, apply only on *Save* (#133).
- Chat panel: the transcript follows new text only while you are at the bottom, and shows *Scroll to bottom* once you scroll up (#29).
- Chat panel: changing the model keeps the conversation; the new model is given the earlier messages (#29).
- `README.md` and `README.zh-CN.md` are rewritten and reorganized: a highlights list, requirements, a quick start, one section on working with AI agents (with the tools as a table), and a development section. Stale statements are corrected, such as error messages being in Chinese.
- Canvas: the canvas tools (Move, Hand, Frame, Rectangle, Ellipse, Text) and *Insert Image* moved from the window toolbar to a toolbar floating at the bottom center of the canvas; zoom, *Appearance*, and *Inspector* stay in the window toolbar (#138).
- Groups in an auto layout frame ignore fill and stretch sizing: a group's size always equals the union of its children, and it takes no share of the remaining space. The properties panel no longer shows the width and height sizing selectors for a group (#60).
- Layers panel: holding ⌘ or Shift while double-clicking a row adds to or removes from the selection instead of starting a rename (#140).

### Fixed

- Properties panel number fields no longer rewrite a value when they only gain and lose focus. Previously, focusing and leaving X, Y, W, H, or any other number field rounded the value to the one decimal place shown, added an undo step, and marked the document as edited; passing through W or H also turned off a text layer's auto sizing (#57).
- In the chat panel, the model now receives the image that `design_snapshot` returns when the model provider is Anthropic Claude or OpenAI; before, only the accompanying text was sent, so the model never saw the snapshot. With DeepSeek (the OpenAI-compatible API, which cannot carry an image in a tool result) the model is told that the image was left out, and its instructions now say to check changes by reading the layers back (#59).
- Auto layout: a group set to fill or stretch was resized while its children stayed the same, so its selection box, click area, and size no longer matched what was visible (#60).
- Creation tools: dragging in a straight horizontal or vertical line no longer creates a zero-size layer that cannot be clicked; a dragged layer is at least 1×1. Dragging out exactly 100×100 is treated as a drag instead of a single click (#62).
- A document no longer shows as edited, or asks to be saved, when its content is back to what was last saved, such as after dragging a layer back to where it was or undoing back to the save point; redoing past the save point shows it as edited again (#63, #75).
- Validation: a color with a sign, such as `#+12345`, is rejected instead of being read as another color, and a fractional `text.fontWeight`, such as 450.9, is rejected instead of being cut down to 450. This applies both to opening a project file and to Agent edits (#64).
- Chat panel: the assistant now names the model it actually runs on when asked; with DeepSeek it used to say it was based on Claude (#131).
- Chat panel: when the saved API key is no longer in the Keychain, for example after being deleted outside the App, the panel shows *Set API Key…* again instead of failing on send while *Model settings* still showed the key as saved.
- Layers panel: a row is selected as soon as the mouse button goes down instead of after the double-click interval, and rows highlight on hover. Hovering a row outlines its layer on the canvas, and hovering a layer on the canvas highlights its row (#140).

## [0.0.2] - 2026-11-17

### Summary

The App now comes in four UI languages and starts in US English, and has a macOS app icon. Project docs, code comments, MCP tool descriptions, and error messages moved to English. This release also fixes several agent, chat panel, and project file defects found after v0.0.1.

### Added

- UI languages: the App now comes in US English, British English, Simplified Chinese, and Traditional Chinese, chosen in the app menu's *Language* submenu. The choice applies immediately, is remembered across launches, and does not follow the system language; system-provided menu items (About, Quit, Edit, Window) switch at the next launch (#89).
- ui-atlas has a macOS app icon featuring a glass globe, a selection frame, and an AI sparkle (#69).

### Changed

- **The App now starts in US English.** It used to be Simplified Chinese only; choose *Language → 简体中文* to switch back (#89).
- New layers get their default name (Frame, Rectangle, …) in the UI language at the time they are created; existing layer names are never changed (#89).
- The confirmation shown before discarding unsaved changes no longer names the action that triggered it (#89).
- MCP tool descriptions, parameter descriptions, and the layer field guide are now in English; tool names and parameter schemas are unchanged. The chat panel's system prompt is now in English, and the agent replies in the language of the user's latest message instead of always in Simplified Chinese (#82).
- The docs under `docs/` (including the ADRs, design specs, and plans), the template README, and the committed drafts in `.scratch/` are now in English; `docs/localization.md` is marked as a historical record (#81).
- Error messages returned to agents and shown in the App are now in English: control channel argument errors, layer field validation, project file loading, editing commands (undo, save, missing layers), snapshots, the Node control client, and model API errors in the chat panel (#83).
- `AGENTS.md` and `GLOSSARY.md` are now in English; each glossary term leads with its English name and keeps the App's Chinese label in parentheses, and serves as the shared translation for the other English docs (#80).
- `CHANGELOG.md` is now written in English, and future entries must be in English; `GLOSSARY.md` lists an English name for each term (#78).
- `README.md` is now in English and is the repository's default README; the Chinese version moved to `README.zh-CN.md`, and both link to each other at the top (#72).
- `CLAUDE.md` is now in English and states the project language convention: docs, code comments, test descriptions, MCP tool descriptions, and error messages in English; App UI copy stays Chinese for now (#79).
- Code comments, test names, and test data in `native/`, `scripts/`, and `tests/` are now in English; Chinese test data remains only where a test checks Chinese or multi-byte text, with a comment saying so (#85).
- The text that accompanies a `design_snapshot` image and the placeholder that stands in for image data when a layer is read (`<N bytes>`) are now in English.
- Build script output (`pnpm build:native`, `pnpm test:native`), the non-macOS error, and the control channel startup log are now in English; the `.uiatlas` file kind shown in Finder is now `ui-atlas Project` (#84).

### Fixed

- Changing the model settings or deleting the saved API key while a reply is in progress no longer leaves the chat panel stuck on "Replying…"; the running reply is ended as stopped, and you can send, clear, and stop again (#55).
- Agents can insert images of up to about 24 MB through `design_create_node` / `design_update_node`: the control channel's request limit rose from 1 MB to 32 MB (about 760 KB of image before). A request over the limit now gets an error that says it is too large and carries the request id, and the connection stays usable (#53).
- A project file can always be reopened after editing: moving or laying out a layer to an extreme position used to save coordinates or sizes that failed validation on open. Layer x/y are now clamped to ±1,000,000 and width/height to 0–1,000,000 after every edit; a layer past the limit stops at the limit (#56).
- `~` and `~/…` in agent tool paths (`design_open_document`, `design_save_document`, and a layer's `image.path`) now expand to the user's home directory instead of resolving under the ui-atlas repository directory (#58).
- Chat panel with OpenAI: the default model is now `gpt-5.3-codex` (the previous default, `gpt-5-codex`, returned 404), and function tools are sent with `strict: false` (#61).
- Chat panel with Anthropic: the output limit rose from 4,096 to 16,000 tokens so larger design tasks are no longer cut off, thinking blocks are passed back during tool use, and a refused or paused reply now shows an error instead of ending silently (#61).

## [0.0.1] - 2026-11-17

### Summary

The first release of ui-atlas: a native macOS AI design tool that runs locally. The canvas renders a design document made of layers with Core Animation, with Figma-style interaction; people and AI agents (through the MCP server or the in-app chat panel) edit the same document and share one undo history, and designs are saved as `.uiatlas` project files. Early development centered on frames that displayed web projects; starting with #46 it switched to native design documents and the web-project pipeline was removed. That history is kept below in chronological order. The build is an ad-hoc signed app built on your own machine, and it is not notarized.

### Added

- Native macOS app (SwiftUI + AppKit): displays Vue/React/HTML projects in frames with a fixed CSS viewport on a pannable, zoomable canvas, with UI and examples in Simplified Chinese (ADR 0001).
- Figma-style canvas interaction: frame selection, marquee selection, drag snapping with guides, viewport animation, and gesture-locked scroll routing (#1).
- MCP server (`pnpm mcp`, registered as `ui-atlas` in `.mcp.json`): read-only project tools (#12), write tools for frames and projects (#13), canvas control and frame screenshot tools (#17), and tools for frame console output, page reading, and basic interaction (#37).
- Local App control channel that lets agent tools operate the canvas (#16).
- In-app chat panel (对话) and Agent harness (#26); model settings fetch the model list automatically, and the API key is masked in the UI and stored only in the Keychain (#34).
- On-demand project servers: a project's dev server starts only when the project is selected, and a single failed project can be retried on its own (#39, ADR 0004).
- The sidebar shows project thumbnails and last-modified times, sorts by directory order or most recently modified, and supports pinning from the context menu (#43).
- The cursor turns into a grab hand as soon as Space is held (#31).
- Native design documents with a Figma-style workflow: frames, rectangles, ellipses, text, images, groups, and auto layout, rendered directly with Core Animation; canvas selection, moving, resize handles, and creation tools; the layers panel and properties panel (设计); `.uiatlas` project files (JSON with a format version); an undo history shared by people and agents (#46, ADR 0006).
- Agent design tools `design_*`, `canvas_*`, and `design_snapshot`, which edit the design document through the control channel and take screenshots for checking (#46).
- Launch window (启动窗口): create a new design document, Recent (最近打开), which lists up to 10 items and is shared with *File menu → Open Recent (打开最近)*, and built-in templates (模板) (#54).
- MCP connector: one click in the app menu's *MCP Connectors… (MCP 连接器…)* connects the MCP server to Claude Code or Codex, or disconnects it (#51).

### Changed

- Mouse wheel and trackpad scrolling always pan the canvas; ⌥ + scroll scrolls long pages inside a frame (#42).
- ⌘ / ⌃ + mouse wheel zooms by physical direction, regardless of the system natural scrolling setting (#38, #41).
- Projects open only in App frames: *Open in Browser (在浏览器打开)* was removed, and project servers reject requests without a preview token (#44, ADR 0005).
- Web pages inside frames hide their scrollbars (#28).
- The product name is unified as ui-atlas, and the former Chinese name (界面图鉴) is no longer used (#45).
- Task tracking moved to GitHub Issues, with issue priority assigned by the agent (#8, #10, #11).
- The version is unified as 0.0.1 (`package.json`, the app's Info.plist, and the MCP server); the README was rewritten for the native design tool, adding install and build instructions, a description of `.uiatlas` project files, and a screenshot of the main window (#67).

### Removed

- The web-project pipeline: WKWebView frames, the preview launcher and project servers, `catalog.json`, `examples/`, and the project- and frame-related MCP tools and sidebar thumbnails; ADR 0004 and 0005 are superseded by ADR 0006 (#46).
- The browser-compatible web shell (`apps/atlas`, `dev:web`, port 4400, and the iframe bridge); see ADR 0002.
- The device-type buttons in the canvas bottom bar (#40).

### Fixed

- The Open panel could not select `.uiatlas` project files: the App now exports the project file type and registers as its editor, so double-clicking in Finder opens them too (#50).
- Disabled WebKit's automatic content insets in frames, so web pages no longer stretch while panning (#25).

### Upgrade Notes

- Starting with #46, `catalog.json` and web projects are no longer read; replace project and frame tools in agent configurations with the `design_*` design tools (see the README). `pnpm check` runs only Vitest.
- After the rename, the app bundle is `dist/ui-atlas.app`, the control channel lives at `~/Library/Application Support/ui-atlas/control.sock`, and the Keychain service name is `ui-atlas.agent`. A chat panel API key saved in the Keychain before the rename must be entered again (#45).
- See the [README](README.md) for Codex approval settings for MCP tool calls (#33); see [ADR 0003](docs/adr/0003-agent-mcp.md) for the design of MCP, the control channel, and the chat panel (#27).

[Unreleased]: https://github.com/Bald-M/fudehand/compare/v0.0.7...HEAD
[0.0.7]: https://github.com/Bald-M/fudehand/compare/v0.0.6...v0.0.7
[0.0.6]: https://github.com/Bald-M/fudehand/compare/v0.0.5...v0.0.6
[0.0.5]: https://github.com/Bald-M/fudehand/compare/v0.0.4...v0.0.5
[0.0.4]: https://github.com/Bald-M/fudehand/compare/v0.0.3...v0.0.4
[0.0.3]: https://github.com/Bald-M/ui-atlas/compare/v0.0.2...v0.0.3
[0.0.2]: https://github.com/Bald-M/ui-atlas/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/Bald-M/ui-atlas/releases/tag/v0.0.1
