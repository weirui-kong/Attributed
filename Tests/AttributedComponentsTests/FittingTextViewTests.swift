// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import AttributedComponents
import AttributedCore
import AttributedUI
import XCTest

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias FittingTextView = Attributed.FittingTextView
private typealias TextFitting = Attributed.TextFitting

private var title: AttributedText {
    AttributedText { Paragraph { "Compression Quality" } }.font(.system(size: 17))
}

private var naturalWidth: CGFloat {
    title.lower().layout(in: .unbounded).size.width
}

@MainActor
final class FittingTextViewTests: XCTestCase {
    #if canImport(UIKit)
    private var window: UIWindow!
    #elseif canImport(AppKit)
    private var window: NSWindow!
    #endif

    override func setUp() {
        super.setUp()
        #if canImport(UIKit)
        window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        window.isHidden = false
        #elseif canImport(AppKit)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        #endif
    }

    override func tearDown() {
        #if canImport(UIKit)
        window.isHidden = true
        #elseif canImport(AppKit)
        window.close()
        #endif
        window = nil
        super.tearDown()
    }

    private func makeView(width: CGFloat, reducesMotion: Bool = false, inWindow: Bool = true) -> FittingTextView {
        let view = FittingTextView(reducesMotion: { reducesMotion })
        view.frame = CGRect(x: 0, y: 0, width: width, height: 30)
        view.text = title

        if inWindow {
            #if canImport(UIKit)
            window.addSubview(view)
            #elseif canImport(AppKit)
            window.contentView?.addSubview(view)
            #endif
        }

        layout(view)
        return view
    }

    private func layout(_ view: FittingTextView) {
        #if canImport(UIKit)
        view.layoutIfNeeded()
        #elseif canImport(AppKit)
        view.layoutSubtreeIfNeeded()
        #endif
    }

    private func hasMask(_ view: FittingTextView) -> Bool {
        #if canImport(UIKit)
        view.layer.mask != nil
        #elseif canImport(AppKit)
        view.layer?.mask != nil
        #endif
    }

    func testTextThatFitsKeepsItsNaturalStyle() {
        let view = makeView(width: naturalWidth + 20)
        XCTAssertEqual(view.appliedStyle, TextFitting.Style())
        XCTAssertFalse(view.overflows)
        XCTAssertFalse(view.isMarqueeing)
        XCTAssertFalse(hasMask(view))
        XCTAssertEqual(view.intrinsicContentSize.width, ceil(naturalWidth))
    }

    func testNarrowerViewsNarrowTheGlyphs() throws {
        let view = makeView(width: naturalWidth * 0.85)
        let style = try XCTUnwrap(view.appliedStyle)
        XCTAssertLessThan(style.width.value, 100)
        XCTAssertLessThanOrEqual(view.textWidth, naturalWidth * 0.85)
        XCTAssertFalse(view.overflows)
        // The natural width stays what Auto Layout is offered.
        XCTAssertEqual(view.intrinsicContentSize.width, ceil(naturalWidth))
    }

    func testOverflowingTextLoopsAsAMarquee() {
        let view = makeView(width: naturalWidth * 0.3)
        XCTAssertTrue(view.overflows)
        XCTAssertTrue(view.isMarqueeing)
        XCTAssertTrue(hasMask(view))
        XCTAssertEqual(view.appliedStyle, TextFitting.Limits().loosest)
    }

    func testReduceMotionHoldsTheTextStill() {
        let view = makeView(width: naturalWidth * 0.3, reducesMotion: true)
        XCTAssertTrue(view.overflows)
        XCTAssertFalse(view.isMarqueeing)
        XCTAssertTrue(hasMask(view))
    }

    func testNoMarqueeOutsideAWindow() {
        let view = makeView(width: naturalWidth * 0.3, inWindow: false)
        XCTAssertTrue(view.overflows)
        XCTAssertFalse(view.isMarqueeing)
    }

    func testFixedAndNoFitting() {
        let view = makeView(width: naturalWidth * 0.85)
        let style = TextFitting.Style(width: 60, tracking: -0.2)
        view.fitting = .fixed(style)
        layout(view)
        XCTAssertEqual(view.appliedStyle, style)

        view.fitting = .none
        layout(view)
        XCTAssertNil(view.appliedStyle)
        XCTAssertTrue(view.overflows)
    }

    func testAccessibilityReadsTheText() {
        let view = makeView(width: 200)
        #if canImport(UIKit)
        XCTAssertEqual(view.accessibilityLabel, "Compression Quality")
        #elseif canImport(AppKit)
        XCTAssertEqual(view.accessibilityLabel(), "Compression Quality")
        #endif
    }

    // A row owner passes one style down; a title still too wide scrolls like
    // an automatically fitted one and never truncates.
    func testFixedStyleOverflowLoopsLikeAutomatic() {
        let style = TextFitting.Limits().loosest
        let view = makeView(width: naturalWidth * 0.3)
        view.fitting = .fixed(style)
        layout(view)
        XCTAssertEqual(view.appliedStyle, style)
        XCTAssertTrue(view.overflows)
        XCTAssertTrue(view.isMarqueeing)
        XCTAssertTrue(hasMask(view))

        let still = makeView(width: naturalWidth * 0.3, reducesMotion: true)
        still.fitting = .fixed(style)
        layout(still)
        XCTAssertTrue(still.overflows)
        XCTAssertFalse(still.isMarqueeing)
        XCTAssertTrue(hasMask(still))
    }

    // One line at the applied style: the given one under `.fixed`, the
    // natural one under `.automatic`; the height is the line's alone.
    func testIntrinsicSizeIsOneLineAtTheStyle() {
        let style = TextFitting.Style(width: 60, tracking: -0.2)
        let view = makeView(width: 40)
        view.fitting = .fixed(style)
        let fixed = title.applying(style).lower().layout(in: .unbounded).size
        XCTAssertEqual(view.intrinsicContentSize.width, ceil(fixed.width))
        XCTAssertEqual(view.intrinsicContentSize.height, ceil(fixed.height))
        XCTAssertLessThan(fixed.width, naturalWidth)

        view.fitting = .automatic(TextFitting.Limits())
        XCTAssertEqual(view.intrinsicContentSize.width, ceil(naturalWidth))
    }

    #if canImport(UIKit)
    // A title inside a button: the button keeps the touches and the
    // accessibility element, so VoiceOver reads it once.
    func testOwnerCanLeaveTouchesAndAccessibilityToAButton() {
        let button = UIButton(type: .custom)
        button.frame = CGRect(x: 0, y: 0, width: 200, height: 44)
        let view = FittingTextView()
        view.frame = button.bounds
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        button.addSubview(view)
        window.addSubview(button)
        view.text = title
        view.fitting = .fixed(TextFitting.Style())
        layout(view)

        XCTAssertFalse(view.isAccessibilityElement)
        XCTAssertFalse(view.isUserInteractionEnabled)
        XCTAssertTrue(button.hitTest(CGPoint(x: 100, y: 22), with: nil) === button)
        XCTAssertEqual(accessibleDescendants(of: view), 0)
    }

    private func accessibleDescendants(of view: UIView) -> Int {
        view.subviews.reduce(0) { count, subview in
            guard !subview.isHidden else {
                return count
            }

            return count + (subview.isAccessibilityElement ? 1 : 0) + accessibleDescendants(of: subview)
        }
    }

    func testBaselinesAlignInAStackViewInOnePass() throws {
        let large = FittingTextView()
        large.text = AttributedText { Paragraph { "Quality" } }.font(.system(size: 34))
        let small = FittingTextView()
        small.text = AttributedText { Paragraph { "px" } }.font(.system(size: 13))
        let stack = UIStackView(arrangedSubviews: [large, small])
        stack.alignment = .firstBaseline
        stack.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
        window.addSubview(stack)
        stack.layoutIfNeeded()

        let largeText = try XCTUnwrap(large.subviews.first?.subviews.first as? Attributed.TextView)
        let smallText = try XCTUnwrap(small.subviews.first?.subviews.first as? Attributed.TextView)
        let largeY = largeText.convert(CGPoint(x: 0, y: try XCTUnwrap(largeText.textLayout?.firstBaseline)), to: stack).y
        let smallY = smallText.convert(CGPoint(x: 0, y: try XCTUnwrap(smallText.textLayout?.firstBaseline)), to: stack).y
        XCTAssertEqual(largeY, smallY, accuracy: 0.5)
    }
    #endif

    private func textView(of view: FittingTextView) throws -> Attributed.TextView {
        try XCTUnwrap(view.subviews.first?.subviews.first as? Attributed.TextView)
    }

    // The text views span the width and the layout aligns the text, so an
    // animation between styles stays aligned on every frame.
    func testFittingTextIsAlignedByItsLayout() throws {
        let view = makeView(width: 300)
        view.alignment = .center
        layout(view)
        let primary = try textView(of: view)
        XCTAssertEqual(primary.frame.width, 300)
        let ink = try XCTUnwrap(primary.textLayout).boundingRect(for: NSRange(location: 0, length: 19))
        XCTAssertEqual(ink.midX, 150, accuracy: 1)

        view.alignment = .left
        layout(view)
        XCTAssertEqual(try XCTUnwrap(primary.textLayout).boundingRect(for: NSRange(location: 0, length: 19)).minX, 0, accuracy: 1)
    }

    func testSetTextWithATransitionRefitsAtOnce() throws {
        let view = makeView(width: 300)
        view.alignment = .center
        layout(view)
        let primary = try textView(of: view)
        let frame = primary.frame
        var outcomes: [Attributed.TextTransitionOutcome] = []
        let semibold = title.fontWeight(.semibold)

        view.setText(semibold, transition: .interpolate(.linear(duration: 0.2))) { outcomes.append($0) }
        // Refitted and in place before the next layout pass.
        XCTAssertEqual(view.appliedStyle, TextFitting.Style())
        XCTAssertEqual(primary.frame, frame)
        XCTAssertGreaterThan(view.textWidth, naturalWidth)
        XCTAssertEqual(view.intrinsicContentSize.width, ceil(semibold.lower().layout(in: .unbounded).size.width))
        // Running, not skipped.
        XCTAssertTrue(outcomes.isEmpty)

        // Overflowing text is replaced at once.
        let narrow = makeView(width: naturalWidth * 0.3)
        var narrowOutcome: Attributed.TextTransitionOutcome?
        narrow.setText(semibold, transition: .interpolate()) { narrowOutcome = $0 }
        XCTAssertEqual(narrowOutcome, .skipped)
        XCTAssertTrue(narrow.overflows)
    }
}
