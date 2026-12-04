extension DesignNode {
    /// The rectangle this node and its visible descendants can paint into, in the node's own coordinates (its top-left corner
    /// is 0, 0), drop shadows and layer blurs included; nil when a 3D transform or a perspective can put pixels anywhere. A
    /// frame that clips its content keeps its children inside its own rectangle. Effects that draw inside the shape (inner
    /// shadows, noise, textures, glass, background blurs, shaders) add nothing.
    public var paintBounds: Rect? {
        var minX = 0.0, minY = 0.0, maxX = width, maxY = height
        if let shape, shape.rotation != 0 {
            let box = shape.outline(width: width, height: height).fill.boundingBoxOfPath
            if !box.isNull { (minX, minY, maxX, maxY) = (min(minX, box.minX), min(minY, box.minY), max(maxX, box.maxX), max(maxY, box.maxY)) }
        }
        let overflow = textOverflow
        (minX, minY, maxX, maxY) = (minX - overflow, minY - overflow, maxX + overflow, maxY + overflow)
        if !(type == .frame && clipsContent) {
            for child in children where child.visible {
                guard let painted = child.paintBounds else { return nil }
                minX = min(minX, child.x + painted.minX)
                minY = min(minY, child.y + painted.minY)
                maxX = max(maxX, child.x + painted.maxX)
                maxY = max(maxY, child.y + painted.maxY)
            }
        }
        if let connector = connector, let painted = ConnectorPath.paintBounds(connector, strokeWidth: stroke?.width ?? 0) {
            minX = min(minX, painted.minX); minY = min(minY, painted.minY)
            maxX = max(maxX, painted.maxX); maxY = max(maxY, painted.maxY)
        }
        // Layer blurs are applied to the node with its drop shadows (`EffectLayers`), so they reach out from the shadows.
        var shadow = 0.0, blur = 0.0
        for effect in effects where effect.visible {
            switch effect.type {
            case .transform3D, .perspective:
                return nil
            // A Gaussian with standard deviation radius / 2 fades out within 1.5 × radius; 2 × radius leaves a margin.
            case .dropShadow:
                shadow = max(shadow, abs(effect.x) + abs(effect.y) + abs(effect.spread) + 2 * effect.radius)
            case .layerBlur:
                blur = max(blur, 2 * effect.radius)
            case .innerShadow, .backgroundBlur, .noise, .texture, .glass, .shader:
                break
            }
        }
        let reach = shadow + blur
        return Rect(x: minX - reach, y: minY - reach, width: maxX - minX + 2 * reach, height: maxY - minY + 2 * reach)
    }

    /// At most how far a shape's text can reach past the shape: the text is not measured here, so every character is taken to be
    /// as wide as the font is tall and every line but the last of a paragraph as at least half full.
    private var textOverflow: Double {
        guard let shape, let text, !text.content.isEmpty else { return 0 }
        let outline = shape.outline(width: width, height: height)
        let area = outline.textArea
        let (length, depth) = outline.textSideways ? (area.height, area.width) : (area.width, area.height)
        let perLine = max(1, length / text.fontSize)
        let lines = text.content.split(separator: "\n", omittingEmptySubsequences: false).reduce(0.0) { $0 + 1 + (2 * Double($1.count) / perLine).rounded(.down) }
        return max(0, (lines * text.fontSize * 1.5 * max(1, text.lineHeight ?? 1) - depth) / 2)
    }
}
