// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import AttributedCore
import AttributedEngineObjC
import AttributedViewObjC
import XCTest
@testable import AttributedUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias TextEnvironment = Attributed.TextEnvironment

private var twoLines: AttributedText {
    AttributedText {
        Paragraph { "First line" }
        Paragraph { "Second line" }
    }
    .font(.system(size: 17))
}

@MainActor
final class TypographyViewTests: XCTestCase {
    func testPreparedTextForAnotherEnvironmentIsLaidOutAgain() {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        let other = TextEnvironment(contentSizeCategory: .extraExtraExtraLarge)
        XCTAssertNotEqual(textView.textEnvironment, other)

        let mismatched = twoLines.prepare(in: Attributed.TextContainer(width: 300), environment: other)
        textView.setText(mismatched)
        layout(textView)
        XCTAssertFalse(textView.display.textLayout === mismatched.layout.engine)
        XCTAssertEqual(textView.textLayout?.environment, textView.textEnvironment)

        let matching = twoLines.prepare(in: Attributed.TextContainer(width: 300), environment: textView.textEnvironment)
        textView.setText(matching)
        layout(textView)
        XCTAssertTrue(textView.display.textLayout === matching.layout.engine)
    }

#if canImport(UIKit)
    func testTextStylesFollowTheWindowsContentSizeCategory() throws {
        guard #available(iOS 17, *) else {
            throw XCTSkip("Trait overrides need iOS 17.")
        }

        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 600))
        window.traitOverrides.preferredContentSizeCategory = .large
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        textView.text = AttributedText { Paragraph { "Body" } }.font(.body)
        window.addSubview(textView)
        window.isHidden = false
        window.layoutIfNeeded()
        textView.layoutIfNeeded()
        let regular = try XCTUnwrap(textView.textLayout?.size.height)
        XCTAssertEqual(textView.textEnvironment.contentSizeCategory, .large)

        window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()
        textView.layoutIfNeeded()
        XCTAssertEqual(textView.textEnvironment.contentSizeCategory, .accessibilityExtraExtraExtraLarge)
        XCTAssertGreaterThan(try XCTUnwrap(textView.textLayout?.size.height), regular * 2)

        window.traitOverrides.legibilityWeight = .bold
        window.layoutIfNeeded()
        XCTAssertEqual(textView.textEnvironment.legibilityWeight, .bold)
        window.isHidden = true
    }

    func testBaselineAnchorsFollowTheText() throws {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let textView = Attributed.TextView(frame: .zero)
        textView.text = twoLines
        let first = UIView()
        let last = UIView()

        for view in [textView, first, last] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            textView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            textView.widthAnchor.constraint(equalToConstant: 300),
            first.topAnchor.constraint(equalTo: textView.firstBaselineAnchor),
            last.topAnchor.constraint(equalTo: textView.lastBaselineAnchor),
        ])

        container.layoutIfNeeded()
        let layout = try XCTUnwrap(textView.textLayout)
        XCTAssertEqual(first.frame.minY, 20 + (layout.firstBaseline ?? 0), accuracy: 0.5)
        XCTAssertEqual(last.frame.minY, 20 + (layout.lastBaseline ?? 0), accuracy: 0.5)
        XCTAssertGreaterThan(last.frame.minY, first.frame.minY)
    }
    // One layout pass: a stack view places its views before theirs run.
    func testStackViewAlignsFirstBaselinesInOnePass() throws {
        let large = Attributed.TextView(frame: .zero)
        large.text = AttributedText { Paragraph { "1,280" } }.font(.system(size: 40))
        let small = Attributed.TextView(frame: .zero)
        small.text = AttributedText { Paragraph { "px" } }.font(.system(size: 13))

        for view in [large, small] {
            view.widthAnchor.constraint(equalToConstant: view.measuredSize(forWidth: 500).width).isActive = true
        }

        let stack = UIStackView(arrangedSubviews: [large, small])
        stack.alignment = .firstBaseline
        stack.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
        stack.layoutIfNeeded()

        let largeBaseline = try XCTUnwrap(large.textLayout?.firstBaseline)
        let smallBaseline = try XCTUnwrap(small.textLayout?.firstBaseline)
        XCTAssertGreaterThan(largeBaseline, smallBaseline + 10)
        XCTAssertEqual(large.frame.minY + largeBaseline, small.frame.minY + smallBaseline, accuracy: 0.5)
    }
#elseif canImport(AppKit)
    func testBaselineOffsets() throws {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        textView.text = twoLines
        layout(textView)
        let layout = try XCTUnwrap(textView.textLayout)
        XCTAssertEqual(textView.firstBaselineOffsetFromTop, layout.firstBaseline)
        XCTAssertEqual(textView.lastBaselineOffsetFromBottom, 100 - (layout.lastBaseline ?? 0))
    }
#endif
}

@MainActor
private func layout(_ view: Attributed.TextView) {
    #if canImport(UIKit)
    view.layoutIfNeeded()
    #elseif canImport(AppKit)
    view.layoutSubtreeIfNeeded()
    #endif
}
