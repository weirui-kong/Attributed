// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import CoreGraphics

public extension Attributed {
// OpenType `wght`, 1–1000. The named values are the system font's own, so
// `.semibold` matches `UIFont.Weight.semibold` (590), not CSS (600).
struct FontWeight: Hashable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public var value: Double

    public init(_ value: Double) {
        precondition(value.isFinite, "A font weight must be finite.")
        self.value = value
    }

    public init(floatLiteral value: Double) {
        self.init(value)
    }

    public init(integerLiteral value: Int) {
        self.init(Double(value))
    }

    public static let ultraLight = Self(30.925)
    public static let thin = Self(110.725)
    public static let light = Self(274.315)
    public static let regular = Self(400)
    public static let medium = Self(510)
    public static let semibold = Self(590)
    public static let bold = Self(700)
    public static let heavy = Self(860)
    public static let black = Self(1000)
}

// OpenType `wdth`, a percentage of the normal width. The named values are
// the system font's own. Unlike `UIFont.Width`, a named width here does not
// also raise the weight.
struct FontWidth: Hashable, Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public var value: Double

    public init(_ value: Double) {
        precondition(value.isFinite, "A font width must be finite.")
        self.value = value
    }

    public init(floatLiteral value: Double) {
        self.init(value)
    }

    public init(integerLiteral value: Int) {
        self.init(Double(value))
    }

    public static let compressed = Self(47)
    public static let condensed = Self(60)
    public static let standard = Self(100)
    public static let expanded = Self(132)
}

// A variation axis by its four-character tag.
struct FontAxis: Hashable, Sendable {
    public let tag: UInt32

    public init(_ tag: String) {
        let scalars = Array(tag.unicodeScalars)
        precondition(scalars.count == 4 && scalars.allSatisfy(\.isASCII), "An axis tag has four ASCII characters.")
        self.tag = scalars.reduce(0) { $0 << 8 | $1.value }
    }

    public static let weight = Self("wght")
    public static let width = Self("wdth")
    public static let opticalSize = Self("opsz")
    public static let grade = Self("GRAD")
}

// What a font is before it is realized for a `TextEnvironment`: the system
// font in a design, or a given platform font; optionally tied to a text
// style so it follows Dynamic Type and Bold Text; with axis values. Values
// outside a font's axis ranges are clamped, and axes the font lacks are
// ignored.
struct Font: Hashable, @unchecked Sendable {
    public enum TextStyle: UInt8, Hashable, Sendable {
        case largeTitle = 1
        case title1
        case title2
        case title3
        case headline
        case body
        case callout
        case subheadline
        case footnote
        case caption1
        case caption2
    }

    public enum Design: UInt8, Hashable, Sendable, CaseIterable {
        case `default`
        case rounded
        case serif
        case monospaced
    }

    public enum OpticalSize: Hashable, Sendable {
        // Follows the point size.
        case automatic
        case fixed(Double)
    }

    enum Base: Hashable {
        case system(Design)
        case custom(PlatformFont)
    }

    var base: Base
    var textStyle: TextStyle?
    var size: CGFloat?
    var maximumPointSize: CGFloat?
    var weightValue: FontWeight?
    var widthValue: FontWidth?
    var opticalSizeValue = OpticalSize.automatic
    var variations: [FontAxis: Double] = [:]
    var matchesFallbackWidthValue = true

    init(base: Base) {
        self.base = base
    }

    public static func system(
        size: CGFloat,
        weight: FontWeight = .regular,
        width: FontWidth = .standard,
        design: Design = .default
    ) -> Font {
        precondition(size.isFinite && size > 0, "A font size must be positive.")
        var font = Font(base: .system(design))
        font.size = size
        font.weightValue = weight
        font.widthValue = width
        return font
    }

    // Follows Dynamic Type and Bold Text. Without a weight, the style's own
    // weight applies (semibold for headline).
    public static func system(
        _ style: TextStyle,
        weight: FontWeight? = nil,
        width: FontWidth? = nil,
        design: Design = .default,
        maximumPointSize: CGFloat? = nil
    ) -> Font {
        var font = Font(base: .system(design))
        font.textStyle = style
        font.weightValue = weight
        font.widthValue = width
        font.maximumPointSize = maximumPointSize
        return font
    }

    // The font as given; it does not follow Dynamic Type.
    public static func custom(_ font: PlatformFont) -> Font {
        Font(base: .custom(font))
    }

    // Scaled like `UIFontMetrics(forTextStyle:).scaledFont(for:maximumPointSize:)`.
    public static func custom(
        _ font: PlatformFont,
        relativeTo style: TextStyle,
        maximumPointSize: CGFloat? = nil
    ) -> Font {
        var result = Font(base: .custom(font))
        result.textStyle = style
        result.maximumPointSize = maximumPointSize
        return result
    }

    public func weight(_ value: FontWeight) -> Font {
        var copy = self
        copy.weightValue = value
        return copy
    }

    public func width(_ value: FontWidth) -> Font {
        var copy = self
        copy.widthValue = value
        return copy
    }

    // For a text-style font, the size at the default content size category;
    // it is still scaled.
    public func size(_ value: CGFloat) -> Font {
        precondition(value.isFinite && value > 0, "A font size must be positive.")
        var copy = self
        copy.size = value
        return copy
    }

    public func opticalSize(_ value: OpticalSize) -> Font {
        var copy = self
        copy.opticalSizeValue = value
        return copy
    }

    // Applied after the named axes, so it can override them.
    public func variation(_ axis: FontAxis, _ value: Double) -> Font {
        precondition(value.isFinite, "An axis value must be finite.")
        var copy = self
        copy.variations[axis] = value
        return copy
    }

    // Whether fallback fonts, such as the Chinese system font, follow this
    // font's width. On by default; see docs/design/typography.md.
    public func matchesFallbackWidth(_ enabled: Bool) -> Font {
        var copy = self
        copy.matchesFallbackWidthValue = enabled
        return copy
    }

    public static var largeTitle: Font { .system(.largeTitle) }
    public static var title1: Font { .system(.title1) }
    public static var title2: Font { .system(.title2) }
    public static var title3: Font { .system(.title3) }
    public static var headline: Font { .system(.headline) }
    public static var body: Font { .system(.body) }
    public static var callout: Font { .system(.callout) }
    public static var subheadline: Font { .system(.subheadline) }
    public static var footnote: Font { .system(.footnote) }
    public static var caption1: Font { .system(.caption1) }
    public static var caption2: Font { .system(.caption2) }
}
}
