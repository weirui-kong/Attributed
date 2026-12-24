// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import XCTest
@testable import AttributedCore
import AttributedEngineObjC

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias Text = Attributed.Text
private typealias TextContainer = Attributed.TextContainer
private typealias TextEnvironment = Attributed.TextEnvironment

private func fontDump(_ text: AttributedText, _ environment: TextEnvironment = .default) -> String {
    text.lower().document.engine.fontTableDump(for: environment.engineValue)
}

private func width(_ text: AttributedText, _ environment: TextEnvironment = .default) -> CGFloat {
    text.lower().layout(in: .unbounded, environment: environment).size.width
}

private func line(_ dump: String, _ prefix: String) -> String {
    dump.split(separator: "\n").first { $0.hasPrefix(prefix) }.map(String.init) ?? ""
}

final class FontTests: XCTestCase {
    func testLoweringRecordsSpecsAndDocumentDefaults() {
        let text = AttributedText {
            Paragraph {
                "PNG "
                Text("JPEG").fontWeight(.semibold)
            }
            .font(.system(.subheadline, maximumPointSize: 28))
        }
        .fontWidth(72.5)
        .tracking(-0.4)
        let dump = text.lower().document.dump()

        XCTAssertEqual(
            dump.components(separatedBy: "\n---")[0],
            """
            base paragraph{} text{width=72.5 tracking=-0.4 fg=c0}
            P paragraph{} text{font=f0}
              "PNG "
              SPAN text{weight=590}
                "JPEG"
              END
            /P
            """
        )
        XCTAssertEqual(line(dump, "f0"), "f0 = system style=subheadline max=28")

        let fonts = fontDump(text)
        XCTAssertTrue(line(fonts, "f1").hasSuffix("wdth=72.5"), fonts)
        XCTAssertTrue(line(fonts, "f2").hasSuffix("wdth=72.5 wght=590"), fonts)
    }

    func testSpecDescriptions() {
        let font = Attributed.Font.system(.body, design: .rounded)
            .size(15)
            .opticalSize(.fixed(20))
            .variation(.grade, 500)
            .matchesFallbackWidth(false)
        let text = AttributedText { Paragraph { "a" }.font(font) }
        XCTAssertEqual(
            line(text.lower().document.dump(), "f0"),
            "f0 = system design=rounded style=body size=15 opsz=20 GRAD=500 fallbackWidth=off"
        )
    }

    func testEqualFontsShareOneSpec() {
        let text = AttributedText {
            Paragraph { "a" }.font(.headline)
            Paragraph { "b" }.font(.system(.headline))
            Paragraph { "c" }.font(.custom(.systemFont(ofSize: 12)))
            Paragraph { "d" }.font(PlatformFont.systemFont(ofSize: 12))
        }
        XCTAssertEqual(text.lower().document.fontCount, 2)
    }

    func testFixedSystemFont() {
        let text = AttributedText {
            Paragraph { "a" }.font(.system(size: 20.04, weight: .bold, width: .condensed))
        }
        let fonts = fontDump(text)
        XCTAssertTrue(line(fonts, "f0").contains(" 20 "), fonts)
        XCTAssertTrue(line(fonts, "f0").contains("wdth=60 wght=700"), fonts)
    }

    func testValuesAreQuantized() {
        let text = AttributedText {
            Paragraph { "a" }.font(.system(size: 17)).fontWeight(590.2).fontWidth(72.53)
        }
        XCTAssertTrue(line(fontDump(text), "f1").hasSuffix("wdth=72.5 wght=590"), fontDump(text))
    }

    func testWidthAndTrackingNarrowTheLine() {
        func text(width: Attributed.FontWidth = .standard, tracking: CGFloat = 0) -> AttributedText {
            AttributedText { Paragraph { "Compression Quality" } }
                .font(.system(size: 17))
                .fontWidth(width)
                .tracking(tracking)
        }

        let widths = [100, 85, 70, 60, 47].map { width(text(width: Attributed.FontWidth($0))) }
        XCTAssertEqual(widths, widths.sorted(by: >))
        XCTAssertEqual(Set(widths).count, widths.count)
        XCTAssertLessThan(width(text(tracking: -0.4)), width(text()))
    }

    // The Chinese fallback narrows through its private width axis.
    func testChineseFollowsWidth() {
        func chinese(_ font: Attributed.Font) -> CGFloat {
            width(AttributedText { Paragraph { "压缩质量" } }.font(font))
        }

        let natural = chinese(.system(size: 17))
        let narrow = chinese(.system(size: 17, width: .condensed))
        let optedOut = chinese(.system(size: 17, width: .condensed).matchesFallbackWidth(false))
        XCTAssertEqual(optedOut, natural, accuracy: 0.01)

        // On iOS 17 the Chinese font has no width axis and keeps its width.
        let system = CTFontCreateUIFontForLanguage(.system, 17, nil)!
        let fallback = CTFontCreateForString(system, "压" as CFString, CFRange(location: 0, length: 1))
        let axes = CTFontCopyVariationAxes(fallback) as? [[CFString: Any]] ?? []
        let hasWidth = axes.contains { $0[kCTFontVariationAxisIdentifierKey] as? Int == 0x5744_5448 }

        if hasWidth {
            XCTAssertLessThan(narrow, natural * 0.95)
        } else {
            XCTAssertEqual(narrow, natural, accuracy: 0.01)
        }
    }

    func testBaselines() {
        let text = AttributedText {
            Paragraph { "First" }
            Paragraph { "Second" }
        }
        .font(.system(size: 17))
        let layout = text.lower().layout(in: .unbounded)
        let first = try! XCTUnwrap(layout.firstBaseline)
        let last = try! XCTUnwrap(layout.lastBaseline)
        XCTAssertGreaterThan(first, 0)
        XCTAssertGreaterThan(last, first)
        XCTAssertEqual(layout.line(at: 1).baseline, last)

        let single = AttributedText { Paragraph { "One" } }.lower().layout(in: .unbounded)
        XCTAssertEqual(single.firstBaseline, single.lastBaseline)
    }

    func testUnboundedContainerGivesTheNaturalWidth() {
        let text = AttributedText {
            Paragraph { "Short" }
            Paragraph { "A much longer paragraph" }
        }
        let layout = text.lower().layout(in: .unbounded)
        XCTAssertEqual(layout.lineCount, 2)
        XCTAssertEqual(layout.size.width, layout.line(at: 1).frame.width, accuracy: 0.001)
    }

    func testLayoutRecordsItsEnvironment() {
        let environment = TextEnvironment(contentSizeCategory: .extraLarge, legibilityWeight: .bold)
        let lowered = AttributedText { Paragraph { "a" } }.lower()
        XCTAssertEqual(lowered.layout(in: .unbounded).environment, .default)
        XCTAssertEqual(lowered.layout(in: .unbounded, environment: environment).environment, environment)
        let prepared = AttributedText { Paragraph { "a" } }.prepare(in: .unbounded, environment: environment)
        XCTAssertEqual(prepared.layout.environment, environment)
    }

    func testDesignsUseDifferentFaces() {
        let names = Attributed.Font.Design.allCases.map { design in
            line(fontDump(AttributedText { Paragraph { "a" }.font(.system(size: 17, design: design)) }), "f0")
                .split(separator: " ")[2]
        }
        XCTAssertEqual(Set(names).count, 4, "\(names)")
    }

#if canImport(UIKit)
    func testTextStylesFollowDynamicType() {
        let large = TextEnvironment(contentSizeCategory: .large)
        let huge = TextEnvironment(contentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let text = AttributedText {
            Paragraph { "a" }.font(.body)
            Paragraph { "b" }.font(.system(.body, maximumPointSize: 30))
            Paragraph { "c" }.font(.system(.subheadline).size(10))
            Paragraph { "d" }.font(.custom(.systemFont(ofSize: 15)))
            Paragraph { "e" }.font(.custom(.systemFont(ofSize: 15), relativeTo: .body))
        }

        func sizes(_ environment: TextEnvironment) -> [String] {
            let dump = fontDump(text, environment)
            return (0..<5).map { String(line(dump, "f\($0)").split(separator: " ")[3]) }
        }

        XCTAssertEqual(sizes(large), ["17", "17", "10", "15", "15"])
        let scaled = sizes(huge)
        XCTAssertEqual(scaled[0], "53")
        XCTAssertEqual(scaled[1], "30")
        XCTAssertEqual(scaled[2], String(format: "%g", UIFontMetrics(forTextStyle: .subheadline).scaledValue(
            for: 10,
            compatibleWith: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        )))
        XCTAssertEqual(scaled[3], "15")
        XCTAssertNotEqual(scaled[4], "15")
    }

    func testDefaultFontFollowsDynamicType() {
        let text = AttributedText { Paragraph { "a" } }
        let small = width(text, TextEnvironment(contentSizeCategory: .extraSmall))
        let large = width(text, TextEnvironment(contentSizeCategory: .extraExtraExtraLarge))
        XCTAssertLessThan(small, large)
    }

    func testBoldTextRaisesTextStyleWeights() {
        let bold = TextEnvironment(legibilityWeight: .bold)
        let text = AttributedText {
            Paragraph { "a" }.font(.body)
            Paragraph { "b" }.font(.headline)
            Paragraph { "c" }.font(.system(size: 17))
            Paragraph { "d" }.font(.body).fontWeight(450)
        }
        let dump = fontDump(text, bold)
        XCTAssertTrue(line(dump, "f0").hasSuffix("wght=590"), dump)
        XCTAssertTrue(line(dump, "f1").hasSuffix("wght=860"), dump)
        XCTAssertFalse(line(dump, "f2").contains("wght"), dump)
        // Between regular (400 → 590) and medium (510 → 700).
        XCTAssertTrue(line(dump, "f3").hasSuffix("wght=640"), dump)
    }

    func testEnvironmentFromTraits() {
        let traits = UITraitCollection(traitsFrom: [
            UITraitCollection(preferredContentSizeCategory: .accessibilityLarge),
            UITraitCollection(legibilityWeight: .bold),
        ])
        XCTAssertEqual(
            TextEnvironment(traitCollection: traits),
            TextEnvironment(contentSizeCategory: .accessibilityLarge, legibilityWeight: .bold)
        )
    }
#endif
}
