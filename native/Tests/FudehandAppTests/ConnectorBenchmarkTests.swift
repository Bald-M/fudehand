import Foundation
import Testing
@testable import FudehandApp
@testable import FudehandCore

/// Dragging a layer with connectors attached, in a document of 5,100 layers: one drag event's edit (layout and rerouting included),
/// with 200 orthogonal connectors between the top-level frames. Skipped unless `FUDEHAND_BENCHMARK=1`; run with `pnpm bench:native`.
@Test(.enabled(if: CanvasBenchmark.enabled)) @MainActor func connectorDragBenchmark() throws {
    var document = CanvasBenchmark.document(frames: 100)
    let frames = document.nodes.map(\.id)
    for number in 0..<200 {
        var node = DesignNode(id: "line\(number)", type: .connector)
        node.stroke = DesignStroke(color: .black, width: 1)
        node.connector = DesignConnector(start: ConnectorEnd(attachment: .smart(frames[number % 100])),
                                         end: ConnectorEnd(attachment: .smart(frames[(number * 7 + 3) % 100])))
        document.nodes.append(node)
    }
    for (name, document) in [("without", CanvasBenchmark.document(frames: 100)), ("with 200", document)] {
        var editor = DesignEditor(document: document, measure: TextMetrics.measure)
        editor.beginGesture("Move Layers")
        let time = CanvasBenchmark.time(400) { number in editor.applyLive { try? $0.update(frames[50]) { $0.x += number.isMultiple(of: 2) ? 5 : 3 } } }
        print("[bench] drag edit, layers=5100 connectors \(name): \(time)")
    }
}
