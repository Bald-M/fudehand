import AppKit
import FudehandCore

/// The text field over one cell of an entity table while it is edited on the canvas. Tab and Shift-Tab move to the next and the
/// previous cell, Return to the row below, and Escape drops the text typed in the cell; leaving a cell commits it as one edit.
@MainActor
final class EntityTableEditor: NSObject, NSTextFieldDelegate {
    let table: String
    private(set) var cell: EntityTable.Cell
    let field = NSTextField()
    private weak var canvas: FudehandCanvasView?
    private var finished = false

    init(table: String, cell: EntityTable.Cell, canvas: FudehandCanvasView) {
        self.table = table; self.cell = cell; self.canvas = canvas
        super.init()
        field.delegate = self
        field.isBordered = false
        field.focusRingType = .exterior
        field.drawsBackground = true
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        canvas.addSubview(field)
        load()
        canvas.window?.makeFirstResponder(field)
    }

    private func load() {
        guard let node = canvas?.index.node(table), let content = node.table else { return }
        switch cell {
        case .title: field.stringValue = node.name
        case .field(let id, let column): field.stringValue = content.text(id, column) ?? ""
        }
        field.setAccessibilityLabel(cell == .title ? L("Layer name") : L("Field cell"))
        place()
    }

    /// Follows the cell as the canvas pans and zooms; ends without committing when the cell is gone.
    func place() {
        guard let canvas, !finished else { return }
        guard let node = canvas.index.node(table), let content = node.table, let world = canvas.index.worldRect(table),
              let rect = content.rect(cell, width: node.width) else { return end() }
        let frame = CanvasOverlay.screenRect(Rect(x: world.x + rect.x, y: world.y + rect.y, width: rect.width, height: rect.height), viewport: canvas.liveViewport)
        let font = EntityTableLayer.font(content, title: cell == .title)
        field.font = NSFont(descriptor: font.fontDescriptor, size: max(9, font.pointSize * canvas.liveViewport.scale))
        let height = max(field.intrinsicContentSize.height, 16)
        field.frame = NSRect(x: frame.minX + 1, y: frame.midY - height / 2, width: max(frame.width - 2, 40), height: height)
    }

    /// Commits the typed text and leaves the cell.
    func commit() {
        guard !finished else { return }
        canvas?.host?.canvasEditCell(table, cell, field.stringValue)
    }

    private func move(to next: EntityTable.Cell?) {
        commit()
        guard let next, !finished else { return end() }
        cell = next
        load()
        field.currentEditor()?.selectAll(nil)
        if case .field(let id, _) = next { canvas?.host?.canvasSelectField(table, id) } else { canvas?.host?.canvasSelectField(table, nil) }
    }

    /// Removes the field; the keyboard goes back to the canvas when the field had it, unless it is already on its way elsewhere.
    func end(leaving: Bool = false) {
        guard !finished else { return }
        finished = true
        let hadFocus = !leaving && field.currentEditor() != nil
        field.removeFromSuperview()
        canvas?.cellEditorEnded()
        if hadFocus { canvas?.window?.makeFirstResponder(canvas) }
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard !finished else { return }
        commit()
        end(leaving: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let node = canvas?.index.node(table), let content = node.table else { return false }
        func next(backward: Bool = false, down: Bool = false) -> EntityTable.Cell? {
            content.cell(after: cell, backward: backward, down: down, width: node.width)
        }
        switch selector {
        case #selector(NSResponder.insertTab(_:)): move(to: next())
        case #selector(NSResponder.insertBacktab(_:)): move(to: next(backward: true))
        case #selector(NSResponder.insertNewline(_:)): move(to: next(down: true))
        case #selector(NSResponder.cancelOperation(_:)): end()
        default: return false
        }
        return true
    }
}
