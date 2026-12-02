import Testing
@testable import FudehandCore

// The Chinese in this file is deliberate: keywords of every language find a template whatever the UI language is.
@Test(arguments: [
    ("Mind Map", "思维导图"), ("Mind Map", "mind map"), ("Mind Map", "心智圖"),
    ("Concept Map", "概念图"), ("Concept Map", "concept"),
    ("Basic Flowchart", "流程图"), ("Basic Flowchart", "flowchart"),
    ("Sequence Flow", "时序"), ("Sequence Flow", "swimlane"),
    ("E-commerce ER Model", "ERD"), ("E-commerce ER Model", "数据库"),
    ("Mind Map", "brainstorm"), ("Mind Map", "心智图"), ("Sequence Flow", "sequence diagram"), ("Sequence Flow", "swim lane"),
    ("Sequence Flow", "循序圖"), ("E-commerce ER Model", "ER diagram"), ("E-commerce ER Model", "entity relationship diagram"),
    ("E-commerce ER Model", "ER图"), ("E-commerce ER Model", "ER圖"), ("E-commerce ER Model", "实体关系图"), ("E-commerce ER Model", "ecommerce"),
    // Found by its description only.
    ("Concept Map", "core topic"),
])
func templateIsFoundByKeywordsOfEveryLanguage(name: String, query: String) {
    #expect(TemplateCatalog.matches(name, query: query))
}

@Test(arguments: ["Mind Map", "Concept Map", "Basic Flowchart", "Sequence Flow", "E-commerce ER Model"], ["diagram", "图表", "圖表"])
func everyDiagramTemplateIsFoundAsADiagram(name: String, query: String) {
    #expect(TemplateCatalog.matches(name, query: query))
}

@Test func templateSearchIgnoresCaseAccentsAndSurroundingSpaces() {
    #expect(TemplateCatalog.matches("Mind Map", query: "  MÍND map "))
    #expect(!TemplateCatalog.matches("Mind Map", query: "ERD"))
    #expect(!TemplateCatalog.matches("Dashboard", query: "思维导图"))
}

@Test func blankTemplateQueryMatchesEverything() {
    #expect(TemplateCatalog.matches("Mind Map", query: ""))
    #expect(TemplateCatalog.matches("Brand Kit 2027", query: "  \n"))
}

@Test func templateWithoutAnEntryIsFoundByItsFileName() {
    #expect(TemplateCatalog.matches("Brand Kit 2027", query: "brand kit"))
    #expect(!TemplateCatalog.matches("Brand Kit 2027", query: "mind map"))
    #expect(TemplateCatalog.description(of: "Brand Kit 2027") == nil)
}

@Test func templateDescriptionsAndKeywordsAreLocalized() {
    for (name, details) in TemplateCatalog.details {
        for key in [name, details.description, details.keywords] {
            for language in AppLanguage.allCases {
                #expect(L10n.table(language)[key]?.isEmpty == false, "\(language.rawValue): \(key)")
            }
        }
    }
    #expect(TemplateCatalog.description(of: "Mind Map") != nil)
}
