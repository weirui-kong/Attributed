// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import XCTest
@testable import AttributedCore

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias TextFitting = Attributed.TextFitting

final class TextFittingTests: XCTestCase {
    // A linear stand-in: 100 points at the natural style, one point per unit
    // of width, and ten points per point of tracking.
    private func measure(_ style: TextFitting.Style) -> CGFloat {
        CGFloat(style.width.value) + style.tracking * 10
    }

    func testTheLoosestStyleWinsWhenItFits() {
        XCTAssertEqual(TextFitting.fit(availableWidth: 100, measure: measure), TextFitting.Style())
    }

    func testTheWidthNarrowsFirst() {
        let style = TextFitting.fit(availableWidth: 80.04, measure: measure)
        XCTAssertEqual(style?.width.value ?? 0, 80, accuracy: 1e-9)
        XCTAssertEqual(style?.tracking, 0)
    }

    func testTheTrackingTightensAtTheNarrowestWidth() {
        let style = TextFitting.fit(availableWidth: 45, measure: measure)
        XCTAssertEqual(style?.width.value, 47)
        XCTAssertEqual(style?.tracking ?? 0, -0.2, accuracy: 1e-9)
    }

    func testNothingFitsBelowTheTightestStyle() {
        XCTAssertNil(TextFitting.fit(availableWidth: 42.9, measure: measure))
        XCTAssertEqual(TextFitting.fit(availableWidth: 43, measure: measure), TextFitting.Limits().tightest)
    }

    func testLimitsBoundTheSearch() {
        let limits = TextFitting.Limits(width: 80...100, tracking: -1...0)
        XCTAssertEqual(TextFitting.fit(availableWidth: 75, limits: limits, measure: measure)?.tracking ?? 0, -0.5, accuracy: 1e-9)
        XCTAssertNil(TextFitting.fit(availableWidth: 69, limits: limits, measure: measure))
    }

    func testMeasuresAreFewAndOnTheGrid() {
        var widths: [Double] = []
        _ = TextFitting.fit(availableWidth: 63.33) { style in
            widths.append(style.width.value)
            return measure(style)
        }
        XCTAssertLessThanOrEqual(widths.count, 14)

        for width in widths {
            XCTAssertEqual((width * 10).rounded(), width * 10, accuracy: 1e-6)
        }
    }

    func testFitsRealText() throws {
        let text = AttributedText { Paragraph { "Compression Quality" } }.font(.system(size: 17))
        let natural = text.lower().layout(in: .unbounded).size.width
        let style = try XCTUnwrap(TextFitting.fit(text, availableWidth: natural * 0.85))
        XCTAssertLessThan(style.width.value, 100)
        XCTAssertEqual(style.tracking, 0)

        let fitted = text.applying(style).lower().layout(in: .unbounded).size.width
        XCTAssertLessThanOrEqual(fitted, natural * 0.85)
        // One grid step wider no longer fits.
        let wider = text.applying(.init(width: .init(style.width.value + 0.1))).lower().layout(in: .unbounded).size.width
        XCTAssertGreaterThan(wider, natural * 0.85)

        XCTAssertNil(TextFitting.fit(text, availableWidth: natural * 0.3))
        XCTAssertEqual(TextFitting.fit(text, availableWidth: natural + 1), TextFitting.Style())
    }
}
