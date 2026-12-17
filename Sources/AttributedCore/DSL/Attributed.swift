// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import CoreGraphics

public enum Attributed {
public protocol AttributedNode {
    func lower(into builder: inout IR.Builder)
}

public protocol AttributedBlock: AttributedNode {}

public protocol AttributedInline: AttributedNode {}

@resultBuilder
public enum AttributedTextBuilder {
    public static func buildBlock(
        _ components: [any AttributedBlock]...
    ) -> [any AttributedBlock] {
        components.flatMap { $0 }
    }

    public static func buildExpression<N: AttributedBlock>(
        _ expression: N
    ) -> [any AttributedBlock] {
        [expression]
    }

    public static func buildOptional(
        _ component: [any AttributedBlock]?
    ) -> [any AttributedBlock] {
        component ?? []
    }

    public static func buildEither(
        first component: [any AttributedBlock]
    ) -> [any AttributedBlock] {
        component
    }

    public static func buildEither(
        second component: [any AttributedBlock]
    ) -> [any AttributedBlock] {
        component
    }

    public static func buildArray(
        _ components: [[any AttributedBlock]]
    ) -> [any AttributedBlock] {
        components.flatMap { $0 }
    }
}

@resultBuilder
public enum AttributedInlineBuilder {
    public static func buildBlock(
        _ components: [any AttributedInline]...
    ) -> [any AttributedInline] {
        components.flatMap { $0 }
    }

    public static func buildExpression<N: AttributedInline>(
        _ expression: N
    ) -> [any AttributedInline] {
        [expression]
    }

    public static func buildExpression(
        _ expression: String
    ) -> [any AttributedInline] {
        [Text(expression)]
    }

    public static func buildOptional(
        _ component: [any AttributedInline]?
    ) -> [any AttributedInline] {
        component ?? []
    }

    public static func buildEither(
        first component: [any AttributedInline]
    ) -> [any AttributedInline] {
        component
    }

    public static func buildEither(
        second component: [any AttributedInline]
    ) -> [any AttributedInline] {
        component
    }

    public static func buildArray(
        _ components: [[any AttributedInline]]
    ) -> [any AttributedInline] {
        components.flatMap { $0 }
    }
}

public struct AttributedText: InlineStyled {
    let children: [any AttributedBlock]
    // Document-wide defaults, inherited by every paragraph.
    var inlineStyle = InlineStyle()
    var alignment: Attributed.TextAlignment?

    public init(
        @AttributedTextBuilder content: () -> [any AttributedBlock]
    ) {
        children = content()
    }

    public func lower() -> IR.LoweredText {
        var builder = IR.Builder()
        builder.defaultAlignment = alignment

        for child in children {
            child.lower(into: &builder)
        }

        builder.setDocumentTextStyle(inlineStyle.lowered(into: &builder))
        return builder.finish()
    }
}
}

// Document-wide defaults. Paragraphs and text override them.
public extension Attributed.AttributedText {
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

    func foregroundColor(_ value: PlatformColor) -> Self {
        withStyle { $0.foreground = .color(value) }
    }

    func kern(_ value: CGFloat) -> Self {
        withStyle { $0.kern = value }
    }

    // For paragraphs that set no alignment of their own.
    func alignment(_ value: Attributed.TextAlignment) -> Self {
        var copy = self
        copy.alignment = value
        return copy
    }
}
