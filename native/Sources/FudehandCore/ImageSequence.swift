import Foundation
import ImageIO

/// An image layer's image sequence: pictures shown one after another during playback, each for its own time. The canvas and
/// snapshots show the first one, which is also the layer's `DesignImage.data`.
public struct ImageSequence: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        /// Raw PNG, JPEG, or SVG bytes; saved in files as base64. The frames of an animated GIF are kept as PNG.
        public var data: Data
        /// Seconds it stays.
        public var duration: Double
        public init(data: Data, duration: Double = ImageSequence.defaultDuration) { self.data = data; self.duration = duration }
    }

    public var items: [Item]
    /// Whether it starts over after the last item; otherwise the last item stays.
    public var loop: Bool

    public init(items: [Item], loop: Bool = true) { self.items = items; self.loop = loop }

    public static let defaultDuration = 0.1
    public static let durations = 0.02...3600.0
    public static let maximumItems = 240
    /// All items together: the bytes of their files, and the pixels of their bitmaps (4 bytes each while playing).
    public static let maximumBytes = 20 << 20
    public static let maximumPixels = 64 << 20

    /// A layer's sequence in a playback, and when it started.
    public struct Run: Equatable {
        public let sequence: ImageSequence
        public let start: Double
    }

    /// The sequences of the visible image layers in `node` (itself included), by layer id. Hidden layers and everything in them do
    /// not play. Like text sequences, they start at `start`, or later when their layer or one holding it was shown only then
    /// (`shown`, by layer id).
    public static func runs(in node: DesignNode, start: Double, shown: [String: Double] = [:]) -> [String: Run] {
        guard node.visible else { return [:] }
        let start = max(start, shown[node.id] ?? start)
        var result: [String: Run] = [:]
        if let sequence = node.image?.sequence { result[node.id] = Run(sequence: sequence, start: start) }
        for child in node.children { result.merge(runs(in: child, start: start, shown: shown)) { $1 } }
        return result
    }

    /// Whether `node` holds a sequence, shown or not.
    static func containsSequences(_ node: DesignNode) -> Bool {
        node.image?.sequence != nil || node.children.contains(where: containsSequences)
    }

    // MARK: GIF

    public static func isAnimatedGIF(_ data: Data) -> Bool { (gifFrames(data) ?? 1) > 1 }

    /// How many frames a GIF holds; nil for anything else.
    static func gifFrames(_ data: Data) -> Int? {
        gif(data).map(CGImageSourceGetCount)
    }

    /// Whether an animated GIF plays only once instead of over and over.
    static func playsOnce(_ data: Data) -> Bool {
        // ImageIO reports a still GIF as playing once, too.
        guard let source = gif(data), CGImageSourceGetCount(source) > 1, let properties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else { return false }
        return gif[kCGImagePropertyGIFLoopCount] as? Int == 1
    }

    /// The frames of a GIF as full pictures with their durations; nil when one cannot be read. As in web browsers, a frame that
    /// asks for 0.01 s or less stays 0.1 s.
    static func items(ofGIF data: Data) -> [Item]? {
        guard let source = gif(data) else { return nil }
        var items: [Item] = []
        for index in 0..<CGImageSourceGetCount(source) {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let delay = (properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
            let png = NSMutableData()
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
                  let destination = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            items.append(Item(data: png as Data, duration: delay < 0.015 ? defaultDuration : delay))
        }
        return items
    }

    private static func gif(_ data: Data) -> CGImageSource? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetType(source) as String? == "com.compuserve.gif",
              CGImageSourceGetCount(source) > 0 else { return nil }
        return source
    }

    /// The pixels of a bitmap, every frame of a GIF counted; 0 for an SVG, which is drawn at the size it is shown.
    static func pixels(_ data: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int else { return 0 }
        return width * height * (gifFrames(data) ?? 1)
    }
}
