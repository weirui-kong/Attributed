// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import Foundation

public extension Attributed {
struct Text: AttributedInline, InlineStyled {
    let content: String
    var inlineStyle = InlineStyle()
    var url: URL?

    public init(_ content: String) {
        self.content = content
    }

    public func lower(into builder: inout IR.Builder) {
        let style = inlineStyle.lowered(into: &builder)

        guard style != IR.TextStyle() || url != nil else {
            builder.text(content)
            return
        }

        let span = IR.Span(
            textStyle: style,
            interaction: url.map { builder.register(.value($0), gesture: .tap()) }
        )

        builder.span(span) { builder in
            builder.text(content)
        }
    }
}
}

public extension Attributed.Text {
    // The font as given; it does not follow Dynamic Type.
    func font(_ value: PlatformFont) -> Self {
        withStyle { $0.font = .custom(value) }
    }

    // Each font modifier inherits separately, so a child that sets only the
    // weight keeps the inherited font, width, and size.
    func font(_ value: Attributed.Font) -> Self {
        withStyle { $0.font = value }
    }

    func fontWeight(_ value: Attributed.FontWeight) -> Self {
        withStyle { $0.fontWeight = value }
    }

    func fontWidth(_ value: Attributed.FontWidth) -> Self {
        withStyle { $0.fontWidth = value }
    }

    // For a text-style font, the size at the default content size category;
    // it is still scaled.
    func fontSize(_ value: CGFloat) -> Self {
        precondition(value.isFinite && value > 0, "A font size must be positive.")
        return withStyle { $0.fontSize = value }
    }

    // CoreText tracking in points; `kern` adds a fixed amount after each
    // character instead.
    func tracking(_ value: CGFloat) -> Self {
        withStyle { $0.tracking = value }
    }

    // The foreground is either a color or a gradient; the last one set wins.
    func foregroundColor(_ value: PlatformColor) -> Self {
        withStyle { $0.foreground = .color(value) }
    }

    func gradient(_ value: Attributed.TextGradient) -> Self {
        withStyle { $0.foreground = .gradient(value) }
    }

    func backgroundColor(_ value: PlatformColor) -> Self {
        withStyle { $0.backgroundColor = value }
    }

    func kern(_ value: CGFloat) -> Self {
        withStyle { $0.kern = value }
    }

    func baselineOffset(_ value: CGFloat) -> Self {
        withStyle { $0.baselineOffset = value }
    }

    // Without a color or gradient, the underline uses the text's foreground,
    // including a foreground gradient.
    func underline(
        _ style: Attributed.UnderlineStyle = .single,
        color: PlatformColor? = nil
    ) -> Self {
        withStyle {
            $0.underline = style
            $0.underlineFill = color.map { .color($0) }
        }
    }

    func underline(
        _ style: Attributed.UnderlineStyle = .single,
        gradient: Attributed.TextGradient
    ) -> Self {
        withStyle {
            $0.underline = style
            $0.underlineFill = .gradient(gradient)
        }
    }

    // A single tap carrying `url` as its value, like `onTap(value: url)`.
    // Link appearance is not implied; style the text explicitly.
    func link(_ url: URL) -> Self {
        var copy = self
        copy.url = url
        return copy
    }
}
