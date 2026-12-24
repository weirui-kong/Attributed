# Typography: Font Axes, Dynamic Type, Fitting, and Style Animation

Status: implemented: font specs and axes, fallback fonts, tracking, the environment (Dynamic Type and Bold Text), baselines, `TextFitting`, `TextTransition.interpolate`, styles at a caller's progress, and `FittingTextView`. The Demo's Typography page shows each. Decisions 51–65 in [decisions.md](decisions.md).

Code: engine [`FontVariations.hpp`](../../Sources/AttributedEngine/include/atr/font/FontVariations.hpp) (quantization, `createFont`, `followVariations`), refinements in [`Resolve.cpp`](../../Sources/AttributedEngine/resolve/Resolve.cpp); facade [`ATRFont.h`](../../Sources/AttributedEngineObjC/include/ATRFont.h) and `ATRFont.mm` (specs, realization), font tables per environment in `ATRDocument`; Swift [`Font.swift`](../../Sources/AttributedCore/DSL/Font.swift), [`TextEnvironment.swift`](../../Sources/AttributedCore/Layout/TextEnvironment.swift), [`TextFitting.swift`](../../Sources/AttributedCore/Layout/TextFitting.swift); `TextView` baselines and environment. Style animation: engine [`Interpolate.hpp`](../../Sources/AttributedEngine/include/atr/resolve/Interpolate.hpp), facade `ATRTextLayout (Interpolation)`, host effect `ATRInterpolatingTextTransition` in AttributedViewObjC, Swift `TextTransition.interpolate` and `TextAnimation`; at a caller's progress, `ATRDocument (Interpolation)`, `-[ATRTextDisplayView setDocumentInterpolatingFrom:to:progress:]`, and Swift [`TextInterpolation.swift`](../../Sources/AttributedCore/Layout/TextInterpolation.swift) with `TextView.setText(_:progress:)`. Components: [`FittingTextView.swift`](../../Sources/AttributedComponents/FittingTextView.swift). Tests: `FontVariationTests.mm`, `InterpolationTests.mm`, `FontTests.swift`, `TextFittingTests.swift`, `TypographyViewTests.swift`, `InterpolatingTransitionTests.mm`, `TextInterpolationTests.swift`, `TextViewInterpolationTests.swift`, `FittingTextViewTests.swift`.

The goal is that an app's custom text controls are built on `TextView` instead of working around `UILabel`: weight, width, and size can take any value; fonts follow Dynamic Type and Bold Text; a line can be measured and fitted to a width; and those values can be animated.

## Layers

Lower layers provide mechanisms without product policy. All of them are public and usable on their own. The upper layer is built only from the lower layers' public API, as selection will be built only on the public geometry queries (decision 41), which proves the lower layers are sufficient.

| Layer | Target | Pieces |
| --- | --- | --- |
| Engine | `AttributedEngine` (C++) | Font specs in the IR; per-axis inheritance; realizing a font for an environment (quantized); fallback fonts that follow weight and width; tracking; style interpolation between two resolved documents |
| Facade | `AttributedEngineObjC` | Text-style sizes and Bold Text weights from UIKit/AppKit; a font table per environment, cached in the document |
| Core | `AttributedCore` (Swift) | `Font`, `FontWeight`, `FontWidth`, `FontAxis`; `fontWeight` / `fontWidth` / `fontSize` / `tracking` modifiers; `TextEnvironment`; baselines on `TextLayout`; `TextFitting` |
| UI | `AttributedUI` (Swift) | `TextView` follows the environment from its traits; Auto Layout baselines; `TextTransition.interpolate` |
| Components | `AttributedComponents` (Swift, new product) | `FittingTextView`: one line that narrows, tightens, and finally scrolls as a marquee |

Rules that stay app policy, such as media-kit's row of titles with 16–28 pt gaps and water-filled caps, stay in the app. The app hands the row's total width to `TextFitting.fit`.

## Findings that shaped the design

Measured on macOS 27 and the iOS 26.5 Simulator.

- The system font is variable: `wdth` 30–100–150, `opsz` 17–28–96, `GRAD` 400–400–1000, `wght` 1–400–1000 (minimum–default–maximum). Rounded has `wght` and `GRAD`; New York (serif) has `opsz`, `wght`, `GRAD`; SF Mono has `wght` and a private `YAXS`.
- Named values: `UIFont.Weight` ultraLight 30.925, thin 110.725, light 274.315, regular 400, medium 510, semibold 590, bold 700, heavy 860, black 1000. `UIFont.Width` compressed 47, condensed 60, standard 100, expanded 132. A non-standard named width also raises the weight (regular → 410, semibold → 650); the library's continuous axes do not copy that compensation.
- Axis values can be fractional. CoreText clamps out-of-range values itself and ignores axes a font lacks, so the engine does not clamp.
- Changing a font's size keeps its variations, and the automatic optical size follows the new size.
- Bold Text (`legibilityWeight == .bold`) moves a text-style font one named step up: ultraLight → thin → light → regular, regular → semibold, medium → bold, semibold → heavy, bold and heavy → black. Fonts not tied to a text style (`systemFont(ofSize:weight:)`) ignore it.
- Text-style scaling is a per-style curve, not a ratio: subheadline 10 pt scales to 8 / 10 / 13 / 29 pt at XS / L / XXXL / AX5, while the style's own size goes 12 / 15 / 21 / 49.
- **The Chinese fallback (`.PingFangUITextSC`) is variable**, with a public `wght` (100–501–900) and private `WDTH` (1–500–1000) and `HGHT`. `WDTH` scales advances from about 0.80 to 1.20.
- **On iOS a `wght` variation does not reach the fallback font**: SF at 590 falls back to PingFang at 400. On macOS it does. A width variation reaches it on neither. Japanese kana fall back to `.CJKSymbolsFallbackSC` (`wght` only); Korean to Apple SD Gothic Neo (no axes).
- **On iOS 17.5 the Chinese fallback (`.PingFangSC`) has no axes.** It comes as separate faces from Ultralight to Semibold, all with the same advances, and kana fall back to it too. CoreText picks the face from the base's weight trait, as `UIFont.systemFont(ofSize:weight:)` sets it. A `wght` variation does not count: the fallback stays regular, on every system, for Korean as well. The system's own condensed font does not narrow Chinese there either.

## Core API

```swift
public extension Attributed {
    struct Font: Hashable, Sendable {
        // Bases.
        static func system(size: CGFloat, weight: FontWeight = .regular, width: FontWidth = .standard, design: Design = .default) -> Font
        static func system(_ style: TextStyle, weight: FontWeight? = nil, width: FontWidth? = nil, design: Design = .default, maximumPointSize: CGFloat? = nil) -> Font
        // A platform font as given; it does not follow Dynamic Type.
        static func custom(_ font: PlatformFont) -> Font
        // Scaled like UIFontMetrics(forTextStyle:).scaledFont(for:maximumPointSize:).
        static func custom(_ font: PlatformFont, relativeTo style: TextStyle, maximumPointSize: CGFloat? = nil) -> Font

        // Refinements return copies.
        func weight(_ value: FontWeight) -> Font
        func width(_ value: FontWidth) -> Font
        // For a text-style font: the size at the default category, still scaled.
        func size(_ value: CGFloat) -> Font
        func opticalSize(_ value: OpticalSize) -> Font           // .automatic (follows the size) or .fixed(Double)
        func variation(_ axis: FontAxis, _ value: Double) -> Font
        // Fallback fonts follow width (default true). See "Fallback fonts".
        func matchesFallbackWidth(_ enabled: Bool) -> Font

        static var body: Font { get }                            // and every other text style
        enum TextStyle { largeTitle, title1, title2, title3, headline, body, callout, subheadline, footnote, caption1, caption2 }
        enum Design { `default`, rounded, serif, monospaced }
        enum OpticalSize { automatic, fixed(Double) }
    }

    // OpenType `wght`, 1–1000. Literal values: `0.5` is not a UIFont.Weight.
    struct FontWeight: Hashable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        var value: Double
        static let ultraLight, thin, light, regular, medium, semibold, bold, heavy, black   // the system's values above
    }

    // OpenType `wdth`, a percentage of the normal width.
    struct FontWidth: Hashable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        var value: Double
        static let compressed /* 47 */, condensed /* 60 */, standard /* 100 */, expanded /* 132 */
    }

    struct FontAxis: Hashable, Sendable {                        // a four-character tag
        init(_ tag: String)
        static let weight, width, opticalSize, grade
    }

    struct TextEnvironment: Hashable, Sendable {
        var contentSizeCategory: ContentSizeCategory              // library enum, 12 cases, default .large
        var legibilityWeight: LegibilityWeight                    // .regular or .bold
        static let `default`: TextEnvironment
        init(traitCollection: UITraitCollection)                  // iOS
    }
}
```

Modifiers on `Text`, `Paragraph`, and `AttributedText` (document-wide defaults):

```swift
ATRAttributedText {
    ATRParagraph {
        ATRText("PNG")
        ATRText("JPEG").fontWeight(.semibold)
    }
}
.font(.system(.subheadline, maximumPointSize: 28))
.fontWidth(72.5)
.tracking(-0.2)
```

- `font(_ Font)` sets the base. The existing `font(_ PlatformFont)` stays and means `.custom(font)`.
- `fontWeight`, `fontWidth`, `fontSize`, and `tracking` inherit one by one, like SwiftUI's `fontWeight` and `fontWidth`. A child that sets only the weight keeps the inherited base, width, and size.
- `tracking` uses CoreText's tracking attribute (what `NSAttributedString.Key.tracking` maps to). The existing `kern` stays.
- Without any font, text uses `.body` on iOS and the system font size on macOS, as today, but now it follows Dynamic Type.

## Engine

### IR

- A new resource table of font specs (`ATRFontSpec`) replaces the table of platform fonts: base kind (system with design, or a given font), text style and maximum size, size, weight, width, optical size, explicit variations, and the fallback width flag. A `PlatformFont` lowers to a spec holding that font. Equal specs share an index, as fonts do today.
- `TextStyle` gains optional `fontWeight`, `fontWidth`, `fontSize`, and `tracking`. The resolver inherits each separately and interns every distinct combination of spec and overrides into the resolved document's font list, so `ResolvedTextStyle.font` indexes resolved fonts instead of specs. Specs without refinements keep their own index, so a document without refinements indexes fonts as before.
- `AttributedText` has the same modifiers as document defaults; they lower to the builder's document text style (`setDocumentTextStyle`).

### Realizing fonts for an environment

- `TextEnvironment` is a layout input next to the container: `document.layout(in: container, environment:)`. A layout records its environment, and `PreparedText` is applied by a view only when its environment matches, as the container must already match (decision 34).
- `ATRDocument` builds one `FontTable` per environment on first use and keeps it; the op stream and resolved runs are shared. A Dynamic Type change therefore neither lowers the DSL again nor calls image loaders again.
- For each resolved font the facade computes:
  1. the base descriptor: the system font with its design, or the given font;
  2. the size: a text style's size for the category, or a given size scaled by the style's metrics, capped by the maximum;
  3. the weight: with Bold Text, a text-style font's weight goes through the piecewise-linear map through the named steps above;
  4. the variations: weight, width, optical size, and explicit axes.
- Values are quantized before a font is created: weight 0.5, width 0.1, size and optical size 0.1 pt (decision 56). Tracking creates no font and is not quantized.
- UIKit's `UIFontMetrics` and `UIFont` are used off the main thread for sizes. Results are cached per (style, category, size, maximum) under a lock, so a layout calls UIKit at most once per value.
- Realized fonts are cached for the process by spec (by value), refinements, and environment, least recently used first out, 1,024 entries (decision 63). The system descriptor is cached per design and size. Each realized font carries its own `FallbackFontCache`, so every document that uses the font shares its fallbacks and the width matching. Measured in Release on macOS, a one-line layout of a new document costs about 19 µs for "Compression Quality" and 57 µs for "导出尺寸与压缩质量" when the fonts are cached, against 170 µs and 830 µs before. A font not yet cached costs about 35 µs more, so `fit` at a new width spends about 0.6 ms per text.
- A realized font keeps the variation-free descriptor it was made from (`FontTable::bases`). CoreText ignores an axis set to its default on a descriptor that already carries another value for it, so every font varied again (a fallback's width reference, an interpolated font) is built from that base with `atr::varyFont` (decision 62). A given font that already carries variations cannot return those axes to their defaults.

### Fallback fonts

`FallbackFontCache` derives each fallback from the realized font:

- **Weight:** a fallback with a `wght` axis gets the base's weight (CoreText clamps it). This fixes iOS, where Chinese stays regular otherwise.
- **Weight without an axis:** for a family of separate faces, such as Korean everywhere and Chinese on iOS 17, `atr::faceOfWeight` asks CoreText again with a system font whose weight trait matches the base's `wght` value, and takes the face if it is of the same family. Public families, which a given font falls back to, are looked up by name. The weight moves in steps, also during a style animation, and Chinese on iOS 17 gets no heavier than Semibold.
- **Width:** a fallback with a registered `wdth` axis gets the same value. A fallback with only the private `WDTH` axis (PingFang UI) gets the value whose advance ratio matches the base's. Both ratios are measured, not tabulated: the base's ratio is the advance of a Latin reference string at the requested width over the advance at 100, and PingFang's ratio is measured at its axis minimum, default, and maximum once per font. When PingFang reaches its own limit (about 0.80), Chinese stops narrowing while Latin goes on.
- **On iOS 17 Chinese keeps its width**: its font has no width axis. Stretching the glyphs instead would thin their vertical strokes, so the engine does not.
- `Font.matchesFallbackWidth(false)` turns the width rule off for one font. On by default.
- Risk: `WDTH` is private and undocumented. If a future system drops it, the width rule finds no axis and does nothing.

## Measurement and baselines

- One line's natural size: lay out in `TextContainer.unbounded` (`width: .infinity`); `size.width` is the widest paragraph.
- `TextLayout.firstBaseline` and `lastBaseline` (nil without lines), in layout coordinates.
- `TextView` on iOS returns two hidden `UILabel`s from `forFirstBaselineLayout` and `forLastBaselineLayout`, their own baselines held on the text's by a constraint whose constant is the baseline. Labels, not plain views: `UIStackView` aligns baselines only of views that have one and falls back to their tops otherwise.
- Once Auto Layout asks for a baseline view, the constants are set in `updateConstraints`, from the layout at the current width (or an unbounded one before the first pass), so views aligned to them are placed in the same layout pass. Views never aligned by a baseline skip this measuring. If the layout pass produces other baselines (the width changed what wraps), the constants move and the superview lays out again.
- On macOS it overrides `firstBaselineOffsetFromTop` and `lastBaselineOffsetFromBottom`.
- A `TextView` has no intrinsic width; its height follows the width it is given. In a horizontal stack give it a width, for example from `measuredSize(forWidth: .greatestFiniteMagnitude)`. `FittingTextView` has a natural intrinsic size.
- `TextView.textEnvironment` is the environment of its traits; prepare text for it to have the prepared layout applied as is.

## Fitting

```swift
public extension Attributed {
    enum TextFitting {
        struct Style: Hashable, Sendable { var width: FontWidth; var tracking: CGFloat }
        struct Limits: Hashable, Sendable {
            var width: ClosedRange<Double> = 47...100      // narrowest...natural
            var tracking: ClosedRange<CGFloat> = -0.4...0
        }
        // The loosest style whose measured width fits; nil when even the tightest does not.
        static func fit(availableWidth: CGFloat, limits: Limits = Limits(), measure: (Style) -> CGFloat) -> Style?
        // One text, measured as one unbounded line with the style applied as document defaults.
        static func fit(_ text: AttributedText, availableWidth: CGFloat, environment: TextEnvironment = .default, limits: Limits = Limits()) -> Style?
    }
}
```

- Order: the natural style (widest width, loosest tracking) first; then the widest width that fits at the loosest tracking; then, at the narrowest width, the loosest tracking that fits. Size never changes.
- Search: bisection on each range, assuming width does not grow as the axis value falls. Width stops at the quantization step (0.1); tracking at 0.01 pt. A row of N titles costs N × about 20 one-line layouts at most.
- `measure` lets the caller fit several texts together. media-kit sums its titles plus minimum gaps.

## Style animation

```swift
textView.setText(selected, transition: .interpolate(.spring(duration: 0.34)))
```

- `TextTransition.interpolate(_ animation: TextAnimation = .default)`; `TextAnimation` is `.linear(duration:)`, `.easeInOut(duration:)`, or `.spring(duration:bounce:)`.
- The old and new text must have the same document text, with attachments in the same places. Otherwise the transition is `.skipped` and the text is replaced.
- Interpolated per character range: size, weight, width, optical size, explicit axes present on both sides, tracking, kern, baseline offset, and color fills (foreground, background, underline). A font whose base differs (another design, text style, or given font) makes the transition `.skipped`. Values that cannot be interpolated (gradients, underline styles, interactions) take the new value at once.
- The ends match: at `t` 0 and 1 the fonts, fallbacks, and layout equal the two documents' own, so the first and last frames do not jump (`InterpolationTests.testFallbackTextMatchesTheEnds`).
- Engine: `atr::interpolate(a, b, t)` cuts both resolved documents at the union of their run boundaries and builds one resolved document and font table for `t`. A spring can overshoot; axis values past the font's range are clamped by CoreText.
- Host: each frame is laid out and drawn on the main thread, which is cheap for the short labels this is for. The view's size and intrinsic size are the new layout's from the first frame; drawing may extend past the bounds while it runs. A new `setText(_:transition: .interpolate)` while one runs starts from the current values. Interruption and completion follow the existing host rules ([text-transitions.md](text-transitions.md)).
- Two fonts can be interpolated when they come from one font file: the same `kCTFontURLAttribute`, or, for fonts that report none (the monospaced and rounded system fonts before they are varied), the same `head` table. Family names change with the variations and do not tell.

### At a progress the caller sets

For styles that follow something other than time, such as a scroll position (decision 65):

```swift
let styles = Attributed.TextInterpolation(from: small, to: large)   // lowers both, once

func scrollViewDidScroll(_ scrollView: UIScrollView) {
    readout.setText(styles, progress: progress(of: scrollView))
}

// Any thread:
Attributed.TextLayout.interpolating(from: smallLayout, to: largeLayout, progress: 0.4)
styles.layout(in: .unbounded, environment: environment, progress: 0.4)
```

- `TextLayout.interpolating(from:to:progress:)` is `to`'s text in `to`'s container and environment; at 0 and 1 the two layouts themselves; nil when the two cannot be interpolated (the same rules as `.interpolate`).
- The progress may leave 0...1, as a spring does, but must be finite: all three entry points stop on NaN or infinity as a programming error, like a text container's width (code review R1, Leo's pick).
- `TextInterpolation` holds the two texts, lowered once; make one per pair and keep it. `canInterpolate(in:)` and `layout(in:environment:progress:)` work on any thread.
- `TextView.setText(_:progress:)` runs no timer and has no completion. The display view keeps the two documents and shows one made for the progress and its environment, built again when Dynamic Type or Bold Text changes. The view then lays it out like any text, so its size, intrinsic size, `textLayout`, and baselines (one constraint pass, in a window) follow the progress. At 0 and 1 it shows each text's own document. Images and hit views carry over between progresses of one pair, since the attachments are in the same places.
- When the two cannot be interpolated it shows the end nearer to the progress and returns false. `text` is `from` while that is shown as itself, otherwise `to`, and interactions are that text's. Any other `text` or `setText` ends it; a running transition is interrupted.
- Cost: about 260 µs a frame in Release on macOS for a 14-character monospaced readout, including the styles, two layouts (the view's width and the unbounded one for its size), and drawing.
- Checked frame by frame in screen recordings of the Demo's scrolling card: the size and color change monotonically with the scroll position, and the baselines of the readout and of a label placed on it do not move.

## Components: `FittingTextView`

```swift
let label = ATRFittingTextView()
label.text = ATRAttributedText { ATRParagraph { "Compression" } }.font(.subheadline)
label.fitting = .automatic(TextFitting.Limits())   // or .fixed(style) chosen by the owner, or .none
label.marquee = .init(pause: 1.5, speed: 30, gap: 32, fadeWidth: 10)
```

- One line, never wrapped, truncated, or shrunk. With `.automatic` it fits itself; with `.fixed(style)` the owner fits a row and passes the shared style down.
- When even the tightest style overflows, it shows the natural style and loops as a marquee, as media-kit's `TitleFitting` does; a fixed style that overflows loops as it is. The marquee: pause, scroll to a second copy `gap` behind, repeat, with soft edges of `fadeWidth`. With Reduce Motion it stays at the start and fades out at the trailing edge. It stops when it leaves the window and starts over when it returns.
- Built from public API only: `TextView` (two of them for the loop), `TextFitting`, document-level modifiers, and the baselines. `package` symbols of the lower targets are visible to it too; the rule is kept by convention and review.
- Exposes `appliedStyle`, `overflows`, `isMarqueeing`, `textWidth`, and the text view's baselines, which align in a `UIStackView` in one layout pass. Its intrinsic size is one line at the applied style: the given one under `.fixed`, the natural one under `.automatic`; the height is the line's alone. It refits when its width or environment changes.
- While the text fits, the text views span the full width and the text is aligned by its layout (`AttributedText.alignment`, filled in from `alignment`; `.natural` follows the view's layout direction). Overflowing text is a strip from the leading edge.
- `setText(_:transition:completion:)` refits at once. While the old and the new text both fit, the transition runs in place, so every frame of `.interpolate` sits where the alignment puts it, centred or leading. Text that overflows before or after, or a view without a width, is replaced at once (`.skipped`).
- Inside a control that owns the touches and the accessibility element (a `UIButton`), set `isUserInteractionEnabled` and `isAccessibilityElement` to false; the inner text views are neither, so VoiceOver reads the control once.
