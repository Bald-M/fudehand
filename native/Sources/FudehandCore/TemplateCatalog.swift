import Foundation

/// The bundled templates' descriptions and search keywords, and the search rules the launch window and the
/// `list_templates` control command share (#268). Templates are the `.fudehand` files; one without an entry here
/// has no description and is found by its file name.
public enum TemplateCatalog {
    /// String-table keys.
    public struct Details: Sendable {
        public var description: String
        public var keywords: String
    }

    /// By template name.
    public static let details: [String: Details] = [
        "Mind Map": Details(description: "A central topic with colored branches on both sides",
            keywords: "mindmap, brainstorm, ideas, branches, diagram"),
        "Concept Map": Details(description: "A core topic with a themed area in each direction",
            keywords: "concepts, topics, relationships, diagram"),
        "Basic Flowchart": Details(description: "Start, process, decision, and end",
            keywords: "flow chart, process, decision, steps, diagram"),
        "Sequence Flow": Details(description: "User, front end, and service lanes and the messages between them",
            keywords: "sequence diagram, swimlane, swim lane, interaction, API"),
        "E-commerce ER Model": Details(description: "Users, orders, and products as entity tables with their relationships",
            keywords: "ERD, ER diagram, entity relationship diagram, ecommerce, database, schema, tables"),
        "Mobile App": Details(description: "A phone screen with the design foundations",
            keywords: "phone, iOS, app screen"),
        "Web Page": Details(description: "A web page with the design foundations",
            keywords: "website, landing page, desktop"),
        "Dashboard": Details(description: "A data dashboard with the design foundations",
            keywords: "data, analytics, charts, admin"),
    ]

    /// The template's description in the current UI language.
    public static func description(of name: String) -> String? {
        details[name].map { L($0.description) }
    }

    /// Whether the name, description, or keywords contain the trimmed query in any UI language, ignoring case and
    /// accents, so a template is found by a word of one language while the UI is in another. A blank query matches.
    public static func matches(_ name: String, query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        let keys = [name] + (details[name].map { [$0.description, $0.keywords] } ?? [])
        return AppLanguage.allCases.contains { language in
            keys.contains {
                L10n.string($0, language: language).range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }
}
