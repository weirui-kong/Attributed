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
private typealias TextInterpolation = Attributed.TextInterpolation

private func readout(size: CGFloat, weight: Attributed.FontWeight = .regular) -> AttributedText {
    AttributedText { Paragraph { "1,280 × 720 px" } }
        .font(.system(size: size, weight: weight, design: .monospaced))
}

@MainActor
final class TextViewInterpolationTests: XCTestCase {
    private let pair = TextInterpolation(from: readout(size: 13), to: readout(size: 28, weight: .semibold))

    func testTheEndsAreShownAsThemselves() throws {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))
        let plain = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))

        for (progress, text) in [(0.0, pair.from), (1.0, pair.to)] {
            XCTAssertTrue(textView.setText(pair, progress: progress))
            plain.text = text
            layout(textView)
            layout(plain)
            XCTAssertEqual(textView.textLayout?.size, plain.textLayout?.size)
            XCTAssertEqual(textView.textLayout?.firstBaseline, plain.textLayout?.firstBaseline)
            XCTAssertEqual(textView.measuredSize(forWidth: .greatestFiniteMagnitude), plain.measuredSize(forWidth: .greatestFiniteMagnitude))
            XCTAssertEqual(textView.intrinsicContentSize, plain.intrinsicContentSize)
            XCTAssertEqual(textView.text?.lower().document.dump(), text.lower().document.dump())
        }

        XCTAssertTrue(textView.display.document === pair.toLowered.document.engine)
    }

    func testSizeAndBaselinesFollowTheProgress() throws {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))
        var previousSize = CGSize.zero
        var previousBaseline: CGFloat = 0

        for step in 0...20 {
            let progress = Double(step) / 20
            XCTAssertTrue(textView.setText(pair, progress: progress))
            layout(textView)
            let size = textView.measuredSize(forWidth: .greatestFiniteMagnitude)
            let baseline = try XCTUnwrap(textView.textLayout?.firstBaseline)
            let expected = try XCTUnwrap(pair.layout(in: Attributed.TextContainer(width: 400), progress: progress))

            XCTAssertEqual(textView.textLayout?.size, expected.size, "progress \(progress)")
            XCTAssertEqual(baseline, expected.firstBaseline, "progress \(progress)")
            XCTAssertEqual(textView.intrinsicContentSize, textView.measuredSize(forWidth: 400))
            XCTAssertGreaterThanOrEqual(size.width, previousSize.width)
            XCTAssertGreaterThanOrEqual(size.height, previousSize.height)
            XCTAssertGreaterThan(baseline, previousBaseline)
            previousSize = size
            previousBaseline = baseline
        }
    }

    func testSettingTextEndsTheInterpolation() throws {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))
        textView.setText(pair, progress: 0.5)
        layout(textView)

        let other = AttributedText { Paragraph { "Other" } }.font(.system(size: 17))
        textView.text = other
        layout(textView)
        let plain = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))
        plain.text = other
        layout(plain)
        XCTAssertEqual(textView.textLayout?.size, plain.textLayout?.size)

        // The same pair again starts over rather than keeping the old state.
        XCTAssertTrue(textView.setText(pair, progress: 0))
        layout(textView)
        XCTAssertTrue(textView.display.document === pair.fromLowered.document.engine)
    }

    func testTextsThatCannotBeInterpolatedShowTheNearerEnd() {
        let other = TextInterpolation(from: readout(size: 13), to: AttributedText { Paragraph { "Other" } }.font(.system(size: 28)))
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))

        XCTAssertFalse(textView.setText(other, progress: 0.3))
        XCTAssertTrue(textView.display.document === other.fromLowered.document.engine)
        XCTAssertFalse(textView.setText(other, progress: 0.7))
        XCTAssertTrue(textView.display.document === other.toLowered.document.engine)
        XCTAssertEqual(textView.text?.lower().document.dump(), other.to.lower().document.dump())
    }

    func testATransitionIsInterrupted() {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 60))
        textView.text = pair.from
        var outcome: Attributed.TextTransitionOutcome?
        textView.setText(pair.to, transition: .interpolate()) { outcome = $0 }
        textView.setText(pair, progress: 0.5)
        XCTAssertNotNil(outcome)
        XCTAssertNil(textView.display.transitionEffect)
    }

#if canImport(UIKit)
    // In a window: UIKit updates constraints outside one only on the first
    // pass, for any text.
    func testBaselineConstraintsFollowTheProgressInOnePass() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        let container = UIView(frame: window.bounds)
        window.addSubview(container)
        window.isHidden = false
        let textView = Attributed.TextView(frame: .zero)
        let marker = UIView()

        for view in [textView, marker] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }

        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            textView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            textView.widthAnchor.constraint(equalToConstant: 400),
            marker.topAnchor.constraint(equalTo: textView.firstBaselineAnchor),
        ])

        for progress in [0.0, 0.4, 1.0] {
            textView.setText(pair, progress: progress)
            container.layoutIfNeeded()
            let expected = try XCTUnwrap(pair.layout(in: Attributed.TextContainer(width: 400), progress: progress)?.firstBaseline)
            XCTAssertEqual(marker.frame.minY, 10 + expected, accuracy: 0.5, "progress \(progress)")
        }

        window.isHidden = true
    }

    func testTheStylesFollowTheContentSizeCategory() throws {
        guard #available(iOS 17, *) else {
            throw XCTSkip("Trait overrides need iOS 17.")
        }

        let text = AttributedText { Paragraph { "1,280 × 720" } }
        let small: Attributed.Font = .system(.body, design: .monospaced)
        let large: Attributed.Font = .system(.title1, design: .monospaced)
        let body = TextInterpolation(from: text.font(small), to: text.font(large))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 600))
        window.traitOverrides.preferredContentSizeCategory = .large
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 400, height: 100))
        window.addSubview(textView)
        window.isHidden = false
        textView.setText(body, progress: 0.5)
        window.layoutIfNeeded()
        textView.layoutIfNeeded()
        let regular = try XCTUnwrap(textView.textLayout?.size.height)

        window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        window.layoutIfNeeded()
        textView.layoutIfNeeded()
        let environment = textView.textEnvironment
        let expected = try XCTUnwrap(body.layout(in: Attributed.TextContainer(width: 400), environment: environment, progress: 0.5))
        XCTAssertEqual(environment.contentSizeCategory, .accessibilityExtraExtraExtraLarge)
        XCTAssertEqual(textView.textLayout?.size, expected.size)
        XCTAssertGreaterThan(try XCTUnwrap(textView.textLayout?.size.height), regular * 1.5)
        window.isHidden = true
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
