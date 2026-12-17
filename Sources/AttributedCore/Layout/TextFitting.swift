// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import CoreGraphics

public extension Attributed {
// Fits text into a width by narrowing the font's width axis and then
// tightening the tracking, never changing the size. Policy-free: the caller
// decides what is measured, for example a whole row of titles with their
// gaps, and what happens when nothing fits.
enum TextFitting {
    public struct Style: Hashable, Sendable {
        public var width: FontWidth
        public var tracking: CGFloat

        public init(width: FontWidth = .standard, tracking: CGFloat = 0) {
            self.width = width
            self.tracking = tracking
        }
    }

    public struct Limits: Hashable, Sendable {
        // Narrowest to natural `wdth`.
        public var width: ClosedRange<Double>
        // Tightest to loosest tracking, in points.
        public var tracking: ClosedRange<CGFloat>

        public init(width: ClosedRange<Double> = 47...100, tracking: ClosedRange<CGFloat> = -0.4...0) {
            self.width = width
            self.tracking = tracking
        }

        public var loosest: Style {
            Style(width: FontWidth(width.upperBound), tracking: tracking.upperBound)
        }

        public var tightest: Style {
            Style(width: FontWidth(width.lowerBound), tracking: tracking.lowerBound)
        }
    }

    // Width values are searched on the engine's quantization grid (0.1), so
    // the result is a value fonts are actually made for.
    static let widthStep = 0.1
    static let trackingStep: CGFloat = 0.01

    // The loosest style whose measured width is at most `availableWidth`,
    // or nil when even the tightest is wider. Tried in order: the loosest
    // style; the widest width at the loosest tracking; at the narrowest
    // width, the loosest tracking. Each search is a bisection, so `measure`
    // must not grow as the width or the tracking falls; it runs about 20
    // times at most.
    public static func fit(
        availableWidth: CGFloat,
        limits: Limits = Limits(),
        measure: (Style) throws -> CGFloat
    ) rethrows -> Style? {
        func fits(_ style: Style) throws -> Bool {
            try measure(style) <= availableWidth + 1e-6
        }

        let loosest = limits.loosest

        if try fits(loosest) {
            return loosest
        }

        // Grid indices of the width range: low fits, high does not.
        let lowestWidth = (limits.width.lowerBound / widthStep).rounded(.up)
        var high = (limits.width.upperBound / widthStep).rounded(.down)
        var low = lowestWidth

        if low < high, try fits(Style(width: FontWidth(low * widthStep), tracking: limits.tracking.upperBound)) {
            while high - low > 1 {
                let middle = ((low + high) / 2).rounded(.down)

                if try fits(Style(width: FontWidth(middle * widthStep), tracking: limits.tracking.upperBound)) {
                    low = middle
                } else {
                    high = middle
                }
            }

            return Style(width: FontWidth(low * widthStep), tracking: limits.tracking.upperBound)
        }

        let narrowest = FontWidth(max(lowestWidth * widthStep, limits.width.lowerBound))
        var tight = (limits.tracking.lowerBound / trackingStep).rounded(.up)
        var loose = (limits.tracking.upperBound / trackingStep).rounded(.down)

        guard try fits(Style(width: narrowest, tracking: tight * trackingStep)) else {
            return nil
        }

        while loose - tight > 1 {
            let middle = ((tight + loose) / 2).rounded(.down)

            if try fits(Style(width: narrowest, tracking: middle * trackingStep)) {
                tight = middle
            } else {
                loose = middle
            }
        }

        return Style(width: narrowest, tracking: tight * trackingStep)
    }

    // One text measured as unbounded lines (its widest paragraph), with the
    // style applied as document defaults. Text that sets its own width or
    // tracking keeps them, so it does not narrow.
    public static func fit(
        _ text: AttributedText,
        availableWidth: CGFloat,
        environment: TextEnvironment = .default,
        limits: Limits = Limits()
    ) -> Style? {
        fit(availableWidth: availableWidth, limits: limits) { style in
            text.applying(style).lower().layout(in: .unbounded, environment: environment).size.width
        }
    }
}
}

public extension Attributed.AttributedText {
    // Sets the fitted width and tracking as document defaults.
    func applying(_ style: Attributed.TextFitting.Style) -> Self {
        fontWidth(style.width).tracking(style.tracking)
    }
}
