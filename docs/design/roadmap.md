# Roadmap

## P0: DSL and IR (pure Swift)

- [x] Delete the v0.1 sources, tests, and demo (recoverable from `def47d1`).
- [x] New package with tools 6.0 and the Swift 6 language mode; now three products (`Attributed`, `AttributedCore`, `AttributedUI`).
- [x] IR: op stream, styles, deduplicated resource tables, builder, dump.
- [x] Nodes `Text`, `Paragraph`, and `Image` lower through `lower(into:)`.
- [x] Interactions: the `.link(url)` text modifier and generic `.onTap`.
- [x] Images: `ImageSource.resolved` / `.defer`, required sizes, two pipelines.
- [x] `Spacer` node: a fixed width, with an inferred or explicit height.
- [x] Text gradients with line, paragraph, and document lookup scopes.
- [x] `ATR`-prefixed facade aliases.
- [x] Foreground as one fill (color or gradient); engine-drawn underline decorations with color or gradient fills and corners.
- [x] Snapshot tests passing on macOS and the iOS Simulator.
- [x] Commit and push the P0–P3 work.

## P1: Engine skeleton

- [x] `AttributedEngine` (C++20) and `AttributedEngineObjC` (ObjC++ facade, `ATR` prefix) targets.
- [x] Move the IR into the engine: Swift `IR.Builder` forwards each call; op stream, text pool, dedup, validation, and dump are ObjC++/C++.
- [x] ObjC++ engine tests for validation, escaping, dedup, and number formatting.
- [x] C++ style inheritance and the resolved run table.
- [x] Paragraph splitting with UTF-16 ranges for CoreText.
- [x] Test resolved runs against expected snapshots.

## P2: Layout

Design: [layout-and-rendering.md](layout-and-rendering.md).

- [x] Facade converts fonts to `CTFontRef` at `finish`; layout never touches UIKit or AppKit.
- [x] Immutable `ATRTextLayout` computed for a container, on any thread: size, lines, runs, attachment frames.
- [x] Paragraph and line layout on `CTTypesetter`: line and paragraph spacing, alignment, writing direction.
- [x] Attachment runs with fixed and adaptive sizing and alignment against font metrics.
- [x] Measurement through the same layout object (no separate measuring pass).
- [x] Gradient groups with joined rects per lookup scope, and merged underline segments.
- [x] Container limits: maximum height, maximum lines, end truncation with a token.
- [x] Line height modes: typographic (declared fonts) and glyph bounds; ink extents recorded per line.
- [x] Swift `TextContainer` / `TextLayout` with `Sendable` document and layout.
- [x] Shared fallback fonts per document (CoreText would create them per paragraph).
- [x] Incremental relayout when only attachment content sizes change.
- [ ] Exclusion paths.
- [ ] Lazy layout for very long documents (incompatible with `.document` gradient scope).

## P3: Display-only text view

- [x] Swift public `TextView` over the internal `ATRTextDisplayView`; no ObjC exposed.
- [x] Render snapshot with colors resolved on the main thread; synchronous or background drawing into layer bitmaps.
- [x] Opt-in viewport tiling (default tile height 256 pt) driven by the first enclosing scroll view; gradients from the layout's group rects.
- [x] CGContext drawing: text, backgrounds, underline decorations (patterns, double lines, corners), gradient fills for glyphs and underlines that skip emoji by default, images.
- [x] Color re-resolution on appearance change.
- [x] AsyncImage pipeline: `defer` closures after the initial render; redraw, or relayout for adaptive sizes.
- [x] Gestures through hit views: tap (count) and long press (duration), using a factory registry, a policy, bindings, and delegates.
- [x] Hit views follow the viewport and are reused by gesture signature.
- [x] Delegate events with attached values, text ranges, text, location, and rects.
- [x] Basic accessibility label.
- [x] Layout ahead of time: prepared text from any thread, applied synchronously by the view.
- [x] Relayout on Dynamic Type changes (P6).
- [ ] Richer accessibility (per-link elements).
- [ ] SwiftUI bridge.
- [x] New UIKit demo app (`Demo/AttributedDemo`): home list and a feature showcase; LookinServer for view debugging.
- [x] Demo Stress page: random lifecycle chains and background layout workers, with a hang watchdog.
- [x] Demo Performance page and FPS monitor. The page runs 1K–1M characters, English or mixed scripts, plain, random, or complex styles, sync or async, and times each stage. Launch argument `-benchmark size,script,style,mode`.
- [ ] Exclusion paths and lazy layout (from P2).

## P4: Text geometry and selection

Design: [text-geometry.md](text-geometry.md), [text-selection.md](text-selection.md).

- [x] Design the public geometry API and its semantics.
- [x] Engine: paragraph start table and global offset conversion.
- [x] Engine: line lookup by y and by offset; point to offset; caret rects.
- [x] Engine: selection rects with bidi splitting, truncation, and attachments.
- [x] Engine: granularity ranges (grapheme, word, sentence, line, paragraph).
- [x] ObjC facade and Swift value types on `TextLayout`, with tests.
- [x] Design read-only selection and copying (approved 2026-12-24).
- [x] Copied text on all platforms: `.copyText`, `copyText(in:)`, `selectableRange(for:)`.
- [x] Query gaps: `isWord(at:)`, `writingDirection(at:)`, faster `text(in:)`.
- [x] iOS selection: `isSelectable`, `selectedRange`, change callback, copying, keeping or clearing across changes.
- [x] iOS selection: edge scrolling, rects near the viewport, transitions, a selection set in code, handles near links.
- [x] iOS selection: operations from code (`selectAll`, `select(_:at:)`, `copySelection`, `showEditMenu`, `scrollRangeToVisible`, …).
- [x] iOS selection: menu items, Demo page, README; checked in the iOS 26.5 and 17.5 simulators.
- [ ] iOS selection: checks on a device, on iPad with a keyboard and pointer, with VoiceOver, and on iOS 15, 16, 18, and 27.
- [ ] macOS selection (separate design).

## P5: Text transitions

Design: [text-transitions.md](text-transitions.md).

- [x] Engine: per-glyph atoms with disjoint pixel-aligned tiles, interned font keys, and numeric flags.
- [x] `ATRGlyphSnapshot`: one bitmap plus its atoms.
- [x] Host in `ATRTextDisplayView`: begin, hand over at layout, relayout, finish after async bitmaps, and the four outcomes.
- [x] `numericText` on iOS: diff with odometer rule, springs, stagger, stretch, screen or view anchoring, and a Metal overlay synchronized with the Core Animation transaction.
- [x] Swift `TextTransition`, `TextView.setText(_:transition:completion:)`, and prewarm.
- [x] Demo page that shows the effect above SwiftUI's own.
- [ ] macOS overlay.
- [ ] `blurReplace`.

## P6: Typography

Design: [typography.md](typography.md).

- [x] Design the layers, font API, environment, fitting, animation, and component.
- [x] Engine: font specs in the IR, per-axis inheritance, tracking.
- [x] Facade: font tables per environment, quantized; text-style sizes and Bold Text weights.
- [x] Fallback fonts follow weight and width (PingFang `WDTH` by measured ratio).
- [x] Fallback families without a weight axis (Korean; Chinese on iOS 17) follow weight by face.
- [x] Swift `Font`, `FontWeight`, `FontWidth`, `FontAxis`, `TextEnvironment`, and the modifiers, including document-level ones.
- [x] `TextView` follows Dynamic Type and Bold Text; prepared text matches on the environment.
- [x] Baselines on `TextLayout` and for Auto Layout on `TextView`.
- [x] `TextFitting`.
- [x] `TextTransition.interpolate`.
- [x] Styles at a caller's progress: `TextLayout.interpolating`, `TextInterpolation`, `TextView.setText(_:progress:)`.
- [x] `AttributedComponents` product with `FittingTextView` and its marquee.
- [x] Demo Typography page.

Out of scope for now: editing and input methods.
