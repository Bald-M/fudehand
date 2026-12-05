import AppKit
import FudehandCore
import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var store: FudehandStore
    @State private var toolbarFrame = CGRect.zero

    var body: some View {
        NavigationSplitView {
            Sidebar(store: store).navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 360)
        } detail: {
            NativeCanvas(store: store, viewportRequest: store.viewportRequest, tool: store.tool, toolbarFrame: toolbarFrame,
                         showsInteractions: store.showingInspector && store.inspectorTab == .prototype)
                .clipped()
                .overlay(alignment: .topTrailing) {
                    FindOverlay(store: store, find: store.find)
                }
                .overlay(alignment: .bottom) {
                    CanvasToolbar(store: store)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("canvas")) } action: { toolbarFrame = $0 }
                        .padding(.bottom, 16)
                }
                .coordinateSpace(name: "canvas")
                // Keeps the canvas wider than its toolbar when both side panels are dragged wide in a small window.
                .frame(minWidth: 320)
                .navigationTitle(store.isDirty ? L("%@ — Edited", store.title) : store.title)
                // Inside the detail column the inspector sits below a toolbar that spans to the window's edge (#328).
                .inspector(isPresented: $store.showingInspector) {
                    InspectorPanel(store: store).inspectorColumnWidth(min: 260, ideal: 300, max: 520)
                }
                .toolbar { toolbar }
        }
        .storeAlert(store)
        .sheet(item: $store.sqlExport) { ExportSQLSheet(export: $0) }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button { store.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                .help(L("Zoom Out (⌘−)")).accessibilityLabel(L("Zoom Out"))
            ZoomLabel(indicator: store.zoomIndicator) { store.zoom(1) }
            Button { store.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                .help(L("Zoom In (⌘+)")).accessibilityLabel(L("Zoom In"))
            Button { store.fitAll() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                .help(L("Fit All (⌘0)")).accessibilityLabel(L("Fit All"))
            Button { store.playPrototype() } label: { Image(systemName: "play.fill") }
                .help(L("Play Prototype (⌥⌘↩)")).accessibilityLabel(L("Play Prototype"))
            Menu {
                Picker(L("Appearance"), selection: $store.theme) {
                    Text(L("System")).tag("system")
                    Text(L("Light")).tag("light")
                    Text(L("Dark")).tag("dark")
                }
            } label: {
                // A toolbar menu takes its accessibility title from the image, which is the symbol name unless described (#174).
                Image(nsImage: NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: L("Appearance"))!)
            }
            .help(L("Appearance")).accessibilityLabel(L("Appearance"))
            Toggle(isOn: $store.showingInspector) { Image(systemName: "sidebar.right") }
                .help(L("Inspector (⌥⌘I)")).accessibilityLabel(L("Inspector")).keyboardShortcut("i", modifiers: [.command, .option])
        }
    }
}

/// The left sidebar: the layers panel or the shape library.
private struct Sidebar: View {
    @ObservedObject var store: FudehandStore

    var body: some View {
        VStack(spacing: 0) {
            Picker(L("Sidebar"), selection: $store.sidebarTab) {
                Text(L("Layers")).tag(SidebarTab.layers)
                Text(L("Shapes")).tag(SidebarTab.shapes)
            }
            .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
            switch store.sidebarTab {
            case .layers: LayersPanel(store: store)
            case .shapes: ShapeLibraryPanel { store.insertShape($0) }
            }
        }
    }
}

/// Shows the find bar while it is open; observes the find bar itself so opening it does not redraw the workspace.
private struct FindOverlay: View {
    let store: FudehandStore
    @ObservedObject var find: FindModel

    var body: some View {
        if find.isOpen { FindBar(store: store, find: find).padding(12) }
    }
}

private struct ZoomLabel: View {
    @ObservedObject var indicator: ZoomIndicator
    let action: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale // Re-render when the UI language changes.
        Button("\(Int((indicator.scale * 100).rounded()))%", action: action)
            .monospacedDigit().frame(minWidth: 44).help(L("Actual Size (⌘1)"))
    }
}
