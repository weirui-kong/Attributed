# Decisions

## Decision log

Newest last. Entries 1–33 are from 2026-10-13; 34 onward from 2026-10-14.

1. **Rewrite rather than refactor.** Swift DSL on top; an ObjC/C++ engine below; a CoreText-based display component comparable to `UITextView`.
2. **Display only**, with simple taps.
3. **No `NSAttributedString` export and no TextKit backend.** The whole v0.1 implementation, including its SwiftPM layout, tests, and demo, was deleted.
4. **Pure-Swift public API** with no `@objc` exposure. Lower layers prefer ObjC/C++.
5. **`ATR` prefix** for ObjC symbols and for the Swift facade aliases.
6. **Flat op stream plus resource tables** for the IR, with `Attributed.IR.*` naming and `lower(into:)` as the extension point.
7. **Sequential integer IDs** instead of UUIDs, for C struct mapping and a stable dump.
8. **`Link` became a `Text` modifier** (`.link(url)`). **`.onTap` applies to any node.** The hosting view dispatches taps. Spans may wrap whole paragraphs.
9. **Images:** one `Image` node; `ImageSource.resolved` / `.defer` selects the Image or AsyncImage pipeline; a fixed or adaptive size is required.
10. **Text gradients** with line, paragraph, and document modes. Equal configurations share a rect; document mode carries a performance warning; emoji are excluded by default; `TextView.appliesGradientToEmoji` opts them in.
11. **Documentation in `docs/`** doubles as the project's memory and is updated with every decision.
12. **Swift is a thin top-level wrapper.** Heavy computation lives in ObjC/C++, and all CoreText interaction is ObjC/C++ only.
13. **The IR moved into the engine.** `IR.Builder` forwards each call to `ATRDocumentBuilder`; the Swift DSL is unchanged. Swift no longer exposes ops or resource tables; `dump()` comes from C++.
14. **`GradientScope` replaces "rendering mode".** It is the lookup space that joins equal gradients into one continuous gradient. The parameter is `scope:`.
15. **ObjC headers never use `NS_ASSUME_NONNULL_BEGIN/END`.** Every pointer is annotated explicitly. The rule is recorded in `AGENTS.md`.
16. **Underlines are engine-drawn decorations**, not platform underlines, so they can use gradients. `UnderlineStyle` became a library struct (lines, pattern, optional thickness) instead of the `NSUnderlineStyle` bit set.
17. **Foreground is one fill (color or gradient)**, and so is the underline fill. This removes the ambiguity of a separate color and gradient where a child's color could not override a parent's gradient. An unset underline fill follows the foreground.
18. **Underline corners**: `.square`, `.radius(r)` clamped to half the thickness, or `.capsule`. They apply per drawn segment (each dash and dot). Equal adjacent underline runs on a line merge into one segment first.
19. **Layout follows YYText's ideas, not its code.** An immutable layout is computed for a given width and contains both the size and the full text layout. CoreText alone makes it safe on background threads.
20. **Viewport tiling is opt-in** on `ATRTextView`, with a default tile height of 256 pt. Tiles draw gradients from the layout's joined group rects (per scope), never from tile-local contents.
21. **Container options** cover maximum height, maximum lines, and a truncation token; exclusion paths and lazy layout come later. All of them are wanted.
22. **Line height modes for tall scripts**: `.typographic` keeps every line at the declared fonts' height (fallback fonts don't grow lines); `.glyphBounds` grows lines to the glyphs' measured ink extent. Ink extents are recorded in both modes so drawing never clips.
23. **Spacing semantics**: `lineSpacing` goes between lines of one paragraph, `paragraphSpacing` between paragraphs, and line height includes leading.
24. **Unsized AsyncImage placeholder**: zero width, and the height of the adjacent character (previous, else next, else the default font).
25. **Naming of the views:** the public Swift view is `Attributed.TextView` (alias `ATRTextView`); the internal ObjC view is `ATRTextDisplayView`.
26. **Viewport tiling follows the first enclosing scroll view**, observed through KVO on iOS and bounds notifications on macOS.
27. **Gestures live on hit views managed by the text view.** Tap takes a count (default 1); long press takes a minimum duration. The recognizer stack is split into an adapter (binding), a factory registry, a policy, and delegates, so new gesture kinds don't touch views.
28. **Interactions carry values.** `onTap` and `onLongPress` take a closure or a `value:` of any type. The delegate receives an `InteractionEvent` with the value, the UTF-16 range and text, the location, and the rects. `Interaction` is only `.action` or `.value`. A link is `.value(url)`. URL values open with the system unless the delegate declines.
29. **Nested interactions** keep the innermost interaction per gesture key (tap count, or long press), so different gestures on the same text coexist.
30. **`Group`** combines nodes without side effects, so several nodes can share one gesture.
31. **Target layout:** the Swift DSL and layout (`AttributedCore`) are split from the views (`AttributedUI`), and the ObjC facade is split into a model target (`AttributedEngineObjC`) and a view target (`AttributedViewObjC`). The C++ engine is grouped by pipeline stage. The view layer uses only the model's public ObjC API.
32. **Scroll observation lives on `didMoveToWindow`.** The view observes only inside a window and holds the scroll view strongly while observing; no unretained pointers.
33. **Stress page uses a fixed set of font sizes.** UIKit and CoreText cache every distinct font instance for the life of the process. With continuous random sizes, a 40-second run left 76,735 `UICTFont` objects and a 1.58 GB footprint, although no engine or view objects survived. With quantized sizes, the footprint stays between 23 and 38 MB, and `leaks` reports 0 leaks. Callers that generate font sizes dynamically should quantize them for the same reason.
34. **Applying a layout is always synchronous; only bitmap drawing may be asynchronous.**
    - Layout can be computed ahead of time on any thread as `PreparedText`. The view applies it synchronously when its inputs match, and otherwise lays out synchronously itself.
    - The view never has a pending layout. It never shows or reports a layout for other inputs, and `textLayout`, the hit views, and the intrinsic size always agree.
    - A view-level `layoutsAsynchronously` mode existed briefly and was removed for this reason.
    - `rendersAsynchronously` (drawing bitmaps) is the only asynchronous step inside the view.
35. **Fallback fonts come from a per-document cache.** CoreText does not share fallback font objects across typesetters. Measured on 1M mixed-script characters with complex styles, at first draw: 686 MB → 278 MB, and layout 2.3 s → 1.8 s. The cache is per document, not global, so it is freed with the document.
36. **Hit views follow the viewport.** With viewport rendering on, only interaction sets near the visible region get hit views. Hit views are pooled by gesture signature and reused by rebinding interaction IDs, which keeps their recognizers. Hit views stay synchronous on the main thread. A hit view in the middle of recognizing a gesture is never reused.
37. **The demo works around a LookinServer bug.**
    - The bug: LookinServer 1.2.8, the latest release, which upstream master still matches, hides every sublayer before a layer's solo screenshot. For layers over 20,000 pt, it returns early and never shows them again. A long text view (100K characters is about 67,000 pt) then stays blank after one Lookin capture.
    - The workaround: the demo's `LookinWorkaround` wraps `lks_soloScreenshotWithLowQuality:` and shows again whatever it hid. The library is unchanged.
    - Benchmark scroll metrics time main-thread work per frame with run loop observers, from wake-up to sleep after the Core Animation commit. Display-link intervals are quantized to the refresh interval, so they only count dropped frames.
38. **An image arriving relays out only its paragraph.** The previous layout's lines are reused for every other paragraph. This keeps the synchronous apply rule (#34) affordable for adaptive AsyncImages in long text. The Performance page uses fixed image sizes, so loading never relays out at all. In Async mode it also turns on `rendersAsynchronously`, so drawing, and with it image decoding, runs off the main thread. The `.defer` loader itself stays on the main actor by API.

39. **The package targets iOS 15.** A clean build for iOS 15 shows no availability warnings in the library, and the tests pass. No iOS 15 simulator runtime was installed, so this is compile-time compatibility, not a run on iOS 15. The demo stays at iOS 16 because it uses `OSAllocatedUnfairLock`. macOS stays at 13.

40. **`Spacer` is an attachment kind, not a new op.** It reuses U+FFFC ranges, run delegates, and gesture wrapping. Without a height it follows the unsized AsyncImage placeholder rule (adjacent character, else its own font), so a gap never changes line height. With a height it is baseline-aligned like a fixed image.
41. **Public text geometry comes before selection.** `TextLayout` gets public queries: lines, point to offset, offset to caret, range to selection rects, and granularity ranges. Callers need them for their own highlights and anchors. Selection will be built only on them, which proves they are sufficient.
    - Offsets are document-global UTF-16 (the `InteractionEvent.range` space). Coordinates are layout space, which equals the view's bounds.
    - Truncated text is outside `visibleRange` and has no rects. The truncation token maps to no source offset.
    - U+FFFC attachments and spacers are one `character` unit.
    - A point in a line or paragraph gap has no character index and snaps to the nearest line for `closestPosition`.
    - Selection rects use typographic line height. Bidi can split one line into several rects.
    - Lines are read by index, not copied as an array.
    - Design: [text-geometry.md](text-geometry.md).
42. **Text geometry is implemented as `atr::TextGeometry`**, a stateless view over the resolved document and the layout.
    - Paragraphs record their global start.
    - Truncation token runs are marked with a private attribute, and a truncated line's range is the text it shows.
    - Carets and selection rects are clamped to a finite container width, because whitespace at a soft break hangs past it.
    - Word and sentence boundaries use the current locale.
    - `LineMetrics` exposes no ink extent for now.
43. **Test coverage was widened to 235 tests** (macOS and the iOS Simulator). The new tests cover the resolver, the document builder, layout edge cases, incremental relayout, rendering, fallback fonts, DSL lowering, the display view, and the Swift text view. They found two bugs, both fixed:
    - **Empty truncation token.** With an empty token, CoreText keeps one run whose string range still covers the cut text, so a truncated line reported every character as visible. A truncated line's visible end now comes from its last glyph's character, widened to the whole composed sequence.
    - **Truncation token setter.** `ATRTextDisplayView` treats a nil token as U+2026 when matching layouts, but switching between nil and U+2026 still threw the layout away. The setter now compares the normalized tokens.

44. **Text transitions come from the author's other project, re-implemented on this engine's layers.** The motion and parameters are unchanged. The structure follows this repository:
    - Per-glyph atoms are computed in C++ (`atr::glyphAtoms`), since they need CoreText.
    - The bitmap and atoms cross as `ATRGlyphSnapshot`.
    - The host logic lives in `ATRTextDisplayView`.
    - The Metal effect is ObjC++ in the view target. Swift only resolves the effect and maps outcomes.
    - Design: [text-transitions.md](text-transitions.md).
45. **Glyph atoms are designed here, not copied.** The source's tiling code was not available.
    - Keys use an interned font identity (PostScript name and size) plus the glyph ID, so equal glyphs match across documents.
    - Tiles split at the middle of ink gaps and never overlap.
    - Zero-advance glyphs lend their ink to their base glyph.
    - `inkHeight` is at least the cap height, so separators roll as far as digits.
46. **The numeric effect is iOS only for now.** On macOS `begin` returns NO and the text is replaced (`.skipped`). The renderer store still answers `prewarm` (`failed`, then `alreadyFailed`).
47. **Changes to the effect.** Behavior is unchanged except for these:
    - A finish waits for asynchronous bitmaps, so `rendersAsynchronously` shows no blank frame.
    - The overlay is a `CAMetalLayer` view with a display link, not `MTKView`.
    - All tiles of a snapshot are uploaded in one command buffer.
    - Vertex buffers rotate through three, so a frame in flight is never overwritten.
    - The overlay layer uses sRGB.
    - A negative stagger span is clamped to zero.
48. **The comparison with SwiftUI is recorded, not tuned.** The Transitions demo page puts the effect above SwiftUI's own. Frame-by-frame recordings match on roll, blur, scale, direction, stagger, and the odometer rule.
    - Kept glyphs that slide start about 80 ms later in SwiftUI.
    - Trailing glyphs added to a growing number enter near their final place in SwiftUI.
    - Both differences were in the source implementation and are left as they are until the rule behind them is known.
49. **New headers in an umbrella `include/` directory need the explicit module cache cleared.** SwiftPM and Xcode reuse a precompiled module for the target, and it misses the new header ("expected a type"). Delete `.build/out/Intermediates.noindex/SwiftExplicitPrecompiledModules` (for `swift build`) or the same folder under DerivedData (for `xcodebuild`).
50. **The numeric text shader is compiled at build time.**
    - The source shader was compiled from a string at runtime, which takes tens of milliseconds. `ATRNumericText.metal` is now a resource of `AttributedViewObjC`, and SwiftPM and Xcode compile it into the target bundle's `default.metallib`. This was verified with `swift build`, `xcodebuild` for the iOS Simulator, and the Demo app bundle.
    - The cost: anyone building the package needs the Metal Toolchain, a separate download since Xcode 26 (`xcodebuild -downloadComponent MetalToolchain`). Without it the build fails at `CompileMetalFile`.
    - `prewarm` stays, because building the pipeline state still costs milliseconds on first use.

51. **Typography scope and layers (Leo, 2026-12-17).** Continuous font axes, Dynamic Type, measurement and fitting, style animation, baselines, and a marquee are all in scope, so media-kit's custom text controls can be built on `TextView`. Lower layers provide mechanisms without product policy; a new `AttributedComponents` target and product holds the upper layer (`FittingTextView`) and depends only on the public API of `AttributedCore` and `AttributedUI`. The compiler keeps it out of internal symbols; `package` symbols stay visible to it, so that part of the boundary is kept by review. Design: [typography.md](typography.md).
52. **A font value plus per-axis modifiers**, as in SwiftUI: `.font(.system(.subheadline))` sets a base, and `fontWeight`, `fontWidth`, `fontSize`, and `tracking` inherit one by one. Values are raw OpenType axis values (`wght` 1–1000, `wdth` percent), with named constants equal to the system's own (semibold 590, condensed 60, compressed 47). A named non-standard width does not add the system's weight compensation (+10 for regular, +60 for semibold).
53. **Fallback fonts follow weight and width, width on by default.** iOS drops a `wght` variation on the Chinese fallback, so the engine sets it. Width goes to a registered `wdth` axis when the fallback has one, else to PingFang UI's private `WDTH` axis by matching measured advance ratios. `Font.matchesFallbackWidth(false)` opts out per font.
54. **Style animation is a text transition kind**, `TextTransition.interpolate(_:)`, sharing the transition host, outcomes, and interruption rules. It needs the same document text on both sides; otherwise it is skipped.
55. **Row fitting stays in media-kit.** Gaps, caps, and measuring in the selected weight are app rules. The library offers the policy-free `TextFitting.fit(availableWidth:limits:measure:)`.
56. **Axis values are quantized before a font is created:** weight 0.5, width 0.1, size and optical size 0.1 pt (Leo chose the finer grid). This bounds the number of font instances that animation and fitting create (decision 33).
57. **Dynamic Type is a layout input.** `TextEnvironment` (content size category and legibility weight) sits next to the container: layouts record it, prepared text applies only when it matches, and `ATRDocument` keeps one font table per environment while sharing ops and resolved runs. Leo asked for the cleanest structure regardless of cost; this keeps documents immutable and needs no second lowering.
58. **Bold Text follows UIKit:** only fonts tied to a text style respond, moving one named weight step up (regular → semibold, semibold → heavy), interpolated between the steps for other weights.
59. **`TextView` baselines on iOS use hidden labels, set in the constraint pass.** `UIStackView` aligns baselines only of views that have one (labels, text fields) and aligns plain views by their tops, so the baseline proxies are hidden `UILabel`s whose own baselines are constrained onto the text's. The constants are set in `updateConstraints` from the layout at the current width, so a stack places its views in one pass; a layout pass that finds other baselines moves them and lays out the superview again.
60. **Interpolation details.** Two fonts can interpolate when they come from the same font file (`kCTFontURLAttribute`, or the `head` table for fonts that report no file); family names are not stable across variations. Colors blend component-wise in extended sRGB on both platforms, since AppKit's `blendedColorWithFraction:` blends in another space. `TextAnimation.default` is `.spring(duration: 0.35, bounce: 0)`.
61. **`FittingTextView` scrolls at the natural style.** When even the tightest style overflows, it shows the loosest one and loops, as media-kit's `TitleFitting` does: a marquee already shows the whole text, so narrowing it only costs legibility.

62. **Fonts are varied again from their base descriptor.** CoreText ignores an axis set to its default on a descriptor that already carries another value for it: an `.interpolate` from width 60 back to 100 started its first frame at 60, a one-frame flash Leo caught in the Demo. Realized fonts keep the variation-free descriptor they were made from, and `atr::varyFont` rebuilds from it. Checked frame by frame in screen recordings (and, from now on, every animation change is).
63. **Realized fonts are cached for the process (Leo, 2026-12-17).** Creating a varied font cost about ten times a one-line layout, so fitting a row of titles spent most of its time there. The cache keys on spec value, refinements, and environment, holds 1,024 fonts with their fallbacks, and evicts the least recently used. Chosen over a measuring cache in `TextFitting` (only fitting would gain) and over leaving it to media-kit.
64. **`FittingTextView.setText(_:transition:completion:)` (Leo, 2026-12-17)**, rather than exposing the inner text view or leaving the animation to media-kit. To keep every frame aligned, fitting text spans the full width and is aligned by its layout, through a new document-level `AttributedText.alignment(_:)` that paragraphs without an alignment inherit.
65. **Styles at a caller's progress: the view manages the ends (Leo, 2026-12-18).** `TextInterpolation(from:to:)` lowers the pair once; `TextView.setText(_:progress:)` builds the document for the progress in the view's own environment and lays it out at its own width, so Dynamic Type, width changes, size, and baselines need nothing from the caller. Chosen over `PreparedText.interpolating(from:to:progress:)` shown with `setText(_:)`, where the caller would prepare both ends for the view's width and environment and the view would lay out again whenever they differed. `TextLayout.interpolating(from:to:progress:)` is there either way for work off the main thread.
66. **Selection uses the system component (Leo, 2026-12-24).** `UITextInteraction(for: .nonEditable)` over a read-only `UITextInput`, not our own handles and menus. An internal ObjC view, present only while `isSelectable` is on, implements it, so UIKit's input methods stay out of the public Swift API. A prototype on iOS 26.5 showed that touches must hit that view itself and that the system draws the highlight. Design for 66–72: [text-selection.md](text-selection.md).
67. **`.copyText(_:)` overrides what any node copies as (Leo, 2026-12-24).** An empty string copies nothing. The outermost override wins, and an overridden node is selected as a whole, so the highlight and the copied text always match. The cost: an override on a whole paragraph can only be selected entirely.
68. **`Image` and `Spacer` copy as nothing by default (Leo, 2026-12-24).** `accessibilityLabel` describes a picture to VoiceOver and is rarely what belongs in pasted text.
69. **Interactive text keeps its own gestures (Leo, 2026-12-24).** A selection cannot start on a link, `onTap`, or `onLongPress`, but can be dragged across one. Letting it start there would depend on UIKit's private recognizers. The cost: a paragraph that is one `onTap` cannot start a selection.
70. **Selection stops at the visible text (Leo, 2026-12-24).** On truncated text, Select All copies only what is shown.
71. **macOS selection is a separate, later design (Leo, 2026-12-24).** AppKit has no equivalent before macOS 27, and `NSTextSelectionManager` there uses TextKit 2 types. `.copyText` and `copyText(in:)` work on macOS from the start.
72. **No self-drawing node in this work (Leo, 2026-12-24).** "自定义话的模块" means that any existing node can override its copied text.
73. **Common operations on the selection are methods of `TextView` (Leo asked, 2026-12-25).** `selectAll`, `clearSelection`, `select(_:at:)` by offset or point, `selectedText`, `copySelection`, `showEditMenu`, `hideEditMenu`, and `scrollRangeToVisible`. They cover what a caller would otherwise have to build from layout queries, a first responder, and a scroll view. What is one line on `selectedRange`, such as extending it, has no method.
74. **A handle drag is one change of `selectedRange`, when the finger lifts.** The system keeps its range to itself until then. Reporting the moves would mean guessing that range from its calls to `selectionRectsForRange:`.
75. **Edge scrolling is ours and computes the range itself while the finger rests**, because the system does not scroll for custom text input and learns nothing while text moves under a still finger. It starts only after the finger has moved and the system has placed the caret: on iOS 17 a drag begins before that, and the first version selected everything up to the top for a few frames. When the finger moves again after scrolling, the system still asks about where it was in the text, so the answer is given for where it is.
76. **A fallback without a weight axis takes the nearest face of its family.** Korean, and Chinese on iOS 17, stayed regular next to bold Latin, because CoreText picks a fallback's face from the base's weight trait and ignores a `wght` variation. Width on iOS 17 stays a limit of the system font; a synthetic squeeze was rejected.

## Open questions

- Default line height mode: `.typographic` (chosen) or `.glyphBounds`?
- Gradient defaults chosen without confirmation:
  - The default scope is `.paragraph`.
  - The rect uses typographic bounds rather than ink bounds.
  - Matching runs need not be adjacent.
  - Gradients apply to `Text` only. Should `Paragraph` get a gradient modifier as well?
- Text transitions: macOS support, migrating `blurReplace`, and whether to adopt SwiftUI's kept-glyph delay and trailing-glyph placement. See [text-transitions.md](text-transitions.md).
- Delete the legacy `docs/api`, `docs/guides`, and `docs/specifications`?
- Underline decorations, chosen without confirmation:
  - Should underlines skip descenders the way native iOS underlines do?
  - Should whole-word underlining (the old `byWord`) return?
  - Should strikethrough join as a second decoration kind?
