// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#if canImport(UIKit)
import AttributedCore
import UIKit
internal import AttributedEngineObjC
internal import AttributedViewObjC

// Read-only selection with the system's gestures, handles, and menu, and the
// same from code. Ranges use the document's UTF-16 index space, as in
// `InteractionEvent.range` and `TextLayout`.
public extension Attributed.TextView {
    // Off by default. When on, the user selects text by a long press or a
    // double tap and copies it. Interactive text keeps its own gestures: a
    // selection cannot start on it but can be dragged across it. A tap on
    // selectable text does not reach gesture recognizers of enclosing views.
    // Turning it off clears the selection.
    var isSelectable: Bool {
        get { display.isSelectable }
        set { display.isSelectable = newValue }
    }

    // Nil without a selection. Setting it shows the selection as if the user
    // had made it, without the menu. The range is widened as in
    // `TextLayout.selectableRange(for:)`; nil or an empty range clears the
    // selection. Ignored while the view is not selectable. Setting text
    // clears it, unless the characters are the same.
    var selectedRange: NSRange? {
        get {
            let range = display.selectedRange
            return range.location == NSNotFound ? nil : range
        }
        set {
            layoutIfNeeded()
            display.selectedRange = newValue ?? NSRange(location: NSNotFound, length: 0)
        }
    }

    // What copying the selection yields; nil without a selection. For the
    // document's own characters, pass `selectedRange` to
    // `TextLayout.text(in:)`.
    var selectedText: String? {
        selectedRange.flatMap { currentLayout?.copyText(in: $0) }
    }

    // Selects all visible text.
    func selectAll() {
        selectedRange = NSRange(location: 0, length: Int(Int32.max))
    }

    func clearSelection() {
        selectedRange = nil
    }

    // Selects the character, word, sentence, line, or paragraph at `offset`;
    // at the end of the text, the last one. Returns false, leaving the
    // selection alone, when there is none, such as a word at a space.
    @discardableResult
    func select(_ granularity: Attributed.TextGranularity, at offset: Int) -> Bool {
        guard isSelectable, let layout = currentLayout, offset >= 0, offset <= NSMaxRange(layout.visibleRange) else {
            return false
        }

        let index = offset == NSMaxRange(layout.visibleRange) ? max(offset - 1, 0) : offset

        guard let range = layout.range(enclosing: index, granularity: granularity), range.length > 0,
              granularity != .word || layout.isWord(at: index) else {
            return false
        }

        selectedRange = range
        return true
    }

    // The same for the character under `point`, in the view's coordinates,
    // for example from a gesture recognizer. False off the text.
    @discardableResult
    func select(_ granularity: Attributed.TextGranularity, at point: CGPoint) -> Bool {
        guard let index = currentLayout?.characterIndex(at: convert(point, to: display)) else {
            return false
        }

        return select(granularity, at: index)
    }

    // Puts `selectedText` on the general pasteboard. False without a
    // selection or when it copies as nothing; the pasteboard is then left
    // alone.
    @discardableResult
    func copySelection() -> Bool {
        guard let text = selectedText, !text.isEmpty else {
            return false
        }

        UIPasteboard.general.string = text
        return true
    }

    // Shows the edit menu for the selection and makes the text the first
    // responder, which receives the menu's actions. False without a selection
    // or outside a window.
    @discardableResult
    func showEditMenu() -> Bool {
        layoutIfNeeded()
        return display.selectionView?.showEditMenu() ?? false
    }

    func hideEditMenu() {
        display.selectionView?.hideEditMenu()
    }

    // Scrolls the nearest enclosing scroll view just far enough to show
    // `range`, or its start when it is taller than the visible area. Works
    // while the view is selectable.
    func scrollRangeToVisible(_ range: NSRange, animated: Bool = true) {
        layoutIfNeeded()
        display.selectionView?.scrollRangeToVisible(range, animated: animated)
    }

    // The layout of the text set last, without waiting for the next layout
    // pass; nil only while the view has no width.
    private var currentLayout: Attributed.TextLayout? {
        layoutIfNeeded()
        return textLayout
    }
}
#endif
