# Text Selection and Copying

Status: implemented on iOS (approved by Leo on 2026-12-24, implemented on 2026-12-25). Copied text and its queries also work on macOS; selecting there is a later design. Decisions 66–75 in [decisions.md](decisions.md), what is left in [roadmap.md](roadmap.md#p4-text-geometry-and-selection).

Code: [`ATRTextSelectionView`](../../Sources/AttributedViewObjC/ATRTextSelectionView.mm), [`ATRSelectionAutoscroller`](../../Sources/AttributedViewObjC/ATRSelectionAutoscroller.mm), [`ATRTextInputTypes`](../../Sources/AttributedViewObjC/ATRTextInputTypes.mm), [`TextView+Selection.swift`](../../Sources/AttributedUI/TextView+Selection.swift), [`CopyText.swift`](../../Sources/AttributedCore/DSL/CopyText.swift).

Read-only selection for `TextView`: the system's handles, loupe, and edit menu over the engine's own layout, plus a way for any node to say what it copies as.

## Request and scope

Leo's words: 「关于文字选择：可以使用系统提供的interact组件，并且，我们支持自定义话的模块，可以选择某个节点override复制出来的文字。」

Settled as:

1. Selection uses the system component, `UITextInteraction(for: .nonEditable)`, over a read-only `UITextInput`. The library draws no handles and builds no menu.
2. Any DSL node can override the text it copies as: an image copies as `:star:`, a phrase copies as another phrase.
3. "自定义话的模块" means the nodes that exist today, including custom nodes written against `IR.Builder`. A node that draws itself is **not** part of this design; one added later gets overrides for free.

4. Common operations on the selection are available from code: 「提供一些常见的通过代码操作选区的api」.

Out of scope: editing, rich-text copying (no `NSAttributedString` export, a hard constraint), drag and drop, and find in text.

## Summary

| Topic | Choice |
| --- | --- |
| Who implements `UITextInput` | A new internal ObjC view, `ATRTextSelectionView`, inside `ATRTextDisplayView`; it exists only while selection is on |
| Turning it on | `textView.isSelectable = true`; off by default, and nothing changes for existing users |
| The selection from code | Read, set, select all or a unit at an offset or point, clear, copy, show the menu, scroll to a range |
| Overriding copied text | `.copyText("…")` on any node; `.copyText("")` copies nothing |
| Selecting an overridden node | As one unit; the outermost override wins |
| Images and spacers without an override | Copy as nothing |
| Interactive text | Its own gestures win: a touch that starts on it never starts a selection |
| New text | Clears the selection, unless the characters are the same |
| macOS | Later, as its own design. `.copyText` and its query work there from the start |

## How the system behaves

A throwaway prototype on the iOS 26.5 simulator settled the design. The implementation was then tried by hand in the Demo on the iPhone 17 (iOS 26.5) and iPhone 15 (iOS 17.5) simulators, reading recordings frame by frame.

In this document **[tested]** means seen in the implementation on both, **[26.5]** means seen only in the prototype on iOS 26.5, **[SDK]** means stated by the iOS or macOS 27.1 SDK headers or Apple's documentation, and **[assumed]** means still to be checked. Timings are from a Release build of the prototype on the Mac.

- The public queries are enough for long press, handle dragging, and copying across lines, paragraphs, an image, and mixed Hebrew, English, and Chinese.
- The system draws the highlight, the handles, and the caret as subviews of the input view, from `selectionRectsForRange:`. The highlight is translucent and sits **above** our text. No tile is redrawn.
- No keyboard appears, although the view becomes first responder **[tested]**.
- **A touch starts a selection only when it hits the input view itself.** If hit testing returns a descendant, even one without recognizers, the interaction ignores the touch.
- UIKit asked `textInRange:` for at most about 630 characters at a time (500 on each side of the selection), and never for the whole selection.
- Setting `selectedTextRange` in code draws nothing until the user has touched the text. Activating the `UITextSelectionDisplayInteraction` that UIKit adds to the view fixes that, and the view need not be first responder **[tested]**.
- Dragging a handle to the bottom edge and holding it there for about two seconds did **not** scroll the enclosing scroll view.
- **While a handle is dragged, the system keeps the range to itself** **[tested]**. On each move of the finger it calls `closestPositionToPoint:` with a point about 54 pt above the finger, then the recognizer's action, then `selectionRectsForRange:` with its own range. It sets `selectedTextRange` once, when the finger lifts. On iOS 17 the recognizer can begin before the first of these calls.
- **At the start of a drag the system asks for the positions at both ends of the selection** **[tested]**, so the last point asked about does not tell which handle is dragged.
- **The system tells the two ends apart by which one stayed in place** **[tested]**. If the end at rest moves even slightly, it takes that end for the dragged one and puts the loupe there.
- **After the text scrolls, the next `closestPositionToPoint:` still names the place in the text where the finger was before** **[tested]**, not where it is now.
- **After Select All in the menu, the system's text view shows the menu again** **[tested]**, 0.2 s later, when the last one has faded. It does the same for ⌘A: both arrive as `selectAll:` with a `UIKeyCommand` as the sender, so they cannot be told apart. A call with a nil sender shows no menu. A read-only `UITextView` does not offer Select All while text is selected, so this was seen by making a subclass offer it.
- **A tap on the selection closes the menu if it is open and opens it if not** **[tested]**, but the interaction knows only about its own menu, and does not let anyone else present it.
- `scrollRectToVisible:` does nothing when `contentSize.width` is 0, which is common in vertical scroll views, so `scrollRangeToVisible` computes the offset itself.
- A tap on selectable text did not reach a tap recognizer on an ancestor view, and made the text first responder.
- Selecting all of 1,033,889 characters (22,500 lines): see [Performance](#drawing-and-performance).

## Layers

```
AttributedUI       TextView (Swift)            isSelectable, selectedRange, delegate calls
                      │ handlers, plain ranges
AttributedViewObjC ATRTextDisplayView          owns the selection view while selectable
                      ├ tile layers            unchanged, kept below the selection view
                      ├ ATRTextSelectionView   UITextInput, UITextInteraction, copy:, selectAll:
                      │    └ system highlight and handles
                      └ ATRHitView …           above the selection view, so they win touches
AttributedEngineObjC ATRTextLayout             geometry queries, new copy-text queries
AttributedEngine   atr::TextGeometry, atr::ResolvedDocument
```

- **ObjC, not Swift.** If the public Swift `TextView` conformed to `UITextInput`, about forty UIKit members, `insertText(_:)` among them, would join the public API. An internal ObjC view keeps the API pure Swift, and keeps the view layer on the facade's public ObjC API as today.
- **A view of its own, not `ATRTextDisplayView` itself.** Conforming the display view would make every text view a text input, selectable or not. A separate view exists only when `isSelectable` is on, so the default stays exactly as it is. It fills the display view and is what plain text hits, which the touch rule above requires.
- `ATRTextSelectionView` holds the selection and translates between `UITextInput` and the layout. It never touches CoreText.
- `UITextPosition`, `UITextRange`, and `UITextSelectionRect` get small private subclasses around `ATRTextPosition`, `NSRange`, and `ATRSelectionRect`.
- `ATRTileController` gives tile layers a `zPosition` of −1. It appends each new layer on top of the host layer, so a tile scrolled into view would otherwise cover the highlight. A transition's overlay stays on top.

### Platforms

iOS 15+. macOS later, for these reasons:

- AppKit has no equivalent of `UITextInteraction` on macOS 13–26. Mouse dragging, the I-beam cursor, Shift-click, the context menu, and drawing the highlight would all be ours.
- macOS 27 adds `NSTextSelectionManager` with a selectable, non-editable mode **[SDK]**. It works through `NSTextSelection` and `NSTextSelectionDataSource`, which come from TextKit 2, and this project's hard constraint rules out TextKit. Whether those types are acceptable as an interface, without TextKit layout, needs its own decision.

Until then the text view API below does not exist on macOS, instead of being there and doing nothing.

## Public API

### Text view

```swift
// iOS
public extension Attributed.TextView {
    // Off by default.
    var isSelectable: Bool { get set }

    // Document-global UTF-16 range, the space of InteractionEvent.range; nil
    // without a selection. Setting it limits it to the visible text and widens
    // it to whole characters and whole overridden nodes; an empty range means
    // nil. Ignored while the view is not selectable.
    var selectedRange: NSRange? { get set }

    // What copying the selection yields.
    var selectedText: String? { get }

    func selectAll()
    func clearSelection()

    // The unit at an offset, or under a point in the view's coordinates.
    // False, leaving the selection alone, when there is none.
    @discardableResult
    func select(_ granularity: Attributed.TextGranularity, at offset: Int) -> Bool
    @discardableResult
    func select(_ granularity: Attributed.TextGranularity, at point: CGPoint) -> Bool

    // Puts selectedText on the general pasteboard; false when it is empty.
    @discardableResult
    func copySelection() -> Bool

    // False without a selection or outside a window.
    @discardableResult
    func showEditMenu() -> Bool
    func hideEditMenu()

    // Scrolls the nearest enclosing scroll view just far enough.
    func scrollRangeToVisible(_ range: NSRange, animated: Bool = true)
}

public protocol TextViewDelegate {
    // After selectedRange changes for any reason, once per change. A drag of
    // a handle is one change, reported when the finger lifts.
    func textViewDidChangeSelection(_ textView: TextView)

    // The menu for a selection. Return `UIMenu(children: suggestedActions + …)`
    // to add items, or nil for the system's menu.
    @available(iOS 16.0, *)
    func textView(
        _ textView: TextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu?
}
```

- Both delegate methods have default implementations, so existing delegates compile unchanged.
- Adding menu items needs iOS 16 (`editMenuForTextRange:suggestedActions:` **[SDK]**). iOS 15 shows the system's items only; the old `UIMenuController` route is not worth its own API.
- Every operation reads the layout of the text set last, so it works right after `text = …` without waiting for a layout pass.
- When new text clears or cuts the selection, the delegate hears of it after the view has the new text and layout, so it may set text again.
- There is no `extendSelection(to:)`: it is `NSUnionRange` on `selectedRange`.
- A selection set in code does not take first responder; the user's touch and `showEditMenu()` do. Turning `isSelectable` off resigns it and clears the selection.

### Copied text

```swift
public extension Attributed.AttributedNode {
    // What this node copies as, in place of its own text. An empty string
    // copies nothing. A node with it is selected as a whole.
    func copyText(_ text: String) -> Attributed.CopyText<Self>
}

public extension Attributed.TextLayout {
    // What copying `range` puts on the pasteboard. `text(in:)` still returns
    // the document's own characters.
    func copyText(in range: NSRange) -> String

    // `range` limited to the visible text and widened to whole characters and
    // whole overridden nodes: what the view selects when given `range`.
    func selectableRange(for range: NSRange) -> NSRange

    // False for the spaces and punctuation between words, which
    // `range(enclosing:granularity: .word)` also returns as units.
    func isWord(at offset: Int) -> Bool

    // The resolved direction of the paragraph at `offset`.
    func writingDirection(at offset: Int) -> Attributed.WritingDirection
}
```

The last three exist because selection itself needs them, and decision 41 says selection uses only public queries.

- `copyText(in:)` needs neither a view nor `isSelectable`, so a caller's own "Copy" button gives the same result as the menu.
- The wrapper works like `onTap`: any inline or block node, any order with `onTap` and `onLongPress`, but after `Text`'s own modifiers: `Text("docs").link(url).copyText(…)`.
- `CopyText` gets the alias `ATRCopyText`.

### `FittingTextView`

Not supported. It shows one short line, may scroll as a marquee, and then shows the text twice; its inner views take no touches. A caller that wants copying there can add a menu of its own and use `copyText(in:)`.

## Overriding copied text

### Rules

1. **Copying joins what each selected piece copies as**, in document order. Plain text copies as itself, paragraphs are joined by one newline, and an overridden node copies as its override.
2. **An overridden node is selected as a whole.** A selection that touches part of it grows to cover it, whether it comes from a long press, a handle, or `selectedRange`. `copyText(in:)` grows its range the same way.
3. **The outermost override wins.** An override replaces everything inside it, nested overrides included.
4. **`copyText("")` copies nothing.** When it covers whole paragraphs, their newlines go too, so no blank lines are left.
5. **Without an override, `Image` and `Spacer` copy as nothing.** U+FFFC never reaches the pasteboard.
6. **`accessibilityLabel` is not used**, in either direction. It describes a picture to VoiceOver ("Company logo"), which is rarely what belongs in pasted text. VoiceOver does not read overrides.
7. **Hidden text is not copied.** Truncation limits selection to `visibleRange`, and the "…" is never copied. An overridden node that is cut off still copies its whole override.
8. An override on a node with no characters does nothing, because the node cannot be selected.

Rule 2 is a choice. The alternatives for a partly selected node are worse:

| Alternative | Problem |
| --- | --- |
| Copy the selected part of the original text | The same node copies as "1299" or as "1,2" depending on one character |
| Copy the whole override anyway | The highlight shows less than what is copied |

The cost of rule 2: a long override, such as one on a whole paragraph, can only be selected entirely. The highlight covers the whole node from the first frame in which a drag touches it **[tested]**: since the setter runs only at the end, `selectionRectsForRange:` widens the system's range too.

Gestures use the opposite nesting rule, innermost first. There, different gestures can share text. An override replaces its content, so nothing inside it is left to copy.

### Examples

`★` is an image; `[ ]` marks the user's selection.

| Text | Selected | Copied |
| --- | --- | --- |
| `Nice ★ work`, no override | all | `Nice  work` (both spaces stay) |
| `Nice ★ work`, `★.copyText(":star:")` | all | `Nice :star: work` |
| same | `[★]` | `:star:` |
| `Text("¥1,299").copyText("1299")` | drags over `¥[1,2]99` | selection becomes `[¥1,299]`; `1299` |
| `cc`, then `Group { avatar; "Leo" }.copyText("@leo")` | all | `cc @leo` |
| `Group { ★.copyText(":star:"); " 4.9" }.copyText("4.9 stars")` | all | `4.9 stars` |
| `Text("12  ").copyText("")`, then `let x = 1` | all | `let x = 1` |
| Paragraphs A, B, C; `B.copyText("")` | all | `A⏎C` |
| `Text("docs").link(url)` | all | `docs` |
| `Text("docs").link(url).copyText(url.absoluteString)` | all | the URL |
| `Hello wor…`, truncated | all | `Hello wor` |

### IR and engine

- **IR:** the document gets a table of copy texts and one op, `PushCopyText` (first operand: the index in that table). `PopSpan` closes it, so the nesting rules and `BuildStatus` stay as they are, and `Op` keeps its size. `IR.Builder` gains a public `copyText(_:_:)` with a body closure, so custom nodes can use it.
- **Resolve:** produces `copyRanges`: outermost overrides only, sorted and disjoint, each a document range and a table index. Lookup is a binary search.
- **Not a text style.** Overrides do not split runs, change line breaking, or affect style deduplication, so layout is identical with and without them.
- **Interpolation:** documents made between two styles take `copyRanges` from the end whose content they show, as they do with `interactionRanges`.
- **Dump:** `COPY ":star:"` … `END`. Dumps of documents without overrides do not change.

## Mapping `UITextInput` to the layout

| `UITextInput` | Source |
| --- | --- |
| Position, comparison, offsets | UTF-16 offset plus affinity; comparison ignores affinity |
| `beginningOfDocument`, `endOfDocument` | `visibleRange`, so hidden text cannot be reached |
| `textInRange:` | `text(in:)`, never the overrides: UIKit does arithmetic with offsets, so lengths must match |
| `caretRectForPosition:` | `caretRect(for:)` |
| `selectionRectsForRange:` | `selectionRects(for:in:)` |
| `firstRectForRange:` | The first rect of the same query, limited to the range's first line |
| `closestPositionToPoint:` | `closestPosition(to:)`, which snaps gaps to the nearest line |
| `closestPositionToPoint:withinRange:` | The same, clamped to the range |
| `characterRangeAtPoint:` | `characterIndex(at:)`, then `range(enclosing:granularity: .character)` |
| `tokenizer` | A `UITextInputStringTokenizer` subclass over `range(enclosing:granularity:)` |
| `insertText:`, `deleteBackward`, `replaceRange:`, marked text | Do nothing; `editable` is NO (iOS 18+ **[SDK]**) |

Special cases:

- **Affinity.** At a soft break, a range starts downstream and ends upstream, so a handle stays on the line that holds the selected text.
- **Bidirectional text.** One range gives several rects per line. The handles go where `containsStart` and `containsEnd` say. `UITextSelectionRect.writingDirection` comes from `isRightToLeft`.
- **Images and spacers** are one U+FFFC and one character: selected or not, never entered.
- **Overrides.** The `selectedTextRange` setter and, during a drag, `selectionRectsForRange:` widen the range. The tokenizer returns the whole node for every unit inside it.

### Gaps in the current queries

| # | Gap | Solution |
| --- | --- | --- |
| 1 | No copy text or override ranges | Add `copyText(in:)` and `selectableRange(for:)` |
| 2 | Tokens between words (spaces, punctuation) come back as "words" | Add `isWord(at:)`, so a long press on a space picks a neighboring word |
| 3 | `range(enclosing:)` has no direction, but the tokenizer asks "at a boundary, looking backward" | Derived: look at the character before the offset instead |
| 4 | No paragraph writing direction | Add `writingDirection(at:)`; the engine already resolves it |
| 5 | A range that starts or ends on a newline, an empty line, or outside the queried rect has no rect marked as its start or end | The selection view adds a zero-width rect from `caretRect(for:)`, so the handles always have a place |
| 6 | Empty lines have no rect | Accepted: an empty paragraph inside a selection shows no highlight |
| 7 | Rects leave `lineSpacing` unfilled, visible as stripes in the prototype | The selection view extends each rect to the next line of the same paragraph; the public query stays as it is. `paragraphSpacing` stays empty |
| 8 | No visual left and right movement in bidirectional text | Shift-arrow moves logically by paragraph direction at first; up and down use `caretRect` and `closestPosition` |
| 9 | `ResolvedDocument::text` walks paragraphs from the first one | Start from a binary search; UIKit calls it often |

Additions 1, 2, and 4 are public, so decision 41 holds: selection uses nothing that a caller could not get.

## With existing features

### Gestures

Hit views sit above the selection view, and a touch that lands on a descendant never starts a selection. So interactive text keeps its own gestures without any failure requirements or delays:

| Touch starts on | Tap | Double tap | Long press |
| --- | --- | --- | --- |
| Plain text | Clears the selection **[tested]** | Selects a word **[tested]** | Selects a word **[tested]** |
| `.link`, `.onTap` | The interaction **[tested]** | As today, two taps | As today: the tap, on release **[tested]** |
| `.onTap(count: 2)` | Nothing | The interaction | Nothing |
| `.onLongPress` | Nothing | Nothing | The interaction **[26.5]** |

- Interactive text can still be selected by dragging a handle over it, by Select All, or in code. It just cannot be where a selection starts.
- **The cost:** a paragraph with `onTap` on the whole of it cannot start a selection anywhere. The alternative is to let a long press on tap-only text select, as plain text does. UIKit ignores touches that hit other views, so our recognizers would have to move onto the selection view, filtered by region, and be wired against the system's private double-tap and tap-and-a-half recognizers. That is considerably more code that depends on UIKit's internals, so it was not chosen.
- **Handles near a link.** A handle's touch area can overlap a hit view. While there is a selection, touches within 22 pt of either end go to the selection view first, also outside the text's bounds. A handle right next to a link could be dragged over it **[tested]**; whether the distance suits a finger needs a device **[assumed]**.
- A tap on a link leaves the selection in place **[tested]**.
- **Ancestors:** taps on selectable text did not reach an ancestor's tap recognizer **[26.5]**. Someone who turns selection on in a list cell needs to know this, so the API comment says it.

### Scroll views

- Handles and scrolling do not compete: dragging a handle moved the selection and not the page **[tested]**.
- Scrolling at the edge is ours. While a handle is held within 44 pt of the visible edge, `ATRSelectionAutoscroller` scrolls the nearest enclosing scroll view at 60–900 pt/s, faster closer to the edge **[tested]**. Without this, a selection cannot grow past one screen by dragging.
- A finger at rest tells the system nothing, so while the text scrolls under it the selection view works out the range itself: the caret keeps its distance from the finger, and the end that is not dragged stays. The result stands in for the system's range until the next move, and for the range the system sets if the finger lifts first.
- The end that stays is the one the system keeps in its own range or, until it has moved the other, the one farther from the touch. The first version went by the last point the system asked about. It could pick the wrong end, which dropped the last word from the selection and sent the loupe to the other end of the text.
- On the first move after scrolling, `closestPositionToPoint:` answers for where the finger is, not for the stale point it is given. A real finger never rests completely; without this, each small move put the selection back by as far as the text had scrolled.
- Scrolling waits until the finger has moved 8 pt and the system has then placed the caret. Without the wait, touching a handle near an edge scrolled at once, and on iOS 17, where the caret was not placed yet, the selection jumped to the top of the text for a few frames.

### Text, layout, and transitions

| Change | Selection |
| --- | --- |
| New text with the same characters (other styles, colors, or overrides) | Kept, and widened again to whole nodes |
| New text with other characters | Cleared. No guessing where old text went |
| Width, Dynamic Type, line height mode, an image loading | Kept by offset; the rects are asked for again |
| Fewer lines or a shorter visible range | Cut to `visibleRange`; nil if nothing is left |
| `numericText` or `interpolate` running | The highlight is hidden and no selection can start. At the end it returns if the characters are the same **[tested]** |
| `setText(_:progress:)` | Kept, and the highlight follows every step, because each step is a real layout |
| Viewport rendering switched, appearance changed | Kept |
| Leaving the window, or losing first responder | Kept; the system hides the menu **[assumed]** |

Hiding during a transition is needed because the new layout is installed at once while the effect still draws glyphs on their way, so the highlight would sit in the wrong place.

"Same characters" is a comparison of the two UTF-16 texts, made only while there is a selection. A change during a handle drag first ends the drag.

## Drawing and performance

- The highlight belongs to the system and lives in its own view. Selecting never invalidates a tile or a render snapshot, with or without `rendersAsynchronously`.
- It lies over the text, so it tints glyphs slightly, unlike `UITextView`, which draws it below. Putting it below ours would hide it behind any run with an opaque `backgroundColor`. The color follows `tintColor` **[assumed]**.

Measured in the simulator, Release build, 1,033,889 characters in 2,500 paragraphs and 22,500 lines. A phone is slower.

| Operation | Time |
| --- | --- |
| Selection rects for all lines | 10–13 ms |
| Rects near the visible region only (77–125 rects) | 0.1–0.3 ms |
| Select All until the next main-queue turn, all rects | 37 ms |
| The same, visible rects only | 10 ms |
| `text(in:)` for everything (a full copy) | 1.1 ms |
| Word range in that document; in one 204,000-character paragraph | under 0.1 ms; 0.14 ms (first call 1 ms) |
| Sentence range in one 204,000-character paragraph | up to 1.3 ms |
| `closestPosition(to:)` | about 0.02 ms |

- **Dragging** asks for the rects of the whole selection on each update. For a very long selection that alone exceeds a frame, so with `isViewportRenderingEnabled` the selection view returns only rects within one screen of the visible region, and refreshes them as the text scrolls.
- The refresh uses `UITextSelectionDisplayInteraction.setNeedsSelectionUpdate`, which is iOS 17+ **[SDK]**. On iOS 15 and 16 all rects are returned.
- **Text is never copied whole for the system.** `textInRange:` copies only what is asked for. The full text is built once, when the user copies, and the string goes to the pasteboard as plain text.

## System behavior

| Behavior | Where it comes from | Confidence |
| --- | --- | --- |
| Long press, double tap, handles, loupe | `UITextInteraction` | **[tested]** |
| Copy, Select All | We implement `copy:`, `selectAll:`, and `canPerformAction:`; the system shows them | **[tested]** |
| Look Up, Translate, Search Web, Share | Added by the system | **[tested]**; a multi-paragraph selection led with Translate instead of Look Up |
| What those four act on | The original text from `textInRange:`, not the overrides, possibly with U+FFFC | **[assumed]** |
| Paste, Writing Tools, AutoFill | Not offered | **[26.5]** through `canPerformAction:` |
| Extra menu items | `editMenuForTextRange:suggestedActions:`, iOS 16+ | **[tested]** |
| ⌘A | `selectAll:` | **[tested]** |
| ⌘C, Shift-arrow | Responder actions and the tokenizer | **[assumed]** |

Copy is offered only when the result is not empty.

Select All with a sender shows the menu again after 0.2 s, as in the system's text view, unless the selection changes, the menu is hidden from code, or the view stops being first responder before that. It points at the visible part of the selection and nothing scrolls. `selectAll()` and `selectedRange` show no menu.

That menu and the one from `showEditMenu()` are ours. When a tap has just closed one, the interaction asks for its own, and `editMenuForTextRange:suggestedActions:` answers with an empty menu, which is not shown. Without this, the tap replaced one menu with another. The answer is the normal one if the finger moved or the selection is not what it was at touch down: holding another word selects it first, and closes our menu only when the finger lifts.

Differences between versions:

| Version | Difference |
| --- | --- |
| iOS 13 | `UITextInteraction` appears **[SDK]** |
| iOS 15 | Menu from `UIMenuController`; no way to add items in this design |
| iOS 16 | `UIEditMenuInteraction` and menu customization **[SDK]** |
| iOS 17 | New handles, cursor, and loupe, which `UITextInteraction` clients get automatically **[SDK]**; `UITextSelectionDisplayInteraction` becomes public, for refreshing and for showing a selection set in code |
| iOS 18 | `editable` on `UITextInput` **[SDK]**; on iOS 17.5 the keyboard stays away without it **[tested]** |
| iOS 15, 16, 18, 27 | Not tried |

Two points depend on how UIKit happens to work, and each fails softly:

- Showing a selection set in code relies on finding the `UITextSelectionDisplayInteraction` that `UITextInteraction` adds to `view.interactions`. If it is missing, as on iOS 15 and 16, the range is set and copyable but may not be highlighted until the user touches the text.
- Edge scrolling adds a target to the recognizers in `gesturesForFailureRequirements`. If the handle's recognizer is not among them, it does not scroll.

Sources: `UITextInteraction.h`, `UITextInput.h`, `UITextSelectionDisplayInteraction.h`, `UIEditMenuInteraction.h`, and `NSTextSelectionManager.h` in the 27.1 SDKs; [UITextInteraction](https://developer.apple.com/documentation/uikit/uitextinteraction), [Adopting system selection UI in custom text views](https://developer.apple.com/documentation/uikit/adopting-system-selection-ui-in-custom-text-views), and WWDC [2022 session 10071](https://developer.apple.com/videos/play/wwdc2022/10071/) and [2023 session 10058](https://developer.apple.com/videos/play/wwdc2023/10058/).

### Accessibility

`TextView` stays one static-text element. Its label stays the document text. VoiceOver's own text selection and per-link elements belong to the open roadmap item on richer accessibility.

## Alternatives

| Alternative | Why not |
| --- | --- |
| Our own handles, loupe, and menu | A lot of work that ages with every iOS release, and Look Up, Translate, and Share would be lost or rebuilt. Leo asked for the system component |
| `UITextSelectionDisplayInteraction` with our own gestures | iOS 17+ only, and every selection gesture would be ours. Its one advantage is a highlight below the text |
| An invisible `UITextView` on top | TextKit, a second layout that never matches ours line for line, and a second copy of the text |
| Only "copy everything" from a menu | Much smaller, but it is not selection. `copyText(in:)` makes it easy for a caller to build |
| `ATRTextDisplayView` as the `UITextInput` | The first sketch. Fewer views, but every text view would become a text input |
| Overrides as a text style | Would inherit and split runs, and the last one set would win per character, not per node |
| Overrides as a closure or a delegate method | Lets the text be decided late, but documents would stop being plain `Sendable` data, and off-main copying would be impossible. Set new text instead |
| Overrides that carry rich data (an image, HTML) | A different feature. The API can grow another modifier later |

## Tests

### Automated

- **Engine:** resolving overrides on text, images, groups, and paragraphs; nesting; empty overrides and their newlines; empty nodes; partly covered ranges; truncation through an override; the same layout with and without overrides; interpolation; dump.
- **Swift:** every row of the examples table; `copyText(in:)` off the main thread; modifier order; a custom node that uses `IR.Builder.copyText`.
- **`ATRTextSelectionView`,** called directly through `UITextInput`: positions across soft breaks, bidirectional text, clusters, gaps, and hidden text; every tokenizer unit in both directions; start and end rects for ranges on newlines and outside the visible region; widening in the setter; editing methods that change nothing; `canPerformAction:`.
- **View:** no selection view and no first responder by default; hit testing of plain and interactive text; layer order after tiles scroll in; drawing not invalidated by selecting; each row of the change table; one delegate call per change; every operation from code; the view is released with a selection.
- **Edit menu:** Select All by the user brings it back once, from code or after a change does not; a tap that closes it opens no other.
- **Edge scrolling:** speed, limits, waiting for the finger and the system, holding either handle at an edge in the order of the system's calls: the other end stays, a stale point is corrected, and the lift sets the right range. Called through `ATRSelectionAutoscroller` directly.
- **Performance:** rects near the viewport stay few in a long text.
- The Demo's Stress page turns selection on and off, selects, and shows the menu at random among its other steps.

The gesture system cannot be driven from unit tests, and test processes started with `simctl spawn` have no pasteboard, so gestures and copying are checked by hand on the Demo's Selection page.

### By hand

| Where | What | State |
| --- | --- | --- |
| Simulator, iOS 26.5 and 17.5 | Long press, double tap, handles, loupe, menu and an added item, copying, light and dark, right-to-left text, links | Done |
| The same | Selecting, clearing, copying, showing the menu, and scrolling to the selection from code | Done |
| The same, frame by frame | Dragging into an overridden node, a transition with a selection, scrolling a long selection with viewport rendering | Done |
| Simulator, iOS 26.5 and 17.5, frame by frame | Edge scrolling at both edges with small moves of the finger, reversing, and lifting while the text scrolls | Done |
| Simulator, iOS 26.5 and 17.5, frame by frame | Select All in the menu, closing and opening the menu by tapping, dragging a handle, holding another word; Select All with the text scrolled, by ⌘A, and from code | Done |
| iPad mini simulator, iOS 26.5 | Long press, menu, Command-A from a hardware keyboard, no keyboard or shortcut bar on screen; edge scrolling at the bottom, frame by frame | Done |
| Simulator, iOS 26.5 and 17.5 | The Stress page for 45 s | Done: no crash or hang |
| Device | Haptics, handles near links, dragging a long selection at 120 Hz | Open |
| iPad | Shift with the arrow keys, pointer selection | Open |
| iOS 15, 16, 18, 27 | No keyboard, menu, a selection set in code | Open |
| VoiceOver | Reading and tapping selectable text | Open |
