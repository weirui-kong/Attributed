// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import CoreGraphics
package import AttributedEngineObjC

public extension Attributed {
enum LineHeightMode: UInt8, Hashable, Sendable {
    // Typographic font metrics; tall glyphs may overlap neighboring lines,
    // as in UIKit text views.
    case typographic
    // Lines grow to contain every glyph's actual bounds, for example the
    // stacked marks of Thai or Myanmar.
    case glyphBounds
}

struct TextContainer: Hashable, Sendable {
    // Positive; `.infinity` disables wrapping and alignment.
    public var width: CGFloat
    public var maxHeight: CGFloat
    // Zero means unlimited.
    public var maximumNumberOfLines: Int
    // Appended where content is cut, styled like the character it follows.
    public var truncationToken: String
    public var lineHeightMode: LineHeightMode

    public init(
        width: CGFloat,
        maxHeight: CGFloat = .infinity,
        maximumNumberOfLines: Int = 0,
        truncationToken: String = "\u{2026}",
        lineHeightMode: LineHeightMode = .typographic
    ) {
        precondition(width > 0, "A text container needs a positive width.")
        precondition(maxHeight >= 0)
        precondition(maximumNumberOfLines >= 0)
        self.width = width
        self.maxHeight = maxHeight
        self.maximumNumberOfLines = maximumNumberOfLines
        self.truncationToken = truncationToken
        self.lineHeightMode = lineHeightMode
    }

    // No wrapping: each paragraph is one line, and the layout's width is the
    // widest paragraph's natural width.
    public static let unbounded = Self(width: .infinity)
}

// Immutable; the engine object it wraps is never mutated after creation.
struct TextLayout: @unchecked Sendable {
    package let engine: ATRTextLayout

    package init(engine: ATRTextLayout) {
        self.engine = engine
    }

    // Used width and total height, unrounded.
    public var size: CGSize {
        engine.size
    }

    public var lineCount: Int {
        Int(engine.lineCount)
    }

    public var isTruncated: Bool {
        engine.isTruncated
    }

    // The environment the fonts were realized for.
    public var environment: TextEnvironment {
        TextEnvironment(engineValue: engine.environment)
    }

    // Baselines of the first and last lines in layout coordinates; nil
    // without lines.
    public var firstBaseline: CGFloat? {
        engine.lineCount > 0 ? engine.line(at: 0).baseline : nil
    }

    public var lastBaseline: CGFloat? {
        engine.lineCount > 0 ? engine.line(at: engine.lineCount - 1).baseline : nil
    }
}
}

// Safe to call on any thread: layout runs on CoreText inside the engine.
public extension Attributed.IR.Document {
    func layout(
        in container: Attributed.TextContainer,
        environment: Attributed.TextEnvironment = .default
    ) -> Attributed.TextLayout {
        Attributed.TextLayout(
            engine: engine.layout(
                with: container.engineValue,
                environment: environment.engineValue,
                truncationToken: container.truncationToken,
                attachmentContentSizes: nil,
                previousLayout: nil
            )
        )
    }
}

public extension Attributed.IR.LoweredText {
    func layout(
        in container: Attributed.TextContainer,
        environment: Attributed.TextEnvironment = .default
    ) -> Attributed.TextLayout {
        document.layout(in: container, environment: environment)
    }
}

extension Attributed.TextContainer {
    package var engineValue: ATRTextContainer {
        ATRTextContainer(
            width: Double(width),
            maxHeight: Double(maxHeight),
            maximumNumberOfLines: UInt32(clamping: maximumNumberOfLines),
            lineHeightMode: ATRLineHeightMode(rawValue: lineHeightMode.rawValue)!
        )
    }
}

public extension Attributed {
// Text lowered and laid out ahead of display, for example on a background
// queue for a list cell, then shown with `TextView.setText(_:)` on the main
// thread. Immutable. Values attached with `onTap(value:)` or
// `onLongPress(value:)` travel with it and are later delivered on the main
// thread, so they must be safe to use there.
struct PreparedText: @unchecked Sendable {
    public let text: AttributedText
    public let lowered: IR.LoweredText
    public let layout: TextLayout

    // `lowered` must come from `text`, and `layout` from `lowered`.
    public init(text: AttributedText, lowered: IR.LoweredText, layout: TextLayout) {
        precondition(layout.engine.document === lowered.document.engine, "The layout belongs to other text.")
        self.text = text
        self.lowered = lowered
        self.layout = layout
    }

    public var size: CGSize {
        layout.size
    }
}
}

public extension Attributed.AttributedText {
    // Safe to call on any thread. `.defer` image loaders are not run; the
    // text view runs them after it shows the text.
    // A text view applies it only when its own environment matches.
    func prepare(
        in container: Attributed.TextContainer,
        environment: Attributed.TextEnvironment = .default
    ) -> Attributed.PreparedText {
        let lowered = lower()
        return Attributed.PreparedText(
            text: self,
            lowered: lowered,
            layout: lowered.layout(in: container, environment: environment)
        )
    }
}
