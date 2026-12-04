import Foundation
import Testing
@testable import FudehandCore

@Suite struct ComponentSyncTests {
    private static let red = DesignColor(r: 1, g: 0, b: 0)
    private static let blue = DesignColor(r: 0, g: 0, b: 1)
    private static let green = DesignColor(r: 0, g: 1, b: 0)

    /// Main component `m` (a frame with text child `t`) and an instance `i` of it at x 300.
    private func componentFixture() -> DesignDocument {
        var main = DesignNode(id: "m", type: .frame, name: "Button", width: 200, height: 60)
        main.component = true
        main.fill = Self.red
        var label = DesignNode(id: "t", type: .text, name: "Label", x: 16, y: 20, width: 100, height: 20)
        label.text = DesignText(content: "OK")
        main.children = [label]
        var existing: Set<String> = ["m", "t", "i"]
        var instance = ComponentSync.makeInstance(of: main, existing: &existing)
        instance.id = "i"
        instance.x = 300
        return DesignDocument(nodes: [main, instance])
    }

    /// Applies `change` to `document`, then reconciles it against the document before the change.
    private func edit(_ document: DesignDocument, _ change: (inout DesignDocument) -> Void) -> DesignDocument {
        var next = document
        change(&next)
        ComponentSync.reconcile(old: document, new: &next)
        return next
    }

    private func instance(_ document: DesignDocument) -> DesignNode { document.node("i")! }

    @Test func makeInstanceMirrorsComponent() {
        let document = componentFixture()
        let main = document.node("m")!
        let root = instance(document)
        #expect(root.instance == "m")
        #expect(root.source == "m")
        #expect(!root.component)
        #expect(root.overrides.isEmpty)
        #expect(ComponentProperty.changed(main, root) == ["x"])
        let child = root.children[0]
        #expect(child.id != "t")
        #expect(child.source == "t")
        #expect(child.instance == nil)
        #expect(ComponentProperty.changed(main.children[0], child).isEmpty)
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    @Test func fillChangePropagates() {
        let document = edit(componentFixture()) { $0.update(at: [0]) { $0.fill = Self.blue } }
        #expect(instance(document).fill == Self.blue)
        #expect(instance(document).overrides.isEmpty)
    }

    @Test func textContentOverrideSurvives() {
        var document = edit(componentFixture()) { $0.update(at: [1, 0]) { $0.text?.content = "Go" } }
        #expect(instance(document).children[0].overrides == ["text.content"])
        document = edit(document) {
            $0.update(at: [0, 0]) { $0.text?.content = "Yes"; $0.text?.color = Self.green }
        }
        let label = instance(document).children[0]
        #expect(label.text?.content == "Go")
        #expect(label.text?.color == Self.green)
        #expect(label.overrides == ["text.content"])
    }

    @Test func editEqualToMainRemovesOverride() {
        var document = edit(componentFixture()) { $0.update(at: [1, 0]) { $0.text?.content = "Go" } }
        document = edit(document) { $0.update(at: [1, 0]) { $0.text?.content = "OK" } }
        #expect(instance(document).children[0].overrides.isEmpty)
        #expect(instance(document).children[0].text?.content == "OK")
    }

    @Test func rootPositionNeverSyncedOrOverridden() {
        var document = edit(componentFixture()) { $0.update(at: [1]) { $0.x = 500; $0.y = 40 } }
        #expect(instance(document).overrides.isEmpty)
        document = edit(document) { $0.update(at: [0]) { $0.x = 50; $0.y = 70; $0.fill = Self.blue } }
        let root = instance(document)
        #expect(root.x == 500 && root.y == 40)
        #expect(root.fill == Self.blue)
        #expect(root.overrides.isEmpty)
    }

    @Test func childAddedRemovedReordered() {
        let before = componentFixture()
        var document = edit(before) {
            $0.update(at: [0]) { $0.children.insert(DesignNode(id: "a", type: .rectangle), at: 0) }
        }
        var root = instance(document)
        #expect(root.children.map(\.source) == ["a", "t"])
        let added = root.children[0]
        #expect(added.id != "a" && !before.allIDs().contains(added.id))
        let labelID = root.children[1].id
        #expect(labelID == instance(before).children[0].id)

        document = edit(document) { $0.update(at: [0]) { $0.children.reverse() } }
        root = instance(document)
        #expect(root.children.map(\.source) == ["t", "a"])
        #expect(root.children.map(\.id) == [labelID, added.id])

        document = edit(document) { $0.update(at: [0]) { $0.children.removeAll { $0.id == "t" } } }
        root = instance(document)
        #expect(root.children.map(\.id) == [added.id])
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    /// Main component `m` with frame `g` (holding `s`, itself holding `d`) and `r`, and an instance `i` of it whose `s` is blue
    /// and whose `d` is green.
    private func reparentFixture() -> DesignDocument {
        var main = DesignNode(id: "m", type: .frame, name: "Card", width: 200, height: 100)
        main.component = true
        var group = DesignNode(id: "g", type: .frame, name: "Group", x: 20, y: 10, width: 100, height: 60)
        var moved = DesignNode(id: "s", type: .frame, name: "Badge", x: 5, y: 5, width: 40, height: 30)
        moved.children = [DesignNode(id: "d", type: .rectangle, name: "Dot", width: 8, height: 8)]
        group.children = [moved]
        main.children = [group, DesignNode(id: "r", type: .rectangle, name: "Rule", y: 80, width: 50, height: 1)]
        var existing: Set<String> = ["m", "g", "s", "d", "r", "i"]
        var instance = ComponentSync.makeInstance(of: main, existing: &existing)
        instance.id = "i"
        instance.x = 300
        return edit(DesignDocument(nodes: [main, instance])) {
            $0.update(at: [1, 0, 0]) { $0.fill = Self.blue }
            $0.update(at: [1, 0, 0, 0]) { $0.fill = Self.green }
        }
    }

    @Test func reparentedLayerKeepsIDOverridesAndAnnotationsInOneUndoStep() throws {
        var editor = DesignEditor(document: reparentFixture(), measure: fakeMeasure)
        let layer = instance(editor.document).children[0].children[0]
        try editor.perform("Add Annotation") {
            try $0.addAnnotation(on: layer.id, x: 1, y: 1, text: "Note", author: .person)
        }
        let before = editor.document
        try editor.perform("Move Layer") { try $0.move("s", parent: "m", index: nil) }
        let root = instance(editor.document)
        #expect(root.children.map(\.source) == ["g", "r", "s"])
        #expect(root.children[0].children.isEmpty)
        let moved = try #require(root.children.last)
        #expect(moved.id == layer.id && moved.fill == Self.blue && moved.overrides == ["fill"])
        #expect(moved.x == 25 && moved.y == 15)
        #expect(moved.children.map(\.id) == layer.children.map(\.id))
        #expect(moved.children[0].fill == Self.green && moved.children[0].overrides == ["fill"])
        #expect(editor.document.annotations.map(\.node) == [layer.id])
        #expect(Set(editor.document.allIDs()).count == editor.document.nodeCount)
        let after = editor.document
        let undone = editor.undo()
        #expect(undone && editor.document == before)
        let redone = editor.redo()
        #expect(redone && editor.document == after)
    }

    @Test func reparentingWithOtherStructureChangesKeepsLayers() throws {
        let before = reparentFixture()
        let old = instance(before)
        let layer = old.children[0].children[0]
        // `s` goes into a new frame, its child `d` to the root, `r` moves to the front, `g` is deleted, and `n` is added.
        let document = edit(before) {
            $0.update(at: [0]) {
                var moved = $0.children[0].children[0]
                let child = moved.children.removeLast()
                moved.children = [DesignNode(id: "n", type: .ellipse)]
                var wrapper = DesignNode(id: "w", type: .frame, width: 80, height: 80)
                wrapper.children = [moved]
                $0.children = [$0.children[1], child, wrapper]
            }
        }
        let root = instance(document)
        #expect(root.children.map(\.source) == ["r", "d", "w"])
        #expect(root.children[0].id == old.children[1].id)
        #expect(root.children[1].id == layer.children[0].id)
        #expect(root.children[1].fill == Self.green && root.children[1].overrides == ["fill"])
        let moved = try #require(root.children[2].children.first)
        #expect(moved.id == layer.id && moved.fill == Self.blue && moved.overrides == ["fill"])
        #expect(moved.children.map(\.source) == ["n"])
        let fresh = Set([root.children[2].id, moved.children[0].id])
        #expect(fresh.isDisjoint(with: before.allIDs()) && fresh.isDisjoint(with: ["w", "n"]))
        #expect(document.node(old.children[0].id) == nil)
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    @Test func reparentingInNestedMainReachesOuterInstances() throws {
        let before = edit(nestedFixture()) {
            $0.update(at: [2, 0, 0]) { $0.text?.content = "I" }
        }
        let label = before.node("n")!.children[0].id
        let outer = before.node("ia")!.children[0].children[0].id
        let document = edit(before) {
            $0.update(at: [0]) {
                var wrapper = DesignNode(id: "w", type: .frame, width: 30, height: 30)
                wrapper.children = $0.children
                $0.children = [wrapper]
            }
        }
        #expect(document.node("n")!.children[0].children.map(\.id) == [label])
        let copy = try #require(document.node("ia")!.children[0].children[0].children.first)
        #expect(copy.id == outer && copy.source == label)
        #expect(copy.text?.content == "I" && copy.overrides == ["text.content"])
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    @Test func replaceColorEverywhereLeavesInstancesFollowing() {
        var document = edit(componentFixture()) {
            $0.update(at: [0]) { $0.fill = Self.blue }
            $0.update(at: [1]) { $0.fill = Self.blue }
        }
        #expect(instance(document).overrides.isEmpty)
        document = edit(document) { $0.update(at: [0]) { $0.fill = Self.green } }
        #expect(instance(document).fill == Self.green)
    }

    @Test func unchangedDocumentIsReturnedAsIs() {
        var frame = DesignNode(id: "f", type: .frame)
        frame.children = [DesignNode(id: "r", type: .rectangle)]
        let document = DesignDocument(nodes: [frame, DesignNode(id: "g", type: .rectangle)])
        let counter = ComponentSync.SyncCounter()
        ComponentSync.$syncCount.withValue(counter) {
            var next = document
            next.update(at: [0, 0]) { $0.fill = Self.blue }
            let changed = next.nodes
            let storage = (Self.storage(next.nodes), Self.storage(next.nodes[0].children))
            ComponentSync.reconcile(old: document, new: &next)
            #expect(next.nodes == changed)
            // No mutable access: the changed path's arrays were not copied.
            #expect(Self.storage(next.nodes) == storage.0)
            #expect(Self.storage(next.nodes[0].children) == storage.1)

            var same = document
            ComponentSync.reconcile(old: document, new: &same)
            #expect(same == document)
        }
        #expect(counter.count == 0)
    }

    private static func storage(_ nodes: [DesignNode]) -> UnsafeRawPointer? {
        nodes.withUnsafeBufferPointer { $0.baseAddress.map(UnsafeRawPointer.init) }
    }

    @Test func mainChildMovePropagates() {
        let document = edit(componentFixture()) { $0.update(at: [0, 0]) { $0.x = 40 } }
        let root = instance(document)
        #expect(root.children[0].x == 40)
        #expect(root.children[0].overrides.isEmpty && root.overrides.isEmpty)
        #expect(root.x == 300)
    }

    @Test func instanceChildMoveBecomesOverride() {
        var document = edit(componentFixture()) { $0.update(at: [1, 0]) { $0.x = 40 } }
        #expect(instance(document).children[0].overrides == ["x"])
        document = edit(document) { $0.update(at: [0, 0]) { $0.y = 33 } }
        let label = instance(document).children[0]
        #expect(label.x == 40 && label.y == 33)
        #expect(label.overrides == ["x"])
    }

    @Test func resetWholeObjectAndFieldOverrides() throws {
        let document = edit(componentFixture()) {
            $0.update(at: [1, 0]) { $0.text?.content = "Go"; $0.text?.color = Self.green }
        }
        let main = try #require(document.node("m"))
        var label = instance(document).children[0]
        ComponentSync.resetOverrides(&label, in: instance(document), component: main, properties: ["text"])
        #expect(label.overrides.isEmpty)
        #expect(label.text == main.children[0].text)

        // A whole-object override: resetting one field keeps the other differing fields as field overrides.
        label.text?.content = "Go"
        label.text?.color = Self.green
        label.overrides = ["text"]
        ComponentSync.resetOverrides(&label, in: instance(document), component: main, properties: ["text.color"])
        #expect(label.overrides == ["text.content"])
        #expect(label.text?.content == "Go")
        #expect(label.text?.color == main.children[0].text?.color)
    }

    @Test func removingAnObjectFromTheMainClearsItsFieldOverrides() {
        func stroke(_ color: DesignColor) -> DesignStroke { DesignStroke(color: color, width: 2) }
        var document = edit(componentFixture()) { $0.update(at: [0]) { $0.stroke = stroke(Self.red) } }
        document = edit(document) { $0.update(at: [1]) { $0.stroke?.color = Self.blue; $0.fill = Self.blue } }
        #expect(instance(document).overrides == ["stroke.color", "fill"])
        document = edit(document) { $0.update(at: [0]) { $0.stroke = nil } }
        #expect(instance(document).stroke == nil)
        #expect(instance(document).overrides == ["fill"])
        document = edit(document) { $0.update(at: [0]) { $0.stroke = stroke(Self.red) } }
        document = edit(document) { $0.update(at: [0]) { $0.stroke?.color = Self.green } }
        #expect(instance(document).stroke == stroke(Self.green))
        #expect(instance(document).fill == Self.blue)

        // An object the instance added itself stays its own.
        document = edit(document) { $0.update(at: [0]) { $0.stroke = nil } }
        document = edit(document) { $0.update(at: [1]) { $0.stroke = stroke(Self.red) } }
        document = edit(document) { $0.update(at: [1]) { $0.stroke?.color = Self.blue } }
        document = edit(document) { $0.update(at: [0]) { $0.opacity = 0.5 } }
        #expect(instance(document).stroke == stroke(Self.blue))
    }

    @Test func removingAutoLayoutFromTheMainClearsItsFieldOverrides() {
        var document = edit(componentFixture()) { $0.update(at: [0]) { $0.layout = AutoLayout(spacing: 8) } }
        document = edit(document) { $0.update(at: [1]) { $0.layout?.spacing = 20 } }
        #expect(instance(document).overrides == ["layout.spacing"])
        document = edit(document) { $0.update(at: [0]) { $0.layout = nil } }
        #expect(instance(document).layout == nil)
        #expect(instance(document).overrides.isEmpty)
        document = edit(document) { $0.update(at: [0]) { $0.layout = AutoLayout(spacing: 8) } }
        document = edit(document) { $0.update(at: [0]) { $0.layout?.spacing = 12 } }
        #expect(instance(document).layout?.spacing == 12)
    }

    @Test func unrelatedEditDoesNotSyncInstances() {
        var document = componentFixture()
        document.nodes.append(DesignNode(id: "x", type: .rectangle))
        let counter = ComponentSync.SyncCounter()
        ComponentSync.$syncCount.withValue(counter) {
            _ = edit(document) { $0.update(at: [2]) { $0.fill = Self.blue } }
            _ = edit(document) { $0.update(at: [1]) { $0.x = 900 } }
        }
        #expect(counter.count == 0)
    }

    @Test func missingMainComponentLeavesInstanceUntouched() {
        var cut = componentFixture()
        cut.nodes.remove(at: 0)
        let document = edit(cut) { $0.update(at: [0, 0]) { $0.text?.content = "Go" } }
        #expect(document.node("i")!.children[0].text?.content == "Go")
        #expect(document.node("i")!.children[0].overrides.isEmpty)
        #expect(document.node("i")!.instance == "m")
    }

    @Test func resetOverridesRestoresMainValues() throws {
        var document = edit(componentFixture()) {
            $0.update(at: [1]) { $0.fill = Self.blue; $0.x = 420 }
            $0.update(at: [1, 0]) { $0.text?.content = "Go"; $0.text?.color = Self.green }
        }
        let main = try #require(document.node("m"))
        var root = instance(document)
        ComponentSync.resetOverrides(&root.children[0], in: instance(document), component: main, properties: ["text.color"])
        #expect(root.children[0].overrides == ["text.content"])
        #expect(root.children[0].text?.color == main.children[0].text?.color)
        #expect(root.children[0].text?.content == "Go")

        ComponentSync.resetOverrides(&root, in: instance(document), component: main, properties: nil)
        #expect(root.overrides.isEmpty && root.children[0].overrides.isEmpty)
        #expect(root.fill == Self.red)
        #expect(root.x == 420)
        #expect(root.children[0].text?.content == "OK")
        document.update(at: [1]) { $0 = root }
        #expect(instance(document) == root)
    }

    @Test func detachClearsComponentFields() {
        let document = edit(componentFixture()) { $0.update(at: [1, 0]) { $0.text?.content = "Go" } }
        var root = instance(document)
        ComponentSync.detach(&root, in: document)
        #expect(root.instance == nil && root.source == nil && root.overrides.isEmpty)
        #expect(root.children[0].source == nil && root.children[0].overrides.isEmpty)
        #expect(root.children[0].text?.content == "Go")
    }

    // MARK: Nested instances

    /// Main component `b` (text `bt` "B"), main component `a` holding instance `n` of `b` at x 10, and instance `ia` of `a`.
    /// Paths: b [0], bt [0, 0], a [1], n [1, 0], n's label [1, 0, 0], ia [2], its copy of n [2, 0], that copy's label [2, 0, 0].
    private func nestedFixture() -> DesignDocument {
        var b = DesignNode(id: "b", type: .frame, name: "Icon", width: 40, height: 40)
        b.component = true
        var label = DesignNode(id: "bt", type: .text, name: "Glyph", width: 20, height: 20)
        label.text = DesignText(content: "B")
        b.children = [label]
        var existing: Set<String> = ["b", "bt", "a", "n", "ia"]
        var a = DesignNode(id: "a", type: .frame, name: "Card", x: 100, width: 200, height: 100)
        a.component = true
        var n = ComponentSync.makeInstance(of: b, existing: &existing)
        n.id = "n"
        n.x = 10
        a.children = [n]
        var ia = ComponentSync.makeInstance(of: a, existing: &existing)
        ia.id = "ia"
        ia.x = 400
        return DesignDocument(nodes: [b, a, ia])
    }

    @Test func nestedCopyKeepsInstanceAndFollowsNearestMain() {
        let document = nestedFixture()
        let copy = document.node("ia")!.children[0]
        #expect(copy.instance == "b")
        #expect(copy.source == "n")
        #expect(copy.children[0].source == document.node("n")!.children[0].id)
        #expect(copy.x == 10)
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    @Test func nestedChangeReachesOuterInstances() {
        // A's nested instance overrides B's color; the outer instance's copy keeps that, and B's new content reaches both.
        var document = edit(nestedFixture()) { $0.update(at: [1, 0, 0]) { $0.text?.color = Self.green } }
        #expect(document.node("n")!.children[0].overrides == ["text.color"])
        #expect(document.node("ia")!.children[0].children[0].text?.color == Self.green)
        document = edit(document) { $0.update(at: [0, 0]) { $0.text?.content = "B2"; $0.text?.color = Self.red } }
        let inner = document.node("n")!.children[0]
        #expect(inner.text?.content == "B2" && inner.text?.color == Self.green)
        let copy = document.node("ia")!.children[0]
        #expect(copy.instance == "b" && copy.source == "n")
        #expect(copy.children[0].text?.content == "B2" && copy.children[0].text?.color == Self.green)
        #expect(copy.children[0].overrides.isEmpty && copy.overrides.isEmpty)

        // A new layer in B reaches A's nested instance and, through it, A's instances, with unique ids.
        document = edit(document) { $0.update(at: [0]) { $0.children.append(DesignNode(id: "dot", type: .ellipse)) } }
        let nested = document.node("n")!
        #expect(nested.children.map(\.source) == ["bt", "dot"])
        #expect(document.node("ia")!.children[0].children.map(\.source) == nested.children.map(\.id))
        #expect(Set(document.allIDs()).count == document.nodeCount)
    }

    @Test func nestedCopyEditIsOverrideAgainstA() {
        let document = edit(nestedFixture()) {
            $0.update(at: [2, 0]) { $0.x = 30 }
            $0.update(at: [2, 0, 0]) { $0.text?.content = "I" }
        }
        let copy = document.node("ia")!.children[0]
        #expect(copy.overrides == ["x"])
        #expect(copy.children[0].overrides == ["text.content"])
        #expect(copy.x == 30 && copy.children[0].text?.content == "I")
        #expect(document.node("n")!.x == 10)
    }

    @Test func resetOnNestedCopyGoesBackToA() throws {
        var document = edit(nestedFixture()) { $0.update(at: [1, 0, 0]) { $0.text?.content = "A" } }
        document = edit(document) {
            $0.update(at: [2, 0]) { $0.x = 30 }
            $0.update(at: [2, 0, 0]) { $0.text?.content = "I" }
        }
        let main = try #require(document.node("a"))
        var copy = document.node("ia")!.children[0]
        ComponentSync.resetOverrides(&copy.children[0], in: document.node("ia")!, component: main, properties: ["text.content"])
        #expect(copy.children[0].text?.content == "A")
        #expect(copy.children[0].overrides.isEmpty)

        copy.children[0].text?.content = "I"
        copy.children[0].overrides = ["text.content"]
        ComponentSync.resetOverrides(&copy, in: document.node("ia")!, component: main, properties: nil)
        #expect(copy.x == 10 && copy.overrides.isEmpty)
        #expect(copy.children[0].text?.content == "A" && copy.children[0].overrides.isEmpty)
    }

    @Test func detachOuterKeepsNestedInstanceOfB() {
        var document = edit(nestedFixture()) { $0.update(at: [1, 0, 0]) { $0.text?.color = Self.green } }
        document = edit(document) { $0.update(at: [2, 0, 0]) { $0.text?.content = "I" } }
        var root = document.node("ia")!
        ComponentSync.detach(&root, in: document)
        #expect(root.instance == nil && root.source == nil && root.overrides.isEmpty)
        let copy = root.children[0]
        #expect(copy.instance == "b")
        #expect(copy.source == "b")
        #expect(copy.overrides.isEmpty)
        #expect(copy.children[0].source == "bt")
        #expect(copy.children[0].overrides == ["text.content", "text.color"])
        #expect(copy.children[0].text?.content == "I" && copy.children[0].text?.color == Self.green)
    }

    @Test func cycleIsNotCreated() throws {
        // Reconcile leaves a main component holding an instance of itself as it is.
        var main = DesignNode(id: "m", type: .frame)
        main.component = true
        var existing: Set<String> = ["m"]
        var inner = ComponentSync.makeInstance(of: main, existing: &existing)
        inner.id = "self"
        main.children = [inner]
        let cyclic = edit(DesignDocument(nodes: [main])) { $0.update(at: [0]) { $0.fill = Self.blue } }
        #expect(cyclic.node("self")?.fill != Self.blue)
        #expect(cyclic.nodeCount == 2)

        // Inserting or moving an instance into its own main component, directly or through nested instances, is refused.
        var document = nestedFixture()
        var ids = document.allIDs()
        var outer = ComponentSync.makeInstance(of: document.node("a")!, existing: &ids)
        outer.id = "outer"
        #expect(throws: DesignError("Layer outer: an instance cannot be inside its own main component")) {
            try document.insert(outer, parent: "a", index: nil)
        }
        #expect(throws: DesignError("Layer outer: an instance cannot be inside its own main component")) {
            try document.insert(outer, parent: "b", index: nil)
        }
        #expect(throws: DesignError("Layer ia: an instance cannot be inside its own main component")) {
            try document.move("ia", parent: "b", index: nil)
        }
        #expect(document.node("outer") == nil && document.indexPath(of: "ia") == [2])
        try document.insert(outer, parent: nil, index: nil)
    }

    // MARK: Structure, delete, repair

    @Test func insertDeleteMoveInsideInstanceThrow() throws {
        var document = componentFixture()
        let label = instance(document).children[0].id
        // Inserting names the parent, not the new layer's id the caller may never have seen.
        let refusedInsert = DesignError("Layer i is an instance; change its main component instead")
        #expect(throws: refusedInsert) { try document.insert(DesignNode(id: "r", type: .rectangle), parent: "i", index: nil) }
        #expect(throws: DesignError("Layer \(label) is inside instance i; change its main component instead")) {
            try document.delete([label])
        }
        #expect(throws: DesignError("Layer \(label) is inside instance i; change its main component instead")) {
            try document.move(label, parent: nil, index: nil)
        }
        document.nodes.append(DesignNode(id: "x", type: .frame))
        #expect(throws: refusedInsert) {
            try document.move("x", parent: "i", index: nil)
        }
        // A nested instance inside an instance counts as below its root.
        var nested = nestedFixture()
        let copy = nested.node("ia")!.children[0].id
        #expect(throws: DesignError("Layer \(copy) is inside instance ia; change its main component instead")) {
            try nested.delete([copy])
        }
        #expect(throws: DesignError("Layer \(copy) is inside instance ia; change its main component instead")) {
            try nested.insert(DesignNode(id: "r", type: .rectangle), parent: copy, index: nil)
        }
        // The root itself moves and deletes like any layer; its layers go with it.
        try document.move("i", parent: "x", index: nil)
        #expect(document.parentID(of: "i") == .some("x"))
        try document.delete(["i", label])
        #expect(document.node("i") == nil)
    }

    @Test func deletingMainComponentDetachesInstances() throws {
        let original = edit(componentFixture()) { $0.update(at: [1, 0]) { $0.text?.content = "Go" } }
        var editor = DesignEditor(document: original, measure: fakeMeasure)
        let before = editor.document
        try editor.perform("Delete Layers") { try $0.delete(["m"]) }
        let root = try #require(editor.document.node("i"))
        #expect(root.instance == nil && root.source == nil && root.overrides.isEmpty)
        #expect(root.children[0].source == nil && root.children[0].overrides.isEmpty)
        #expect(root.children[0].text?.content == "Go")
        let undone = editor.undo()
        #expect(undone)
        #expect(editor.document == before && !editor.canUndo)
        #expect(editor.document.node("i")?.instance == "m")

        // Without detaching (Cut), the instance keeps pointing at the missing main component.
        var cut = original
        try cut.delete(["m"], detachingInstances: false)
        #expect(cut.node("i")?.instance == "m" && cut.node("i")?.children[0].source == "t")
    }

    @Test func repairDetachesDanglingMismatchedAndCyclic() {
        var document = componentFixture()
        let good = instance(document)
        var dangling = good
        dangling.id = "dangling"
        dangling.instance = "gone"
        dangling.source = "gone"
        dangling.children[0].id = "d0"
        var unknown = good
        unknown.id = "unknown"
        unknown.children[0].id = "u0"
        unknown.children[0].source = "nowhere"
        var twice = good
        twice.id = "twice"
        twice.children = [good.children[0], good.children[0]]
        twice.children[0].id = "w0"
        twice.children[1].id = "w1"
        var notMain = good
        notMain.id = "notMain"
        notMain.instance = "plain"
        notMain.source = "plain"
        notMain.children[0].id = "n0"
        var cyclic = DesignNode(id: "c", type: .frame)
        cyclic.component = true
        var ids = document.allIDs().union(["c", "plain"])
        var inner = ComponentSync.makeInstance(of: cyclic, existing: &ids)
        inner.id = "self"
        cyclic.children = [inner]
        document.nodes += [dangling, unknown, twice, notMain, DesignNode(id: "plain", type: .frame), cyclic]
        ComponentSync.repair(&document)
        for id in ["dangling", "unknown", "twice", "notMain", "self"] {
            let node = document.node(id)!
            #expect(node.instance == nil && node.source == nil, "\(id) is detached")
            #expect(node.children.allSatisfy { $0.source == nil }, "\(id)'s layers are detached")
        }
        #expect(document.node("i") == good)
        #expect(document.node("c")?.component == true)
    }

    @Test func repairSyncsNonOverriddenValues() {
        var document = componentFixture()
        document.update(at: [1]) { $0.fill = Self.blue; $0.overrides = ["fill"] }
        document.update(at: [1, 0]) { $0.text?.content = "Stale" }
        ComponentSync.repair(&document)
        #expect(instance(document).fill == Self.blue)
        #expect(instance(document).children[0].text?.content == "OK")
    }

    @Test func fileWithDanglingInstanceOpens() throws {
        var document = componentFixture()
        document.nodes.remove(at: 0)
        let opened = try DesignDocument.decode(try document.encoded())
        let root = try #require(opened.node("i"))
        #expect(root.instance == nil && root.source == nil)
        #expect(root.children[0].source == nil && root.children[0].text?.content == "OK")
    }

    @Test func mainComponentCannotMoveInsideAnother() {
        var document = nestedFixture()
        let before = document
        #expect(throws: DesignError("Layer b: a main component cannot be inside another main component")) {
            try document.move("b", parent: "a", index: nil)
        }
        #expect(document == before)
    }

    @Test func copyingNestedInstanceOutOfInstanceMakesInstanceOfItsMain() throws {
        var document = edit(nestedFixture()) { $0.update(at: [1, 0, 0]) { $0.text?.color = Self.green } }
        let copied = document.node("ia")!.children[0]
        let clip = try LayerClipboard(copying: [copied.id], from: document)
        // Beside the original it cannot go back inside the instance, so it goes beside the instance, at the top level.
        let beside = try clip.paste(into: &document, frame: nil, visible: nil, step: 1, related: [])
        #expect(document.parentID(of: beside[0]) == .some(nil) && document.nodes.map(\.id) == ["b", "a", "ia", beside[0]])
        #expect(document.node(beside[0])?.instance == "b")
        // Out of view it goes to the top level too.
        let away = Rect(x: 5000, y: 5000, width: 100, height: 100)
        let ids = try clip.paste(into: &document, frame: nil, visible: away, step: 1, related: [])
        let copy = try #require(document.node(ids[0]))
        #expect(copy.instance == "b" && copy.source == "b" && copy.overrides.isEmpty)
        #expect(copy.children[0].source == "bt" && copy.children[0].overrides == ["text.color"])
        #expect(copy.children[0].text?.color == Self.green)
        #expect(document.parentID(of: ids[0]) == .some(nil))
    }

    @Test func filesWithCyclicOrDuplicateSourceInstancesOpenDetached() throws {
        var cyclic = DesignNode(id: "c", type: .frame)
        cyclic.component = true
        var ids: Set<String> = ["c"]
        var inner = ComponentSync.makeInstance(of: cyclic, existing: &ids)
        inner.id = "self"
        cyclic.children = [inner]
        let opened = try DesignDocument.decode(try DesignDocument(nodes: [cyclic]).encoded())
        #expect(opened.node("self")?.instance == nil && opened.node("self")?.source == nil)

        var document = componentFixture()
        document.update(at: [1]) { $0.children.append($0.children[0]); $0.children[1].id = "dup" }
        let reopened = try DesignDocument.decode(try document.encoded())
        let root = try #require(reopened.node("i"))
        #expect(root.instance == nil && root.children.allSatisfy { $0.source == nil })
    }

    @Test func deletingNestedMainLeavesOuterInstancesConsistent() throws {
        var editor = DesignEditor(document: nestedFixture(), measure: fakeMeasure)
        try editor.perform("Delete Layers") { try $0.delete(["b"]) }
        #expect(editor.document.node("n")?.instance == nil && editor.document.node("n")?.source == nil)
        let copy = try #require(editor.document.node("ia")?.children.first)
        #expect(copy.instance == nil && copy.source == "n")
        let reopened = try DesignDocument.decode(try editor.document.encoded())
        #expect(reopened.node("ia")?.instance == "a" && reopened.node(copy.id)?.instance == nil)
    }

    // MARK: References inside a component

    @Test func toggleTargetsRewrittenToInstanceLayers() {
        var document = edit(componentFixture()) {
            $0.update(at: [0]) { $0.children.append(DesignNode(id: "s", type: .rectangle)) }
        }
        document = edit(document) { $0.update(at: [0, 0]) { $0.interactions = [DesignInteraction(.toggleVisibility(targets: ["s", "elsewhere"]))] } }
        let root = instance(document)
        let rewritten = [DesignInteraction(.toggleVisibility(targets: [root.children[1].id, "elsewhere"]))]
        #expect(root.children[0].interactions == rewritten)
        #expect(root.children[0].overrides.isEmpty)
        #expect(document.node("t")?.interactions == [DesignInteraction(.toggleVisibility(targets: ["s", "elsewhere"]))])

        document = edit(document) { $0.update(at: [1, 0]) { $0.interactions = [DesignInteraction(.toggleVisibility(targets: ["s"]))] } }
        #expect(instance(document).children[0].overrides == ["interaction"])
        document = edit(document) { $0.update(at: [1, 0]) { $0.interactions = rewritten } }
        #expect(instance(document).children[0].overrides.isEmpty)
    }

    @Test func toggleTargetsRewrittenInNewInstances() {
        var main = componentFixture().node("m")!
        main.children.append(DesignNode(id: "s", type: .rectangle))
        main.children[0].interactions = [DesignInteraction(.toggleVisibility(targets: ["s"]))]
        var existing: Set<String> = ["m", "t", "s"]
        let root = ComponentSync.makeInstance(of: main, existing: &existing)
        #expect(root.children[0].interactions == [DesignInteraction(.toggleVisibility(targets: [root.children[1].id]))])
    }

    @Test func playedAndAwaitedLayersAreRewrittenToInstanceLayers() {
        func list(_ id: String) -> [DesignInteraction] {
            [DesignInteraction(.playAnimation(targets: [id])), DesignInteraction(.back, trigger: .animationEnd(layer: id))]
        }
        var main = componentFixture().node("m")!
        main.children.append(DesignNode(id: "s", type: .rectangle))
        main.children[0].interactions = list("s")
        var existing: Set<String> = ["m", "t", "s"]
        let root = ComponentSync.makeInstance(of: main, existing: &existing)
        #expect(root.children[0].interactions == list(root.children[1].id))
        // Through an edit of the main component too, without becoming an override.
        var document = edit(componentFixture()) { $0.update(at: [0]) { $0.children.append(DesignNode(id: "s", type: .rectangle)) } }
        document = edit(document) { $0.update(at: [0, 0]) { $0.interactions = list("s") } }
        let synced = instance(document)
        #expect(synced.children[0].interactions == list(synced.children[1].id) && synced.children[0].overrides.isEmpty)
    }

    @Test func navigateTargetsKept() {
        let navigate = [DesignInteraction(.navigate(destination: "home", transition: PrototypeTransition()))]
        let document = edit(componentFixture()) { $0.update(at: [0, 0]) { $0.interactions = navigate } }
        #expect(instance(document).children[0].interactions == navigate)
        #expect(instance(document).children[0].overrides.isEmpty)
    }
}
