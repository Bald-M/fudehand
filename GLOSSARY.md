# Fudehand

A native AI design tool: people and agents edit the same design document on the same canvas.

## Terms

The App UI comes in US English (the default), British English, Simplified Chinese, and Traditional Chinese. Each term leads with its English name, the same in both English variants, followed in parentheses by the Simplified and Traditional Chinese names the App uses. The App's string tables (`native/Sources/FudehandCore/Resources/`) must use these names.

**Design document (设计文档 / 設計文件)**: A tree of layers; everything shown on the canvas. The App is its only owner; changes from people and agents both apply to it and share one undo history.
_Avoid_: work (作品), project directory (项目目录) (these refer to the removed web-project pipeline)

**Project file (工程文件 / 專案檔)**: The file a design document is saved as, with the extension `.fudehand`; its content is public JSON with a format name (`fudehand.design`) and a format version.

**Layer (图层 / 圖層)**: A node in the design document, of type frame, rectangle, ellipse, text, image, icon, entity table, shape, group, or connector. Coordinates are relative to the parent layer. An image layer holds PNG, JPEG, or SVG data; SVG is kept as source and drawn sharp at any zoom.


**Connector (连接线 / 連接線)**: A layer that joins two layers with a line and is rerouted whenever they move ([ADR 0017](docs/adr/0017-connectors-are-routed-by-the-editor.md)). Its line runs straight, orthogonal, or curved, and can have markers at its ends and labels along it.
_Avoid_: edge, arrow, link (an interaction is not a connector); MCP connector (below) is unrelated

**Connector end (连接线端点 / 連接線端點)**: Where a connector starts or ends: *free* at a point, or attached to a layer — *smart* (智能 / 智慧), leaving from the side that faces the other end, or *fixed* (固定 / 固定), at a place in the layer that keeps its proportions — to a field row of an entity table, or to a place along another connector.

**Cardinality (基数 / 基數)**: The Crow's Foot marker at an end of a connector between entity tables: one (一 / 一), many (多 / 多), only one (仅一 / 僅一), zero or one (零或一 / 零或一), one or many (一或多 / 一或多), or zero or many (零或多 / 零或多). The two ends are set separately.

**Waypoint (折点 / 折點)**: A point a person (or an Agent) put on a connector's line, which its route passes through. *Reset Line* (重置线条 / 重設線條) removes them all.

**Connection point (连接点 / 連接點)**: A dot beside each side of a hovered or selected layer, from which a connector is dragged out.

**Line jump (跳线 / 跳線)**: The arc or gap a connector draws where it crosses one below it; set for the document, and for one connector where it differs.

**Icon layer (图标图层 / 圖示圖層)**: A layer that shows one single-color icon from an icon library. It stores only the icon name and color; its size is the layer's width and height, and it is drawn sharp at any zoom. An icon the library does not have draws as a placeholder.

**Entity table (实体表 / 實體表)**: A layer that shows a database table for an ER diagram: a title bar with the layer's name over field rows. Its height follows its rows; collapsing it (折叠 / 摺疊) shows only the title bar.

**Field row (字段行 / 欄位列)**: One row of an entity table, a database field (字段 / 欄位), with three columns: key (键 / 鍵; PK, FK, or empty), field name (字段名 / 欄位名稱), and data type (数据类型 / 資料類型). Each row has an id that stays the same when other rows are added, deleted, or edited.

**SQL export (导出 SQL / 匯出 SQL)**: Writing entity tables as CREATE TABLE and foreign key statements for one database (数据库 / 資料庫): MySQL, PostgreSQL, SQL Server, or Oracle. Fudehand never runs the SQL.

**Icon library (图标库 / 圖示庫)**: A set of icons built into Fudehand, one per target platform: `sf` (SF Symbols, from the system), `material-outlined`, `material-rounded`, `material-sharp` (Material Symbols), `weui` (WeUI), and `lucide` (Lucide).

**Icon picker (图标选择面板 / 圖示選擇面板)**: The popover where a person switches between icon libraries, searches icons by keyword, and chooses one: from the bottom canvas toolbar to insert an icon layer, or from the properties panel to replace the icon of the selected icon layer.

**Icon name (图标名字 / 圖示名稱)**: How an icon layer names its icon: `<library>/<name>`, such as `sf/house.fill` or `material-rounded/home.fill`.
_Avoid_: element (元素), component (组件) (a component is a main component and its instances, below)

**Shape layer (形状图层 / 形狀圖層)**: A layer that draws one shape of the shape library, its outline computed from the layer's width and height. It can carry text, centered in the shape, be turned by a rotation, and hold child layers that move with it ([ADR 0019](docs/adr/0019-shape-layers.md)).
_Avoid_: vector, path (a shape's outline cannot be edited)

**Shape library (图形库 / 圖形庫)**: The built-in flowchart symbols, containers, and basic shapes, shown in the *Shapes* (形状 / 形狀) tab of the left sidebar, where they are searched and dragged onto the canvas.
_Avoid_: stencil, component library

**Container (容器 / 容器)**: A shape of the library's Containers category, such as a swimlane: layers drawn, dropped, inserted, or pasted over it go into it.
_Avoid_: frame (a container has no auto layout, clipping, or scrolling)

**Frame (画框 / 畫框)**: A layer that can contain child layers, with fill, corner radius, clip content, auto layout, and layout guides. A top-level frame usually represents a screen, and the canvas shows a name label above it.
_Avoid_: device simulator (设备模拟器), web frame (网页框)

**Duplicate (创建副本 / 複製)**: Copying the selected layers in place in one step, without the clipboard. Copy (复制 / 拷貝) and Paste (粘贴 / 貼上) go through the clipboard, which also reaches another document.

**Main component (主组件 / 主元件)**: A layer marked as the source of instances; it is edited like any layer, and every edit reaches its instances in the same undo step. A main component is never inside another main component or inside an instance. Deleting it detaches its instances ([ADR 0014](docs/adr/0014-components-are-materialized-instances.md)).
_Avoid_: master, symbol, component alone (组件) when the main component is meant

**Instance (实例 / 實例)**: A layer whose content mirrors a main component, placed anywhere in the same design document. Its layers are ordinary layers with ids of their own; their properties can be changed (each change is an override), but layers cannot be added, removed, or reordered inside it.
_Avoid_: copy, clone (a copy has no link to its original)

**Override (覆盖 / 覆寫)**: A property of a layer inside an instance (the instance itself included) that the instance changed, so it no longer follows the main component; the other properties keep following it. *Reset Override* (重置覆盖 / 重設覆寫) gives it back the main component's value. An instance's own position is never an override.

**Detach instance (分离实例 / 中斷實例連結)**: Turning an instance into ordinary layers that no longer follow the main component; instances of other main components nested in it stay instances.

**Component set (组件集 / 元件集)**: A frame whose direct children are the variants of one component, such as every state of a button. It holds only variants, is never inside a main component, an instance, or another component set, and is never a main component itself ([ADR 0015](docs/adr/0015-component-sets-store-variant-properties.md)).
_Avoid_: variant group, component group

**Variant (变体 / 變體)**: A main component inside a component set, described by a value for each of the set's variant properties (`State = Hover`). An instance of a variant can switch to another variant of its set, keeping the overrides on layers that match by name.
_Avoid_: state (a prototype layer state, below), version

**Variant property (变体属性 / 變體屬性)**: A named dimension of a component set, such as *State* or *Size*, with the values its variants use; no two variants of a set have the same values.
_Avoid_: component property (Figma's boolean, text, and instance-swap properties, which Fudehand does not have)

**Version snapshot (版本快照 / 版本快照)**: A read-only picture of a frame as it looked when it was saved, with the time and an optional note, kept as an image layer beside the frame so the old and new versions can be compared side by side or overlaid. It is saved in the project file and deleted like any other layer ([ADR 0010](docs/adr/0010-version-snapshots-are-image-layers.md)).
_Avoid_: version history, backup (a snapshot never restores the frame), snapshot alone (`design_snapshot` is the Agent's own PNG capture, which adds nothing to the document)

**Group (分组 / 群組)**: A layer used to organize child layers. It cannot use auto layout or be resized with handles, and its size always equals the union of its child layers. Inside an auto layout frame a group is placed like any other child layer but ignores fill container (fill) and cross-axis stretch: it keeps the size of its child layers and takes no share of the remaining space.

**Effect (效果 / 效果)**: A shadow or blur in a layer's effects list, drawn in list order: *Drop Shadow* (投影 / 投影) and *Inner Shadow* (内阴影 / 內陰影), with a color, an X/Y offset, a blur, and a spread; *Layer Blur* (图层模糊 / 圖層模糊), which blurs the layer with its children; and *Background Blur* (背景模糊 / 背景模糊), which blurs the layers under it in the same parent, seen through a see-through fill. *Noise* (噪点 / 雜訊) draws fixed grain over a frame, rectangle, or ellipse, above its fill and below its children, with a color, a grain size, a density, and a seed; the same seed always gives the same grains. *Texture* (纹理 / 紋理) repeats an image over a frame, rectangle, or ellipse in the same place, with a tile size, an opacity, and a blend mode (*Normal*, *Multiply*, *Screen*, *Overlay*, *Soft Light*). *Glass* (玻璃 / 玻璃) is frosted glass on a frame, rectangle, or ellipse: it blurs and saturates the layers under it in the same parent, then draws a *Tint* and a *Highlight* along the inside of its top edge; a layer has at most one, and never with a Background Blur. *Shader* (着色器 / 著色器) draws one of Fudehand's built-in shaders (*Waves*, *Mesh Gradient*, *Halftone*) over a frame, rectangle, or ellipse with its own parameters, an opacity, and a blend mode; there is no way to supply shader code. *3D Transform* (3D 变换 / 3D 變換) turns a layer in 3D (an X and Y rotation and a depth), and *Perspective* (透视 / 透視) on a frame sets how its direct children are seen (a distance and an origin; layers inside a group in that frame are drawn flat); both are Beta and visual only: layout, selection, and hit testing use the unturned rectangle. Each can be hidden without removing it. Every layer type but group has effects; noise, texture, glass, and shaders only frames, rectangles, and ellipses, and perspective only frames.
_Avoid_: filter, style (a reusable named effect is out of scope)

**Auto layout (自动布局 / 自動佈局)**: A frame arranges its child layers automatically by direction, spacing, padding, and alignment; a child layer's sizing mode can be fixed, hug contents (hug), or fill container (fill).

**Layout guide (布局辅助线 / 佈局輔助線)**: A grid, columns, or rows drawn over a frame on the editing canvas, with its own color, that can be shown or hidden. Layers moved or resized inside the frame snap to the edges of its visible columns and rows. Layout guides are saved with the frame but never appear in snapshots or prototype playback.
_Avoid_: snapping guide (吸附参考线, the red lines shown while dragging), ruler guide (标尺参考线, canvas-wide; out of scope)

**Prototype (原型 / 原型)**: A design document played as clickable screens in the prototype window: its top-level frames are the screens, and layers with an interaction move between them.

**Interaction (交互 / 互動)**: One of a layer's behaviors in a prototype: a *Trigger* (触发方式 / 觸發方式) — *On click* (点击时 / 點按時), *After delay* (延迟后 / 延遲後) once its frame has appeared, *Animation ends* (动画结束时 / 動畫結束時) for a layer's animation, or *Timer ends* (计时器结束时 / 計時器結束時) for a countdown — and an action: *Navigate to* (跳转到 / 跳至) a top-level frame, *Back* (返回 / 返回) to the frame shown before, *Open Overlay* (打开弹层 / 打開彈出層), *Close Overlay* (关闭弹层 / 關閉彈出層), *Toggle Visibility* (切换显示 / 切換顯示), *Play Animation* (播放动画 / 播放動畫), which plays layers' animations from the start, or *Start*, *Pause*, *Resume*, or *Reset Timer* (开始、暂停、继续、重置计时器 / 開始、暫停、繼續、重設計時器). A layer can have several, performed in order. Saved on the layer in the project file.
_Avoid_: link, hotspot, action (an interaction's *Action* is only which of these it does)

**Interaction line (交互连线 / 互動連線)**: The curve the canvas draws, while the inspector shows its Prototype tab, from a layer to the top-level frame one of its interactions goes to or opens as an overlay. Dragging out a new one from the selected layer's handle adds an interaction; dragging its arrowhead changes or removes one.
_Avoid_: connector (a connector is a layer drawn in the design; an interaction line is not part of the design), noodle, link

**Overlay (弹层 / 彈出層)**: A top-level frame shown over the frame on show in the prototype window — a dialog, bottom panel, or menu — placed at the center, along the bottom, or below the layer that opened it, optionally over a background color that dims the frame below. While it is open only it takes input.
_Avoid_: modal, popup, popover

**Scrolling (滚动 / 捲動)**: A frame's setting (None, Vertical, Horizontal) that lets its overflowing content scroll in the prototype window. A direct child marked *Fix position when scrolling* (滚动时固定位置 / 捲動時固定位置) stays put above the scrolled content.

**State (状态 / 狀態)**: How a layer looks in the prototype window *while hovered* (悬停时 / 懸停時) and *while pressed* (按下时 / 按下時): a fill and an opacity that replace the layer's own, eased in and out.
_Avoid_: variant (a main component in a component set, above)

**Toggle Visibility (切换显示 / 切換顯示)**: The interaction that shows the hidden and hides the shown among chosen layers, for tabs, switches, checkboxes, and expand/collapse. The change lasts only for that playback; the design document is not changed.

**Transition (转场 / 轉場)**: How the prototype window moves from one frame to the next: None, Dissolve (淡入淡出), Push Left/Right/Up/Down (向左/右/上/下推入), or Bottom Sheet (底部弹出 / 底部彈出), with a duration and an easing. Back plays it in reverse.
_Avoid_: animation (reserved for a layer's own animation)

**Animation (动画 / 動畫)**: A layer's motion during prototype playback, started when the layer appears (with its frame or overlay, or shown by a toggle) or only by an interaction: an *Entrance* (入场 / 進場) — Fade In (淡入), Slide In (滑入), Scale In (缩放进入 / 縮放進入) — or a *Loop* (循环 / 循環) — Spin (旋转 / 旋轉), Pulse (脉冲 / 脈衝), Shimmer (流光 / 流光), Move (移动 / 移動) — or Progress (进度 / 進度), which grows the layer from one edge between two ratios and stays at the last. Appearance only: it never changes the design document, and the canvas and snapshots show the layer still.
_Avoid_: effect, motion, transition (the move between frames)

**Text sequence (文字序列 / 文字序列)**: A text layer's list of texts shown one after another at a fixed interval during playback, looping or stopping on the last one — the look of a countdown. It triggers nothing; the layer's own text is what editing shows.
_Avoid_: timer, countdown (it does not count real time; a *Timer* does)

**Timer (计时器 / 計時器)**: The time a text layer shows during playback instead of its own text, counting up (正计时 / 正計時) or down (倒计时 / 倒計時) from a start value by the time really elapsed. It starts with its layer or by an interaction, and can be paused, resumed, and reset; a countdown stops at 0 and can trigger an interaction. A layer has a timer or a text sequence, never both ([ADR 0022](docs/adr/0022-prototype-timers.md)).
_Avoid_: clock, stopwatch (what a design makes with one)

**Timer rotation (随计时器旋转 / 隨計時器旋轉)**: A layer turning about its center with the time a timer shows during playback, like a clock hand (the code calls such a layer a *hand*), with its own seconds per turn.
_Avoid_: rotation alone (a shape layer's fixed rotation), Spin (an animation with its own clock)

**Image sequence (图片序列 / 圖片序列)**: An image layer's ordered list of images, each with its own duration, shown one after another during playback, looping or stopping on the last one — frame-by-frame animation, from image files or an animated GIF. The first image is what editing and snapshots show.
_Avoid_: frames (a frame is a layer), GIF (one source of it), video

**Prototype window (原型窗口 / 原型視窗)**: The separate window opened by *Play Prototype (播放原型)* that plays the prototype at the frames' actual size; clicks there trigger interactions instead of selecting layers.
_Avoid_: preview mode, present mode

**Annotation (批注 / 批註)**: A plain-text note pinned to a point inside a layer, with a thread of replies, written by a person or an Agent and saved in the project file. It is drawn as a marker on the canvas but is not a layer: it is not in the layers panel or in snapshots. Deleting the layer deletes its annotations ([ADR 0011](docs/adr/0011-annotations-in-the-design-document.md)).
_Avoid_: comment (评论) (suggests a multi-user review workflow, which annotations are not)

**Canvas (画布 / 畫布)**: The pannable, zoomable workspace that displays the design document.

**Canvas bitmap (画布位图 / 畫布點陣圖)**: A picture of a top-level layer with effects, rendered by Core Animation like a snapshot, that the canvas draws instead of the live layer, except while the layer is being edited, so glass and blurs are not computed again whenever the canvas changes. It matches a snapshot; blurs spread slightly wider in it than live. In a design just opened, the layer shows without its effects until its canvas bitmap is drawn. Not saved and not shown anywhere else ([ADR 0012](docs/adr/0012-advanced-effects.md#performance)).
_Avoid_: cache (too vague), rasterization (Core Animation's `shouldRasterize`, which cannot cache background filters)

**Find bar (查找栏 / 尋找列)**: The bar opened over the top-right corner of the canvas by Edit › Find (⌘F), which steps through the layers whose text content or name contains a query, selecting and zooming to each.

**Layers panel (图层面板 / 圖層面板)**: The layer tree in the left sidebar, used to select, rename, show/hide, and lock layers.

**Properties panel (属性面板 / 屬性面板)**: The Design (设计) and Prototype (原型) tabs of the right inspector: the Design tab edits the selected layer's position, size, auto layout, appearance, fill, stroke, and text; the Prototype tab its interaction, states, scrolling, and animation.

**Selection colors (选区颜色 / 選取範圍顏色)**: The section of the properties panel listing every color the selected layers and all their child layers use — fills, strokes, text colors, icon colors, and entity table colors — merged by hex value and ordered by how often each is used. Changing one replaces it everywhere in the selection as one undo step. Agents read and replace them with `design_list_colors` and `design_replace_color`.

**Font library (字体库 / 字體庫)**: The directory `~/Library/Application Support/fudehand/Fonts` holding font files imported with *Import Font…* or `design_import_font`. Its fonts are registered for the App only, not installed on the system, and not stored in project files: a project file opened on a Mac without the font falls back to the system font.

**MCP server**: A local tool process (`scripts/mcp-server.mjs`) that external AI agents (Claude Code, Codex, DeepSeek Harness, and others) start on demand; it forwards design tools to the running App.

**Agent parity**: The rule that every App feature a person can use, settings included, is also an Agent tool ([ADR 0007](docs/adr/0007-agent-parity.md), `docs/agent-tools.md`).

**Launch window (启动窗口 / 啟動視窗)**: The window shown when the App starts, with three areas: New, Recent, and Templates. It closes once editing begins and can be reopened from *Window → Launch Window (窗口 › 启动窗口)*.
_Avoid_: welcome page (欢迎页), home page (首页)

**Template (模板 / 範本)**: A `.fudehand` design bundled with the App (`native/Resources/Templates/`), used in the launch window to create a new untitled design document; the new document is not linked to the template file, so saving never overwrites the template. The bundled starter templates follow the *design foundations*; the *diagram templates* (图表模板 / 圖表範本), built from connectors, shapes, and entity tables, follow them with a color per branch.
_Avoid_: example (示例), work template (作品模板) (these refer to the removed web-project pipeline)

**Design foundations (基础设计规范 / 基礎設計規範)**: The shared colors, type scale, spacing scale, and corner radii in `docs/design-foundations.md` that the bundled starter templates use and show in their "Design system" frame. A convention people and agents can follow, not part of the design document: changing a value in one design updates nothing else.
_Avoid_: design system (设计系统) for the docs page (the "Design system" frame shows the foundations), theme (主题)

**MCP connector (MCP 连接器 / MCP 連接器)**: The window opened from the app menu's *MCP Connectors… (MCP 连接器…)*. It detects whether the MCP server is registered in the user-level configuration of Claude Code, Codex, and DeepSeek Harness, and connects or disconnects it with one click (through the CLI for Claude Code and Codex; for DeepSeek Harness, which has no such command, by editing a marked block in its home patch file `~/.dsh/cordis.patch.yml`).

**Bundled tools (内置工具 / 內建工具)**: The Node scripts a built App carries in `Contents/Resources/Tools` (the MCP server, the Agent harness, the scripts they import, `styles/`, and production `node_modules`). Without a source checkout the App copies them to `~/Library/Application Support/fudehand/tools` and runs them from there with the Node.js installed on the Mac; Node itself is not bundled.
_Avoid_: plugin (插件), integration (集成)

**Control channel (控制通道 / 控制通道)**: A local Unix socket, open only to the current user while the App is running, through which external processes read and edit the design document, control the viewport, and take screenshots.
_Avoid_: control port (控制端口), API service (API 服务)

**Chat panel (对话面板 / 對話面板)**: The Chat (对话) tab of the right inspector, where AI reads and edits the design document with the same tools as the MCP server.

**Conversation (会话 / 對話)**: One exchange with the Agent in the chat panel, from its first message on. A conversation belongs to one design document's project file: opening the document restores its open conversation tabs, and the panel's *Conversation history* menu lists that document's conversations. Conversations are saved on this Mac, not in the project file.
_Avoid_: session (the App's `ChatSession` is the object that owns the conversations, not a term in the UI), thread

**Conversation tab (会话标签 / 對話標籤)**: A tab in the chat panel's header for one open conversation. Each has its own messages, model, and Agent harness; closing a tab stops its reply and keeps the conversation in the history.

**Context tag (上下文标签 / 上下文標籤)**: A removable tag above the chat input for a layer selected on the canvas; the layers still tagged when a message is sent are passed to the Agent with it.

**Question card (问题卡片 / 問題卡片)**: A card in the chat panel's transcript for a question the Agent paused its reply to ask, with up to four options (its recommendation first), a field for another answer, and *Skip, let AI decide*. Once answered it folds down to the question and the answer. The question is a tool of the Agent harness only; external agents on the MCP server do not have it.

**Next-message prediction (下一条消息预测 / 下一則訊息預測)**: The message the Agent harness predicts the user will send next, shown as the placeholder of the empty chat input after a reply ends; Tab puts it in the input. It is not part of the conversation.
_Avoid_: autocomplete, completion (nothing is completed while typing), suggestion chips

**Slash command (快捷指令 / 快捷指令)**: A command typed in the chat input, starting with `/` and chosen from the command menu: `/plan`, `/goal`, `/new`, `/clear`, `/compact`, `/model`. It acts on the chat panel and is never sent to the model.

**Plan mode (计划模式 / 計畫模式)**: A conversation mode, entered with `/plan`, in which the Agent can only read the design document and replies with a plan; the plan is carried out after the user confirms it with *Run Plan*.

**Goal mode (目标模式 / 目標模式)**: A conversation mode, entered with `/goal`, in which the next message is a goal the Agent keeps working on until it reports it done or the reply is stopped.

**Context ring (上下文圆环 / 上下文圓環)**: The ring in the chat input showing how much of the model's context window the conversation takes up.

**Compact (压缩 / 壓縮)**: Replacing the earlier messages the model sees with a summary of them, with the `/compact` slash command. The conversation's messages stay in the chat panel.
_Avoid_: compress, summarize (the summary is what compacting produces)

**Style library (风格库 / 風格庫)**: The reference files in `styles/` that the Agent reads with `style_list` and `style_read` when the user names a style or asks for a design like a known product. Adapted from third-party analyses of public websites (VoltAgent/awesome-design-md), not official brand systems; not part of the design document.

**Style (风格 / 風格)**: One file in the style library: the colors, fonts (macOS substitutes), type scale, spacing, corner radius, components, and do/don't of one visual direction, written for the layer model.
_Avoid_: theme (主题), design system (设计系统), template (模板) (a template is a bundled `.fudehand` design)

**Agent harness**: The Node child process behind the chat panel (`scripts/agent-chat.mjs`) that runs the conversation loop, calls the model API, and executes tools; it starts only when a message is sent.

**Model provider (模型提供方 / 模型提供者)**: The model API sources available in the chat panel: DeepSeek, Claude, and ChatGPT. DeepSeek uses an OpenAI-compatible API, Claude uses the Anthropic Messages API, and ChatGPT uses OpenAI's Responses API and needs an OpenAI API key.

**UI language (界面语言 / 介面語言)**: The language of the App's own copy, chosen in the app menu's *Language* submenu and remembered across launches. It does not follow the system language and never changes the content of a design document; a new layer's default name is written once, in the UI language at that moment.
