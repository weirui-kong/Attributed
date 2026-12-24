// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

public extension Attributed {
struct CopyText<Content: AttributedNode>: AttributedNode {
    let content: Content
    let text: String

    public func lower(into builder: inout IR.Builder) {
        builder.copyText(text) { builder in
            content.lower(into: &builder)
        }
    }
}
}

extension Attributed.CopyText: Attributed.AttributedInline
where Content: Attributed.AttributedInline {}

extension Attributed.CopyText: Attributed.AttributedBlock
where Content: Attributed.AttributedBlock {}

public extension Attributed.AttributedNode {
    // What this node copies as, in place of its own text; an empty string
    // copies nothing. The node is selected as a whole. On nested nodes the
    // outermost one wins. Accessibility is not affected.
    func copyText(_ text: String) -> Attributed.CopyText<Self> {
        Attributed.CopyText(content: self, text: text)
    }
}
