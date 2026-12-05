import FudehandCore

/// Interaction lines: dropping a line dragged on the canvas adds, retargets, or removes an interaction, as one undo step.
extension FudehandStore {
    func canvasLink(_ link: InteractionLink, to destination: String?) {
        let document = editor.document
        guard var node = document.node(link.source) else { return }
        let holdingFrame = document.ancestry(of: link.source).first
        guard InteractionLines.link(link, to: destination, in: &node, holdingFrame: holdingFrame) else { return }
        let name: String
        switch link {
        case .new: name = "Add Interaction"
        case .retarget: name = destination == nil ? "Remove Interaction" : "Change Interaction"
        }
        let interactions = node.interactions
        updateNode(link.source, name) { $0.interactions = interactions }
    }
}
