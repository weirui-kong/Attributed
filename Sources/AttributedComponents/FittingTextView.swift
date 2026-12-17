// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import AttributedCore
import AttributedUI
import Foundation
import QuartzCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public extension Attributed {
// One line of text that never wraps, truncates, or shrinks its type. It
// narrows the font's width axis and tightens the tracking to fit
// (`TextFitting`); when the text is still wider than the view, it loops as a
// marquee: a pause at the start, a scroll to a second copy `gap` behind,
// and again, with soft edges. With Reduce Motion it stays at the start and
// fades out at the trailing edge. It stops when it leaves the window and
// starts over when it returns. Main thread only.
//
// Built only from the public API of AttributedCore and AttributedUI.
@MainActor
final class FittingTextView: PlatformView {
    public enum Fitting: Hashable, Sendable {
        // The text as given.
        case none
        // Fitted to the view's width within the limits.
        case automatic(TextFitting.Limits)
        // A style chosen by the owner, for example one shared by a row.
        case fixed(TextFitting.Style)
    }

    public struct Marquee: Hashable, Sendable {
        // Seconds at the start of each loop.
        public var pause: TimeInterval
        // Points per second.
        public var speed: CGFloat
        // Between the end of the text and its second copy.
        public var gap: CGFloat
        // Of the soft edges.
        public var fadeWidth: CGFloat

        public init(pause: TimeInterval = 1.5, speed: CGFloat = 30, gap: CGFloat = 32, fadeWidth: CGFloat = 10) {
            precondition(pause >= 0 && speed > 0 && gap >= 0 && fadeWidth >= 0)
            self.pause = pause
            self.speed = speed
            self.gap = gap
            self.fadeWidth = fadeWidth
        }
    }

    static let marqueeKey = "marquee"

    // One line: use a single paragraph.
    public var text: AttributedText? {
        didSet {
            if !isSettingTextWithTransition {
                contentChanged()
            }
        }
    }

    public var fitting = Fitting.automatic(TextFitting.Limits()) {
        didSet {
            if fitting != oldValue {
                contentChanged()
            }
        }
    }

    public var marquee = Marquee() {
        didSet {
            if marquee != oldValue {
                setNeedsRelayout()
            }
        }
    }

    // Where the text sits while it fits, unless its paragraph sets an
    // alignment of its own. Overflowing text starts at the leading edge.
    public var alignment = TextAlignment.natural {
        didSet {
            if alignment != oldValue {
                fittedWidth = nil
                setNeedsRelayout()
            }
        }
    }

    // The style shown; nil with `.none` or without text.
    public private(set) var appliedStyle: TextFitting.Style?
    // The text is wider than the view, so it scrolls, or fades out under
    // Reduce Motion.
    public private(set) var overflows = false
    public private(set) var isMarqueeing = false
    // The shown text's width in the applied style.
    public private(set) var textWidth: CGFloat = 0

    private let strip = PlatformView()
    private let primary = TextView()
    private let copy = TextView()
    private let fade = CAGradientLayer()
    private let reducesMotion: @MainActor () -> Bool
    private var textHeight: CGFloat = 0
    private var naturalSize = CGSize.zero
    private var fittedWidth: CGFloat?
    private var marqueeShape: (distance: CGFloat, duration: TimeInterval)?
    private var environment = TextEnvironment.default
    // The fitted text as the text views show it.
    private var shownText: AttributedText?
    private var isSettingTextWithTransition = false

    public init(reducesMotion: @escaping @MainActor () -> Bool = FittingTextView.systemReducesMotion) {
        self.reducesMotion = reducesMotion
        super.init(frame: .zero)
        configure()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }

    // Replaces the text with a transition, refitted to the current width at
    // once. While the old and the new text both fit, the text views keep the
    // full width and the text is aligned by its layout, so every frame of an
    // `.interpolate` transition sits where the alignment puts it. Text that
    // overflows before or after is replaced at once (`.skipped`), as are
    // views without a width.
    public func setText(
        _ newText: AttributedText?,
        transition: TextTransition,
        completion: ((TextTransitionOutcome) -> Void)? = nil
    ) {
        let wasShowingFittedText = shownText != nil && !overflows && fittedWidth == bounds.width
        isSettingTextWithTransition = true
        text = newText
        isSettingTextWithTransition = false
        measureNaturalSize()
        invalidateIntrinsicContentSize()

        let width = bounds.width
        fittedWidth = width
        refit(width: width)
        copy.text = shownText

        guard wasShowingFittedText, newText != nil, !overflows, width > 0 else {
            primary.text = shownText
            updateAccessibilityLabel()
            layoutStrip()
            completion?(.skipped)
            return
        }

        layoutStrip()
        primary.setText(shownText, transition: transition, completion: completion)
        updateAccessibilityLabel()
    }

    public static func systemReducesMotion() -> Bool {
        #if canImport(UIKit)
        UIAccessibility.isReduceMotionEnabled
        #elseif canImport(AppKit)
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    // The natural width (the loosest style) and the line height, so Auto
    // Layout offers the room the text wants before it is fitted.
    public override var intrinsicContentSize: CGSize {
        CGSize(width: ceil(naturalSize.width), height: ceil(naturalSize.height))
    }

    #if canImport(UIKit)
    public override func sizeThatFits(_ size: CGSize) -> CGSize {
        intrinsicContentSize
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        relayout()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsRelayout()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        let current = TextEnvironment(traitCollection: traitCollection)

        if current != environment {
            environment = current
            contentChanged()
        }
    }

    public override var forFirstBaselineLayout: UIView {
        primary.forFirstBaselineLayout
    }

    public override var forLastBaselineLayout: UIView {
        primary.forLastBaselineLayout
    }
    #elseif canImport(AppKit)
    public override var isFlipped: Bool {
        true
    }

    public override func layout() {
        super.layout()
        relayout()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        setNeedsRelayout()
    }

    public override var firstBaselineOffsetFromTop: CGFloat {
        strip.frame.minY + primary.firstBaselineOffsetFromTop
    }

    public override var lastBaselineOffsetFromBottom: CGFloat {
        bounds.height - strip.frame.minY - (primary.textLayout?.lastBaseline ?? 0)
    }
    #endif

    private func configure() {
        #if canImport(UIKit)
        clipsToBounds = true
        isAccessibilityElement = true
        accessibilityTraits = .staticText
        environment = TextEnvironment(traitCollection: traitCollection)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reduceMotionChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil
        )
        #elseif canImport(AppKit)
        wantsLayer = true
        strip.wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(reduceMotionChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil
        )
        #endif

        for view in [primary, copy] {
            #if canImport(UIKit)
            view.isAccessibilityElement = false
            view.isUserInteractionEnabled = false
            #elseif canImport(AppKit)
            view.setAccessibilityElement(false)
            #endif
            strip.addSubview(view)
        }

        addSubview(strip)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    @objc private func reduceMotionChanged() {
        setNeedsRelayout()
    }

    private func contentChanged() {
        fittedWidth = nil
        measureNaturalSize()
        // Shown unfitted until the next layout pass fits it; the text view
        // also provides the accessibility label.
        primary.text = text
        copy.text = nil
        invalidateIntrinsicContentSize()
        setNeedsRelayout()
        updateAccessibilityLabel()
    }

    private func updateAccessibilityLabel() {
        #if canImport(UIKit)
        accessibilityLabel = primary.accessibilityLabel
        #elseif canImport(AppKit)
        setAccessibilityLabel(primary.accessibilityLabel())
        #endif
    }

    private func measureNaturalSize() {
        guard let text else {
            naturalSize = .zero
            return
        }

        let natural: AttributedText

        switch fitting {
        case .none:
            natural = text
        case let .automatic(limits):
            natural = text.applying(limits.loosest)
        case let .fixed(style):
            natural = text.applying(style)
        }

        naturalSize = natural.lower().layout(in: .unbounded, environment: environment).size
    }

    private func setNeedsRelayout() {
        #if canImport(UIKit)
        setNeedsLayout()
        #elseif canImport(AppKit)
        needsLayout = true
        #endif
    }

    // Fits the text to `width` and decides how it is shown; the text views
    // are left to the caller.
    private func refit(width: CGFloat) {
        guard let text else {
            appliedStyle = nil
            textWidth = 0
            textHeight = 0
            overflows = false
            shownText = nil
            return
        }

        let style: TextFitting.Style?

        switch fitting {
        case .none:
            style = nil
        case let .fixed(fixed):
            style = fixed
        case let .automatic(limits):
            style = width > 0
                ? TextFitting.fit(text, availableWidth: width, environment: environment, limits: limits) ?? limits.loosest
                : limits.loosest
        }

        let fitted = style.map { text.applying($0) } ?? text
        let size = fitted.lower().layout(in: .unbounded, environment: environment).size
        appliedStyle = style
        textWidth = size.width
        textHeight = size.height
        overflows = textWidth > width + 0.5
        shownText = overflows ? fitted : fitted.alignment(layoutAlignment)
    }

    private func relayout() {
        let width = bounds.width

        if fittedWidth != width {
            fittedWidth = width
            refit(width: width)
            primary.text = shownText
            copy.text = shownText
        }

        layoutStrip()
    }

    // Fitting text spans the full width, aligned by its layout; overflowing
    // text is a strip of two copies that scrolls.
    private func layoutStrip() {
        let shownWidth = ceil(textWidth)
        let height = ceil(textHeight)
        let top = max(0, floor((bounds.height - height) / 2))

        if overflows {
            strip.frame = CGRect(x: 0, y: top, width: shownWidth * 2 + marquee.gap, height: height)
            primary.frame = CGRect(x: 0, y: 0, width: shownWidth, height: height)
            copy.frame = CGRect(x: shownWidth + marquee.gap, y: 0, width: shownWidth, height: height)
        } else {
            let lineWidth = max(bounds.width, shownWidth)
            strip.frame = CGRect(x: 0, y: top, width: lineWidth, height: height)
            primary.frame = CGRect(x: 0, y: 0, width: lineWidth, height: height)
            copy.frame = primary.frame
        }

        updateMarquee(distance: shownWidth + marquee.gap)
    }

    // `.natural` follows the view's layout direction, as UIKit controls do,
    // rather than the text's own direction.
    private var layoutAlignment: TextAlignment {
        guard alignment == .natural else {
            return alignment
        }

        #if canImport(UIKit)
        return effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        #elseif canImport(AppKit)
        return userInterfaceLayoutDirection == .rightToLeft ? .right : .left
        #endif
    }

    // UIKit layers always exist; AppKit ones only once layer-backed.
    private static func backingLayer(of view: PlatformView) -> CALayer? {
        view.layer
    }

    private func updateMarquee(distance: CGFloat) {
        let reduced = reducesMotion()
        let runs = overflows && !reduced && window != nil
        copy.isHidden = !runs

        guard let stripLayer = Self.backingLayer(of: strip) else {
            return
        }

        if runs {
            let duration = marquee.pause + Double(distance / marquee.speed)

            if !isMarqueeing || marqueeShape?.distance != distance || marqueeShape?.duration != duration {
                let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
                animation.values = [0, 0, -distance]
                animation.keyTimes = [0, NSNumber(value: marquee.pause / duration), 1]
                animation.duration = duration
                animation.repeatCount = .infinity
                // Kept across backgrounding; removed when the view leaves
                // its window.
                animation.isRemovedOnCompletion = false
                stripLayer.removeAnimation(forKey: Self.marqueeKey)
                stripLayer.add(animation, forKey: Self.marqueeKey)
                marqueeShape = (distance, duration)
            }
        } else {
            stripLayer.removeAnimation(forKey: Self.marqueeKey)
            marqueeShape = nil
        }

        isMarqueeing = runs
        updateFade()
    }

    // Both edges while scrolling; only the trailing one while held still.
    private func updateFade() {
        guard let hostLayer = Self.backingLayer(of: self) else {
            return
        }

        guard overflows, bounds.width > 0 else {
            hostLayer.mask = nil
            return
        }

        let edge = NSNumber(value: Double(min(0.5, marquee.fadeWidth / bounds.width)))
        let clear = CGColor(gray: 0, alpha: 0)
        let opaque = CGColor(gray: 0, alpha: 1)

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        if isMarqueeing {
            fade.colors = [clear, opaque, opaque, clear]
            fade.locations = [0, edge, NSNumber(value: 1 - edge.doubleValue), 1]
        } else {
            fade.colors = [opaque, opaque, clear]
            fade.locations = [0, NSNumber(value: 1 - edge.doubleValue), 1]
        }

        fade.frame = hostLayer.bounds
        hostLayer.mask = fade
        CATransaction.commit()
    }
}
}
