// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

import AttributedEngineObjC
import Foundation
import XCTest
@testable import AttributedCore

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

private typealias AttributedText = Attributed.AttributedText
private typealias Group = Attributed.Group
private typealias Image = Attributed.Image
private typealias Paragraph = Attributed.Paragraph
private typealias Spacer = Attributed.Spacer
private typealias Text = Attributed.Text
private typealias TextContainer = Attributed.TextContainer

private var star: Image {
    Image(.resolved(PlatformImage()), size: .fixed(width: 16, height: 16), accessibilityLabel: "Star")
}

private struct Badge: Attributed.AttributedInline {
    let name: String

    func lower(into builder: inout Attributed.IR.Builder) {
        builder.copyText("[\(name)]") { builder in
            builder.text(name.uppercased())
        }
    }
}

private func layout(_ text: AttributedText, in container: TextContainer = TextContainer(width: 1000)) -> Attributed.TextLayout {
    text.lower().layout(in: container)
}

private func inline(@Attributed.AttributedInlineBuilder _ content: () -> [any Attributed.AttributedInline]) -> Attributed.TextLayout {
    let children = content()
    return layout(AttributedText {
        Paragraph {
            for child in children {
                AnyInline(node: child)
            }
        }
    })
}

private struct AnyInline: Attributed.AttributedInline {
    let node: any Attributed.AttributedInline

    func lower(into builder: inout Attributed.IR.Builder) {
        node.lower(into: &builder)
    }
}

private extension Attributed.TextLayout {
    var copiedText: String {
        copyText(in: visibleRange)
    }
}

final class CopyTextTests: XCTestCase {
    func testPlainTextCopiesAsItself() {
        let layout = layout(AttributedText {
            Paragraph { "One" }
            Paragraph {}
            Paragraph { "Two" }
        })

        XCTAssertEqual(layout.copiedText, "One\n\nTwo")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 1, length: 5)), "ne\n\nT")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 1, length: 0)), "")
    }

    func testAttachmentsCopyAsNothingWithoutAnOverride() {
        let layout = inline {
            "Nice "
            star
            Spacer(width: 8)
            " work"
        }

        XCTAssertEqual(layout.copiedText, "Nice  work")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 5, length: 1)), "")
        XCTAssertTrue(layout.text(in: layout.visibleRange).contains("\u{FFFC}"))
    }

    func testOverridesReplaceImagesAndText() {
        let layout = inline {
            "Nice "
            star.copyText(":star:")
            " for "
            Text("¥1,299").copyText("1299")
        }

        XCTAssertEqual(layout.copiedText, "Nice :star: for 1299")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 5, length: 1)), ":star:")
    }

    func testAPartlyCoveredOverrideIsWidenedToTheWholeNode() {
        let layout = inline {
            "a "
            Text("¥1,299").copyText("1299")
            " b"
        }

        for range in [NSRange(location: 3, length: 2), NSRange(location: 2, length: 1), NSRange(location: 7, length: 1)] {
            XCTAssertEqual(layout.selectableRange(for: range), NSRange(location: 2, length: 6))
            XCTAssertEqual(layout.copyText(in: range), "1299")
        }

        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 0, length: 2)), NSRange(location: 0, length: 2))
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 8, length: 1)), NSRange(location: 8, length: 1))
        XCTAssertEqual(layout.copyText(in: NSRange(location: 1, length: 2)), " 1299")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 7, length: 3)), "1299 b")
    }

    func testAdjacentOverridesStaySeparate() {
        let layout = inline {
            Text("aa").copyText("1")
            Text("bb").copyText("2")
            Text("cc").copyText("3")
        }

        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 2, length: 1)), NSRange(location: 2, length: 2))
        XCTAssertEqual(layout.copyText(in: NSRange(location: 2, length: 2)), "2")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 1, length: 2)), "12")
        XCTAssertEqual(layout.copiedText, "123")
    }

    func testTheOutermostOverrideWins() {
        let layout = inline {
            Group {
                star.copyText(":star:")
                " 4.9"
            }
            .copyText("4.9 stars")
            Text("x").copyText("inner").copyText("outer")
        }

        XCTAssertEqual(layout.copiedText, "4.9 starsouter")
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 0, length: 1)), NSRange(location: 0, length: 5))
    }

    func testAnEmptyOverrideCopiesNothingInsideALine() {
        let layout = inline {
            Text("12  ").copyText("")
            "let x = 1"
        }

        XCTAssertEqual(layout.copiedText, "let x = 1")
        XCTAssertEqual(layout.copyText(in: NSRange(location: 0, length: 2)), "")
    }

    func testParagraphsThatCopyNothingLeaveNoBlankLine() {
        func copied(_ excluded: Set<String>) -> String {
            layout(AttributedText {
                for name in ["A", "B", "C", "D"] {
                    if excluded.contains(name) {
                        Paragraph { name }.copyText("")
                    } else {
                        Paragraph { name }
                    }
                }
            }).copiedText
        }

        XCTAssertEqual(copied([]), "A\nB\nC\nD")
        XCTAssertEqual(copied(["B"]), "A\nC\nD")
        XCTAssertEqual(copied(["A"]), "B\nC\nD")
        XCTAssertEqual(copied(["D"]), "A\nB\nC")
        XCTAssertEqual(copied(["B", "C"]), "A\nD")
        XCTAssertEqual(copied(["A", "B"]), "C\nD")
        XCTAssertEqual(copied(["C", "D"]), "A\nB")
        XCTAssertEqual(copied(["A", "B", "C", "D"]), "")
    }

    func testAnOverrideAroundParagraphsKeepsTheSeparatorsAroundIt() {
        let layout = layout(AttributedText {
            Paragraph { "Before" }
            Group {
                Paragraph { "one" }
                Paragraph { "two" }
            }
            .copyText("1, 2")
            Paragraph { "After" }
        })

        XCTAssertEqual(layout.copiedText, "Before\n1, 2\nAfter")
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 8, length: 1)), NSRange(location: 7, length: 7))
    }

    func testLinksCopyTheirTextAndCombineWithOverrides() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com"))
        let layout = inline {
            Text("docs").link(url)
            " "
            Text("docs").link(url).copyText(url.absoluteString)
            " "
            Text("tap").copyText("copied").onTap(value: 1)
        }

        XCTAssertEqual(layout.copiedText, "docs https://example.com copied")
    }

    func testCustomNodesOverrideThroughTheBuilder() {
        XCTAssertEqual(inline { "by "; Badge(name: "leo") }.copiedText, "by [leo]")
    }

    func testTruncatedTextCopiesOnlyWhatIsVisible() {
        let text = "Hello world, this line is far too long to fit"
        let layout = layout(
            AttributedText { Paragraph { text }.font(.systemFont(ofSize: 16)) },
            in: TextContainer(width: 90, maximumNumberOfLines: 1)
        )

        XCTAssertTrue(layout.isTruncated)
        XCTAssertLessThan(layout.visibleRange.length, layout.textLength)
        XCTAssertEqual(
            layout.copyText(in: NSRange(location: 0, length: layout.textLength)),
            (text as NSString).substring(with: layout.visibleRange)
        )
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 40, length: 3)).length, 0)
    }

    func testAnOverrideCutByTruncationStillCopiesWhole() {
        let layout = layout(
            AttributedText {
                Paragraph {
                    "Hi "
                    Text("a very long name that does not fit").copyText("NAME")
                }
                .font(.systemFont(ofSize: 16))
            },
            in: TextContainer(width: 90, maximumNumberOfLines: 1)
        )

        XCTAssertTrue(layout.isTruncated)
        XCTAssertEqual(layout.copiedText, "Hi NAME")
        XCTAssertEqual(NSMaxRange(layout.selectableRange(for: NSRange(location: 4, length: 1))), NSMaxRange(layout.visibleRange))
    }

    func testRangesAreWidenedToWholeCharacters() {
        let layout = inline { "a👨‍👩‍👧b" }

        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 3, length: 1)), NSRange(location: 1, length: 8))
        XCTAssertEqual(layout.copyText(in: NSRange(location: 3, length: 1)), "👨‍👩‍👧")
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 0, length: 1)), NSRange(location: 0, length: 1))
    }

    func testRangesPastTheEndAreClamped() {
        let layout = inline { "abc" }

        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 2, length: 100)), NSRange(location: 2, length: 1))
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 50, length: 3)), NSRange(location: 3, length: 0))
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: NSNotFound, length: 0)), NSRange(location: 3, length: 0))
        XCTAssertEqual(layout.copyText(in: NSRange(location: 0, length: NSNotFound)), "abc")
    }

    func testAnEmptyDocumentCopiesNothing() {
        let layout = layout(AttributedText {})

        XCTAssertEqual(layout.copyText(in: NSRange(location: 0, length: 5)), "")
        XCTAssertEqual(layout.selectableRange(for: NSRange(location: 0, length: 5)), NSRange(location: 0, length: 0))
        XCTAssertFalse(layout.isWord(at: 0))
        XCTAssertEqual(layout.writingDirection(at: 0), .leftToRight)
    }

    func testOverridesDoNotChangeTheLayout() {
        func dump(_ overrides: Bool) -> String {
            let price = Text("¥1,299 and more words")
            return AttributedText {
                Paragraph {
                    "Some text "
                    if overrides {
                        price.copyText("1299")
                    } else {
                        price
                    }
                    " after"
                }
            }
            .lower()
            .document.engine.resolvedDump()
        }

        XCTAssertEqual(dump(true).components(separatedBy: "\ncopy ").first, dump(false))
    }

    func testOverridesDoNotChangeAccessibility() {
        let lowered = AttributedText {
            Paragraph {
                star.copyText(":star:")
                Text(" ¥1,299").copyText("1299")
            }
        }
        .lower()

        XCTAssertEqual(lowered.document.engine.plainText, "Star ¥1,299")
    }

    func testInterpolatedTextKeepsTheOverridesOfItsContent() throws {
        func text(_ weight: Attributed.FontWeight, _ copied: String) -> AttributedText {
            AttributedText { Paragraph { Text("¥1,299").fontWeight(weight).copyText(copied) } }
                .font(.system(size: 16))
        }

        let container = TextContainer(width: 300)
        let from = text(.regular, "from").prepare(in: container).layout
        let to = text(.bold, "to").prepare(in: container).layout
        let middle = try XCTUnwrap(Attributed.TextLayout.interpolating(from: from, to: to, progress: 0.5))

        XCTAssertEqual(middle.copiedText, "to")
    }

    func testCopyingWorksOffTheMainThread() async {
        let copied = await Task.detached {
            AttributedText { Paragraph { "a"; Text("b").copyText("B") } }
                .prepare(in: TextContainer(width: 200))
                .layout
                .copyText(in: NSRange(location: 0, length: 2))
        }.value

        XCTAssertEqual(copied, "aB")
    }

    func testWordsAreToldApartFromWhatSeparatesThem() {
        let layout = inline {
            "Hi, 中文 👍 "
            star
        }
        let text = layout.text(in: layout.visibleRange) as NSString

        XCTAssertTrue(layout.isWord(at: 0))
        XCTAssertFalse(layout.isWord(at: 2))
        XCTAssertFalse(layout.isWord(at: 3))
        XCTAssertTrue(layout.isWord(at: 4))
        XCTAssertTrue(layout.isWord(at: text.range(of: "👍").location))
        XCTAssertTrue(layout.isWord(at: text.range(of: "\u{FFFC}").location))
        XCTAssertFalse(layout.isWord(at: layout.textLength))
        XCTAssertFalse(layout.isWord(at: -1))
    }

    func testWritingDirectionFollowsTheParagraph() {
        let layout = layout(AttributedText {
            Paragraph { "Hello" }
            Paragraph { "שלום" }
            Paragraph { "Hello" }.baseWritingDirection(.rightToLeft)
        })

        XCTAssertEqual(layout.writingDirection(at: 0), .leftToRight)
        XCTAssertEqual(layout.writingDirection(at: 6), .rightToLeft)
        XCTAssertEqual(layout.writingDirection(at: 11), .rightToLeft)
    }

    func testReadingTextStartsAnywhere() {
        let paragraphs = (0..<50).map { "Paragraph \($0)" }
        let layout = layout(AttributedText {
            for text in paragraphs {
                Paragraph { text }
            }
        })
        let whole = paragraphs.joined(separator: "\n") as NSString

        XCTAssertEqual(layout.text(in: NSRange(location: 0, length: whole.length)), whole as String)

        for location in stride(from: 0, to: whole.length, by: 7) {
            let range = NSRange(location: location, length: min(31, whole.length - location))
            XCTAssertEqual(layout.text(in: range), whole.substring(with: range))
        }
    }

    func testDumpShowsOverrides() {
        let dump = AttributedText { Paragraph { Text("a").copyText("b") } }.lower().document.dump()

        XCTAssertTrue(dump.contains("COPY \"b\""), dump)
        XCTAssertTrue(dump.contains("END"), dump)
    }
}
