import AppKit
import FudehandCore
import SwiftUI

/// The image sequence of an image layer in the properties panel: its images with the time each one stays, in playing order.
struct ImageSequenceEditor: View {
    @ObservedObject var store: FudehandStore
    let node: DesignNode
    let image: DesignImage

    private func change(_ name: String, _ edit: @escaping (inout ImageSequence) -> Void) {
        store.updateNode(node.id, name) { node in
            guard var next = node.image?.sequence else { return }
            edit(&next)
            node.image?.sequence = next
        }
    }

    var body: some View {
        Divider()
        if let sequence = image.sequence {
            Text(L("Image Sequence")).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(sequence.items.indices, id: \.self) { index in row(index, sequence.items) }
                }
            }
            .frame(height: min(CGFloat(sequence.items.count) * (InspectorMetrics.fieldHeight + 4) - 4, 224))
            Toggle(L("Loop"), isOn: Binding(get: { sequence.loop }, set: { loop in change("Change Image Sequence") { $0.loop = loop } }))
            Button(L("Add Images…")) { addImages() }
            Button(L("Remove Image Sequence")) { store.updateNode(node.id, "Remove Image Sequence") { $0.image?.sequence = nil } }
        } else {
            Button(L("Add Images…")) { addImages() }
            Text(L("During playback, shows several images in turn, from image files or an animated GIF."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ index: Int, _ items: [ImageSequence.Item]) -> some View {
        HStack(spacing: InspectorMetrics.gap) {
            SequenceThumbnail(data: items[index].data).accessibilityLabel(L("Image %d", index + 1))
            // In milliseconds: GIF frames last hundredths of a second, and the field shows one decimal.
            NumberField(label: L("Duration of image %d (ms)", index + 1), caption: "\(index + 1)",
                        value: (items[index].duration * 10_000).rounded() / 10) { milliseconds in
                change("Change Image Duration") { sequence in
                    guard sequence.items.indices.contains(index) else { return }
                    sequence.items[index].duration = min(max(milliseconds / 1000, ImageSequence.durations.lowerBound), ImageSequence.durations.upperBound)
                }
            }
            Text(L("ms|milliseconds")).font(.system(size: 11)).foregroundStyle(.secondary).accessibilityHidden(true)
            RemoveButton(label: L("Remove image %d", index + 1)) {
                change("Remove Image") { if $0.items.count > 1, $0.items.indices.contains(index) { $0.items.remove(at: index) } }
            }
            .disabled(items.count == 1)
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button(L("Move Up")) { move(index, by: -1) }.disabled(index == 0)
            Button(L("Move Down")) { move(index, by: 1) }.disabled(index == items.count - 1)
        }
    }

    private func move(_ index: Int, by offset: Int) {
        change("Reorder Images") { sequence in
            guard sequence.items.indices.contains(index), sequence.items.indices.contains(index + offset) else { return }
            sequence.items.swapAt(index, index + offset)
        }
    }

    /// Adds the chosen files in the order of their names, as Finder sorts them (frame 2 before frame 10).
    private func addImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .svg, .gif]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        var images: [Data] = []
        for url in panel.urls.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            guard let data = try? Data(contentsOf: url), DesignRenderer.imageSize(data) != nil else {
                store.alert = L("Could not read image: %@", url.lastPathComponent)
                return
            }
            images.append(data)
        }
        store.addSequenceImages(node.id, images)
    }
}

/// A small picture of one image of a sequence, drawn once per image.
private struct SequenceThumbnail: View {
    let data: Data
    @State private var thumbnail: NSImage?

    var body: some View {
        ZStack {
            if let thumbnail { Image(nsImage: thumbnail).resizable().scaledToFit() }
        }
        .frame(width: InspectorMetrics.fieldHeight, height: InspectorMetrics.fieldHeight)
        .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
        .accessibilityElement()
        .onAppear { thumbnail = NSImage(data: data) }
        .onChange(of: data) { _, next in thumbnail = NSImage(data: next) }
    }
}
