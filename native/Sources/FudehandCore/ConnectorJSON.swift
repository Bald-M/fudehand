import Foundation

/// Connectors in JSON (see `DesignJSON`).
extension DesignJSON {
    static func connector(_ reader: Reader) throws -> DesignConnector {
        try reader.checkKeys(["start", "end", "routing", "cornerRadius", "waypoints", "dash", "double", "labels", "jump", "route"])
        let style = ConnectorStyle()
        func end(_ key: String, marker: ConnectorMarker) throws -> ConnectorEnd {
            guard let end = try reader.child(key) else { throw reader.fail("missing \(reader.name(key))") }
            try end.checkKeys(["x", "y", "node", "anchor", "position", "field", "side", "marker", "markerSize"])
            var value = ConnectorEnd(point: try point(end, default: 0), marker: try end.choice("marker", default: marker),
                                     markerSize: try end.number("markerSize", default: style.endMarkerSize, min: ConnectorEnd.markerSizes.lowerBound,
                                                                max: ConnectorEnd.markerSizes.upperBound))
            guard end.value("node") != nil else {
                for key in ["anchor", "position", "field"] where end.value(key) != nil { throw end.fail("\(end.name(key)) needs \(end.name("node"))") }
                if end.value("side") != nil { value.side = try end.choice("side", default: .right) }
                return value
            }
            let node = try end.string("node")
            guard !node.isEmpty else { throw end.fail("\(end.name("node")) must be a non-empty layer id") }
            if end.value("field") != nil {
                guard end.value("anchor") == nil, end.value("position") == nil else { throw end.fail("\(end.path) takes one of anchor, position, and field") }
                let field = try end.string("field")
                guard !field.isEmpty else { throw end.fail("\(end.name("field")) must be a non-empty field id") }
                var side: ConnectorSide?
                if end.value("side") != nil {
                    let value: ConnectorSide = try end.choice("side", default: .right)
                    guard value.isHorizontal else { throw end.fail("\(end.name("side")) of an end on a field must be left or right; got \(value.rawValue)") }
                    side = value
                }
                value.attachment = .field(node, field, side)
                return value
            }
            if end.value("side") != nil { throw end.fail("\(end.name("side")) is only for a free end or an end on a field") }
            switch (try end.child("anchor"), end.value("position")) {
            case (nil, nil): value.attachment = .smart(node)
            case (let anchor?, nil):
                try anchor.checkKeys(["x", "y"])
                // Outside 0–1 where a rotated shape reaches past its rectangle.
                value.attachment = .fixed(node, Point(x: try anchor.number("x"), y: try anchor.number("y")))
            case (nil, _?): value.attachment = .line(node, try end.number("position", min: 0, max: 1))
            default: throw end.fail("\(end.path) takes anchor or position, not both")
            }
            return value
        }
        var connector = DesignConnector(start: try end("start", marker: style.startMarker), end: try end("end", marker: style.endMarker))
        connector.routing = try reader.choice("routing", default: style.routing)
        connector.cornerRadius = try reader.number("cornerRadius", default: 0, min: 0)
        connector.waypoints = try points(reader, "waypoints")
        connector.dash = try dash(reader)
        connector.isDouble = try reader.bool("double", default: false)
        if reader.value("jump") != nil { connector.jump = try reader.choice("jump", default: .none) }
        connector.labels = try objects(reader, "labels").map { label in
            try label.checkKeys(["text", "position", "placement", "fontSize", "color"])
            let text = try label.string("text")
            return ConnectorLabel(text: text, position: try label.number("position", default: 0.5, min: 0, max: 1),
                                  placement: try label.choice("placement", default: .center),
                                  fontSize: try label.number("fontSize", default: 12, min: 1),
                                  color: try label.color("color", default: .black)!)
        }
        connector.geometry.route = try points(reader, "route")
        return connector
    }

    /// An end given another `node`, `anchor`, or `position` drops what belonged to its old attachment, so it can be reattached and
    /// freed without clearing each field.
    static func replacingAttachments(_ changes: [String: Any]) -> [String: Any] {
        var changes = changes
        guard var connector = changes["connector"] as? [String: Any] else { return changes }
        for key in ["start", "end"] {
            guard var end = connector[key] as? [String: Any] else { continue }
            func clear(_ names: [String]) { for name in names where end[name] == nil { end[name] = NSNull() } }
            if end["node"] is NSNull { clear(["anchor", "position", "field"]) } else if end["node"] != nil { clear(["side", "anchor", "position", "field"]) }
            if end["anchor"] is [String: Any] { clear(["position", "field", "side"]) } else if end["position"] is NSNumber { clear(["anchor", "field", "side"]) }
            else if end["field"] is String { clear(["anchor", "position"]) } else if end["field"] is NSNull { clear(["side"]) }
            connector[key] = end
        }
        changes["connector"] = connector
        return changes
    }

    private static func point(_ reader: Reader, default fallback: Double? = nil) throws -> Point {
        Point(x: try reader.number("x", default: fallback), y: try reader.number("y", default: fallback))
    }

    private static func objects(_ reader: Reader, _ key: String) throws -> [Reader] {
        guard let raw = reader.value(key) else { return [] }
        guard let list = raw as? [Any], let objects = list as? [[String: Any]] else { throw reader.fail("\(reader.name(key)) must be an array of objects") }
        return objects.enumerated().map { Reader(object: $1, owner: reader.owner, path: "\(reader.name(key))[\($0)]") }
    }

    private static func points(_ reader: Reader, _ key: String) throws -> [Point] {
        try objects(reader, key).map { item in
            try item.checkKeys(["x", "y"])
            return try point(item)
        }
    }

    private static func dash(_ reader: Reader) throws -> [Double] {
        guard let raw = reader.value("dash") else { return [] }
        let fail = reader.fail("\(reader.name("dash")) must be an array of at most \(DesignConnector.maximumDashes) non-negative numbers that are not all 0")
        guard let list = raw as? [Any], list.count <= DesignConnector.maximumDashes else { throw fail }
        let values = try list.map { item -> Double in
            guard let number = item as? NSNumber, !isBool(number), (0...maximumMagnitude).contains(number.doubleValue) else { throw fail }
            return number.doubleValue
        }
        if !values.isEmpty, values.allSatisfy({ $0 == 0 }) { throw fail }
        return values
    }

    static func connectorObject(_ connector: DesignConnector) -> [String: Any] {
        func object(_ point: Point) -> [String: Any] { ["x": point.x, "y": point.y] }
        func end(_ end: ConnectorEnd) -> [String: Any] {
            var value = object(end.point)
            value["marker"] = end.marker.rawValue
            value["markerSize"] = end.markerSize
            if let side = end.side, end.attachment == nil { value["side"] = side.rawValue }
            if let attachment = end.attachment { value["node"] = attachment.node }
            if case .fixed(_, let anchor) = end.attachment { value["anchor"] = object(anchor) }
            if case .line(_, let position) = end.attachment { value["position"] = position }
            if case .field(_, let field, let side) = end.attachment {
                value["field"] = field
                if let side { value["side"] = side.rawValue }
            }
            return value
        }
        var value: [String: Any] = ["start": end(connector.start), "end": end(connector.end), "routing": connector.routing.rawValue]
        if connector.cornerRadius != 0 { value["cornerRadius"] = connector.cornerRadius }
        if !connector.waypoints.isEmpty { value["waypoints"] = connector.waypoints.map(object) }
        if !connector.dash.isEmpty { value["dash"] = connector.dash }
        if connector.isDouble { value["double"] = true }
        if !connector.labels.isEmpty {
            value["labels"] = connector.labels.map { label -> [String: Any] in
                ["text": label.text, "position": label.position, "placement": label.placement.rawValue, "fontSize": label.fontSize, "color": label.color.hex]
            }
        }
        if let jump = connector.jump { value["jump"] = jump.rawValue }
        if !connector.geometry.route.isEmpty { value["route"] = connector.geometry.route.map(object) }
        return value
    }

    /// Reads a document's connector style; fields left out keep those of `base`.
    public static func connectorStyle(_ object: [String: Any], over base: ConnectorStyle) throws -> ConnectorStyle {
        try connectorStyle(Reader(object: object, owner: "document", path: "connectorStyle"), over: base)
    }

    static func connectorStyle(_ reader: Reader, over base: ConnectorStyle = ConnectorStyle()) throws -> ConnectorStyle {
        try reader.checkKeys(["stroke", "routing", "cornerRadius", "dash", "double", "startMarker", "startMarkerSize", "endMarker", "endMarkerSize"])
        var style = base
        if let stroke = try reader.child("stroke") {
            try stroke.checkKeys(["color", "width"])
            style.stroke = DesignStroke(color: try stroke.color("color", default: base.stroke.color)!,
                                        width: try stroke.number("width", default: base.stroke.width, min: 0))
        }
        let sizes = ConnectorEnd.markerSizes
        style.routing = try reader.choice("routing", default: base.routing)
        style.cornerRadius = try reader.number("cornerRadius", default: base.cornerRadius, min: 0)
        if reader.value("dash") != nil { style.dash = try dash(reader) }
        style.isDouble = try reader.bool("double", default: base.isDouble)
        style.startMarker = try reader.choice("startMarker", default: base.startMarker)
        style.startMarkerSize = try reader.number("startMarkerSize", default: base.startMarkerSize, min: sizes.lowerBound, max: sizes.upperBound)
        style.endMarker = try reader.choice("endMarker", default: base.endMarker)
        style.endMarkerSize = try reader.number("endMarkerSize", default: base.endMarkerSize, min: sizes.lowerBound, max: sizes.upperBound)
        return style
    }

    public static func connectorStyleObject(_ style: ConnectorStyle) -> [String: Any] {
        ["stroke": ["color": style.stroke.color.hex, "width": style.stroke.width], "routing": style.routing.rawValue, "cornerRadius": style.cornerRadius,
         "dash": style.dash, "double": style.isDouble, "startMarker": style.startMarker.rawValue, "startMarkerSize": style.startMarkerSize,
         "endMarker": style.endMarker.rawValue, "endMarkerSize": style.endMarkerSize]
    }

    /// A layer to create, its connectors filled with the document's connector style where they say nothing; between two entity
    /// tables, those of `document` and those created along, with the style of an entity relation.
    public static func fillingConnectorStyle(_ object: [String: Any], in document: DesignDocument) -> [String: Any] {
        var tables = Set<String>()
        document.forEach { if $0.type == .entityTable { tables.insert($0.id) } }
        func collect(_ object: [String: Any]) {
            if object["type"] as? String == NodeType.entityTable.rawValue, let id = object["id"] as? String { tables.insert(id) }
            for child in object["children"] as? [Any] ?? [] { if let child = child as? [String: Any] { collect(child) } }
        }
        collect(object)
        return fillingConnectorStyle(object, document.connectorStyle, tables: tables)
    }

    static func fillingConnectorStyle(_ object: [String: Any], _ style: ConnectorStyle, tables: Set<String> = []) -> [String: Any] {
        var object = object
        if object["type"] as? String == NodeType.connector.rawValue, var connector = object["connector"] as? [String: Any] {
            func fill(_ target: inout [String: Any], _ key: String, _ value: Any) { if target[key] == nil || target[key] is NSNull { target[key] = value } }
            func joinsTable(_ key: String) -> Bool { ((connector[key] as? [String: Any])?["node"] as? String).map(tables.contains) ?? false }
            let defaults = connectorStyleObject(joinsTable("start") && joinsTable("end") ? style.entityRelation : style)
            for key in ["routing", "cornerRadius", "dash", "double"] { fill(&connector, key, defaults[key]!) }
            for key in ["start", "end"] {
                guard var end = connector[key] as? [String: Any] else { continue }
                fill(&end, "marker", defaults["\(key)Marker"]!)
                fill(&end, "markerSize", defaults["\(key)MarkerSize"]!)
                connector[key] = end
            }
            object["connector"] = connector
            fill(&object, "stroke", defaults["stroke"]!)
        }
        if let children = object["children"] as? [Any] {
            object["children"] = children.map { ($0 as? [String: Any]).map { fillingConnectorStyle($0, style, tables: tables) } ?? $0 }
        }
        return object
    }
}
