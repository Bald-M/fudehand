import AppKit
import FudehandCore
import SwiftUI

/// The shape library in the left sidebar: shapes by category, searched by name in Chinese or English. Dragging a shape onto the
/// canvas creates it there; clicking it inserts it as Insert Image inserts an image.
struct ShapeLibraryPanel: View {
    /// What a dragged shape carries: its kind's raw value as UTF-8.
    static let pasteboardType = NSPasteboard.PasteboardType("local.fudehand.shape-kind")

    let insert: (ShapeKind) -> Void
    @State private var query = ""
    @Environment(\.locale) private var locale

    private static let columns = [GridItem(.adaptive(minimum: 64, maximum: 96), spacing: 4)]

    var body: some View {
        let _ = locale // Re-render when the UI language changes.
        let found = ShapeKind.search(query)
        VStack(spacing: 0) {
            TextField(L("Search Shapes"), text: $query)
                .textFieldStyle(.roundedBorder).padding(.horizontal, 12).padding(.vertical, 8)
            if found.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 24)).foregroundStyle(.tertiary)
                    Text(L("No Shapes")).font(.headline)
                    Text(L("No shapes match “%@”.", query)).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(ShapeCategory.allCases, id: \.self) { category in
                            let kinds = found.filter { $0.category == category }
                            if !kinds.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(category.title).font(.headline).accessibilityAddTraits(.isHeader)
                                    LazyVGrid(columns: Self.columns, spacing: 4) {
                                        ForEach(kinds, id: \.self) { kind in ShapeCell(kind: kind) { insert(kind) } }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
            }
        }
    }

    /// What a dragged shape puts on the pasteboard.
    static func pasteboardItem(_ kind: ShapeKind) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setData(Data(kind.rawValue.utf8), forType: pasteboardType)
        return item
    }
}

private struct ShapeCell: View {
    let kind: ShapeKind
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 2) {
            ShapeThumbnail(kind: kind).frame(width: 44, height: 34)
            Text(kind.title).font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 26, alignment: .top)
        }
        .padding(4)
        .background(.primary.opacity(hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(ShapeDragArea(kind: kind, click: action))
        .onHover { hovering = $0 }
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.space, .return]) { _ in action(); return .handled }
        .help(kind.title)
        .accessibilityElement(children: .ignore).accessibilityLabel(kind.title)
        .accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
}

/// Takes the cell's clicks and drags. A SwiftUI `Button` keeps the press to itself, so `onDrag` never starts on it.
private struct ShapeDragArea: NSViewRepresentable {
    let kind: ShapeKind
    let click: () -> Void

    func makeNSView(context: Context) -> ShapeDragView { ShapeDragView(kind: kind, click: click) }

    func updateNSView(_ view: ShapeDragView, context: Context) {
        view.kind = kind
        view.click = click
    }
}

final class ShapeDragView: NSView, NSDraggingSource {
    var kind: ShapeKind
    var click: () -> Void
    /// Where the button went down; nil once the press became a drag.
    private var pressed: NSPoint?
    /// How far the pointer moves before a press becomes a drag.
    static let dragDistance: CGFloat = 4

    init(kind: ShapeKind, click: @escaping () -> Void) {
        self.kind = kind
        self.click = click
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func isAccessibilityElement() -> Bool { false }
    override func mouseDown(with event: NSEvent) { pressed = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed, hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) >= Self.dragDistance else { return }
        pressed = nil
        let item = NSDraggingItem(pasteboardWriter: ShapeLibraryPanel.pasteboardItem(kind))
        let size = kind.defaultSize, point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
                              contents: Self.image(kind))
        beginDraggingSession(with: [item], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if pressed != nil { click() }
        pressed = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }

    /// The shape as a new one looks at 100%, shown under the pointer while dragging.
    private static func image(_ kind: ShapeKind) -> NSImage {
        NSImage(size: NSSize(width: kind.defaultSize.width, height: kind.defaultSize.height), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let outline = DesignShape(kind: kind).outline(width: rect.width, height: rect.height, inset: 0.5)
            context.setFillColor(.white)
            context.addPath(outline.fill)
            context.fillPath()
            context.setStrokeColor(.black)
            context.addPath(outline.stroke)
            context.strokePath()
            return true
        }
    }
}

/// A kind's lines, aspect-fit in the label color.
private struct ShapeThumbnail: View {
    let kind: ShapeKind

    var body: some View {
        Canvas { context, size in
            let natural = kind.defaultSize
            let scale = min((size.width - 2) / natural.width, (size.height - 2) / natural.height)
            let (width, height) = (natural.width * scale, natural.height * scale)
            let outline = kind.outline(in: Rect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
            context.stroke(Path(outline.stroke), with: .style(.primary), lineWidth: 1)
        }
    }
}
