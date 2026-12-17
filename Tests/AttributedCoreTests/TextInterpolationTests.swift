// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import Foundation
import XCTest
@testable import AttributedCore

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias TextLayout = Attributed.TextLayout
private typealias TextInterpolation = Attributed.TextInterpolation

private func readout(size: CGFloat, weight: Attributed.FontWeight = .regular) -> AttributedText {
    AttributedText { Paragraph { "1,280 × 720 px" } }
        .font(.system(size: size, weight: weight, design: .monospaced))
}

private func layout(_ text: AttributedText) -> TextLayout {
    text.lower().document.layout(in: .unbounded)
}

final class TextInterpolationTests: XCTestCase {
    func testTheEndsAreTheLayoutsThemselves() throws {
        let small = layout(readout(size: 13))
        let large = layout(readout(size: 28))

        XCTAssertTrue(try XCTUnwrap(TextLayout.interpolating(from: small, to: large, progress: 0)).engine === small.engine)
        XCTAssertTrue(try XCTUnwrap(TextLayout.interpolating(from: small, to: large, progress: 1)).engine === large.engine)
    }

    func testSizeAndBaselineGrowWithTheProgress() throws {
        let small = layout(readout(size: 13))
        let large = layout(readout(size: 28, weight: .semibold))
        var previous = small

        for step in 1...10 {
            let current = try XCTUnwrap(TextLayout.interpolating(from: small, to: large, progress: Double(step) / 10))
            XCTAssertGreaterThan(current.size.width, previous.size.width, "step \(step)")
            XCTAssertGreaterThan(current.size.height, previous.size.height, "step \(step)")
            XCTAssertGreaterThan(try XCTUnwrap(current.firstBaseline), try XCTUnwrap(previous.firstBaseline))
            previous = current
        }

        XCTAssertEqual(previous.size, large.size)
    }

    // The monospaced and rounded fonts report no file until varied, and
    // their family name changes when they are.
    func testWeightInterpolatesInEverySystemDesign() throws {
        for design in [Attributed.Font.Design.default, .monospaced, .rounded, .serif] {
            let text = AttributedText { Paragraph { "1,280" } }
            let regular = layout(text.font(.system(size: 20, design: design)))
            let semibold = layout(text.font(.system(size: 20, weight: .semibold, design: design)))
            let middle = try XCTUnwrap(TextLayout.interpolating(from: regular, to: semibold, progress: 0.5), "\(design)")
            XCTAssertGreaterThanOrEqual(middle.size.width, regular.size.width, "\(design)")
            XCTAssertLessThanOrEqual(middle.size.width, semibold.size.width, "\(design)")
        }
    }

    func testDesignsDoNotInterpolateIntoEachOther() {
        let designs = [Attributed.Font.Design.default, .monospaced, .rounded, .serif]
        let text = AttributedText { Paragraph { "1,280" } }

        for from in designs {
            for to in designs where to != from {
                let start = layout(text.font(.system(size: 20, design: from)))
                let end = layout(text.font(.system(size: 20, weight: .semibold, design: to)))
                XCTAssertNil(TextLayout.interpolating(from: start, to: end, progress: 0.5), "\(from) → \(to)")
            }
        }
    }

    // Finite values past the ends are allowed, as a spring overshoots; only
    // non-finite ones are a programming error.
    func testProgressMayLeaveZeroToOne() throws {
        let pair = TextInterpolation(from: readout(size: 13), to: readout(size: 28))
        let below = try XCTUnwrap(pair.layout(in: .unbounded, progress: -0.2))
        let above = try XCTUnwrap(pair.layout(in: .unbounded, progress: 1.2))
        let start = try XCTUnwrap(pair.layout(in: .unbounded, progress: 0))
        let end = try XCTUnwrap(pair.layout(in: .unbounded, progress: 1))

        XCTAssertLessThan(below.size.width, start.size.width)
        XCTAssertGreaterThan(above.size.width, end.size.width)
        XCTAssertNotNil(TextLayout.interpolating(from: start, to: end, progress: 1.2))
    }

    func testTextsThatCannotBeInterpolatedGiveNil() {
        let small = layout(readout(size: 13))
        let otherText = layout(AttributedText { Paragraph { "1,920 × 1,080 px" } }.font(.system(size: 28, design: .monospaced)))
        let otherDesign = layout(AttributedText { Paragraph { "1,280 × 720 px" } }.font(.system(size: 28, design: .serif)))

        XCTAssertNil(TextLayout.interpolating(from: small, to: otherText, progress: 0.5))
        XCTAssertNil(TextLayout.interpolating(from: small, to: otherDesign, progress: 0.5))
        XCTAssertNil(TextLayout.interpolating(from: small, to: otherDesign, progress: 0))
        XCTAssertFalse(TextInterpolation(from: readout(size: 13), to: readout(size: 28).font(.system(size: 28, design: .serif))).canInterpolate())
    }

    func testAPairLaysOutLikeEachTextAtTheEnds() throws {
        let pair = TextInterpolation(from: readout(size: 13), to: readout(size: 28))
        let container = Attributed.TextContainer(width: 400)
        XCTAssertTrue(pair.canInterpolate())

        let start = try XCTUnwrap(pair.layout(in: container, progress: 0))
        let end = try XCTUnwrap(pair.layout(in: container, progress: 1))
        let middle = try XCTUnwrap(pair.layout(in: container, progress: 0.5))
        let ownStart = readout(size: 13).lower().document.layout(in: container)
        let ownEnd = readout(size: 28).lower().document.layout(in: container)

        XCTAssertEqual(start.size, ownStart.size)
        XCTAssertEqual(start.firstBaseline, ownStart.firstBaseline)
        XCTAssertEqual(end.size, ownEnd.size)
        XCTAssertEqual(end.firstBaseline, ownEnd.firstBaseline)
        XCTAssertGreaterThan(middle.size.width, start.size.width)
        XCTAssertLessThan(middle.size.width, end.size.width)
    }

    // A view framed at the layout's own, fractional width shows one line.
    func testTheTextFitsItsOwnWidth() throws {
        let pair = TextInterpolation(from: readout(size: 13), to: readout(size: 28, weight: .semibold))

        for step in 0...40 {
            let progress = Double(step) / 40
            let natural = try XCTUnwrap(pair.layout(in: .unbounded, progress: progress))
            let framed = try XCTUnwrap(pair.layout(in: Attributed.TextContainer(width: natural.size.width), progress: progress))
            XCTAssertEqual(framed.lineCount, 1, "progress \(progress)")
            XCTAssertEqual(framed.size, natural.size, "progress \(progress)")
        }
    }

    func testInterpolatingOnManyThreads() {
        let small = layout(readout(size: 13))
        let large = layout(readout(size: 28))
        let widths = Array(repeating: CGFloat(0), count: 64)
        let lock = NSLock()
        var results = widths

        DispatchQueue.concurrentPerform(iterations: 64) { index in
            let progress = Double(index % 8 + 1) / 9
            let width = TextLayout.interpolating(from: small, to: large, progress: progress)?.size.width ?? 0
            lock.lock()
            results[index] = width
            lock.unlock()
        }

        for index in 0..<56 {
            XCTAssertEqual(results[index], results[index + 8])
            XCTAssertGreaterThan(results[index], small.size.width)
        }
    }
}
