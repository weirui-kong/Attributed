// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#if canImport(UIKit)
import AttributedCore
import AttributedEngineObjC
import AttributedViewObjC
import UIKit
import XCTest
@testable import AttributedUI

private typealias AttributedText = Attributed.AttributedText
private typealias Paragraph = Attributed.Paragraph
private typealias Text = Attributed.Text

private let sentence = "The quick brown fox jumps. It runs far away, over the field!"

private func text(_ string: String, size: CGFloat = 16) -> AttributedText {
    AttributedText { Paragraph { string } }.font(.systemFont(ofSize: size))
}

@MainActor
private final class SelectionDelegate: Attributed.TextViewDelegate {
    var ranges: [NSRange?] = []
    var menuRanges: [NSRange] = []
    var onChange: ((Attributed.TextView) -> Void)?

    func textViewDidChangeSelection(_ textView: Attributed.TextView) {
        ranges.append(textView.selectedRange)
        onChange?(textView)
    }

    func textView(
        _ textView: Attributed.TextView,
        editMenuForTextIn range: NSRange,
        suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        menuRanges.append(range)
        return UIMenu(children: suggestedActions + [UIAction(title: "Quote") { _ in }])
    }
}

@MainActor
final class TextViewSelectionTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    private func makeTextView(_ content: AttributedText? = text(sentence), width: CGFloat = 300) -> Attributed.TextView {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        textView.isSelectable = true
        textView.text = content
        return textView
    }

    private func selected(_ textView: Attributed.TextView) -> String? {
        textView.layoutIfNeeded()
        return textView.selectedRange.map { textView.textLayout?.text(in: $0) ?? "" }
    }

    // MARK: - Selecting from code

    func testNothingIsSelectableByDefault() {
        let textView = Attributed.TextView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        textView.text = text(sentence)
        textView.selectAll()

        XCTAssertFalse(textView.isSelectable)
        XCTAssertNil(textView.selectedRange)
        XCTAssertNil(textView.selectedText)
        XCTAssertFalse(textView.select(.word, at: 0))
        XCTAssertFalse(textView.copySelection())
        XCTAssertFalse(textView.showEditMenu())
        textView.clearSelection()
        textView.hideEditMenu()
        textView.scrollRangeToVisible(NSRange(location: 0, length: 3))
    }

    func testSelectionFromCodeNeedsNoLayoutPassFirst() {
        let textView = makeTextView()
        textView.selectedRange = NSRange(location: 4, length: 5)
        XCTAssertEqual(selected(textView), "quick")
        XCTAssertEqual(textView.selectedText, "quick")

        textView.text = text("Other words")
        XCTAssertTrue(textView.select(.word, at: 7))
        XCTAssertEqual(selected(textView), "words")
    }

    func testSelectAllClearAndAnEmptyRange() {
        let textView = makeTextView()
        textView.selectAll()
        XCTAssertEqual(textView.selectedRange, NSRange(location: 0, length: sentence.utf16.count))
        textView.clearSelection()
        XCTAssertNil(textView.selectedRange)
        textView.selectAll()
        textView.selectedRange = NSRange(location: 3, length: 0)
        XCTAssertNil(textView.selectedRange)
        XCTAssertNil(textView.selectedText)
    }

    func testRangesPastTheTextAreCut() {
        let textView = makeTextView(text("abc"))
        textView.selectedRange = NSRange(location: 1, length: 100)
        XCTAssertEqual(textView.selectedRange, NSRange(location: 1, length: 2))
        textView.selectedRange = NSRange(location: 100, length: 5)
        XCTAssertNil(textView.selectedRange)
        textView.selectedRange = NSRange(location: 1, length: Int.max - 1)
        XCTAssertEqual(textView.selectedRange, NSRange(location: 1, length: 2))
    }

    func testSelectingEveryUnitAtAnOffset() {
        let textView = makeTextView(AttributedText {
            Paragraph { sentence }
            Paragraph { "👍🏽 done" }
        }
        .font(.systemFont(ofSize: 16)))

        XCTAssertTrue(textView.select(.word, at: 5))
        XCTAssertEqual(selected(textView), "quick")
        XCTAssertTrue(textView.select(.character, at: 5))
        XCTAssertEqual(selected(textView), "u")
        XCTAssertTrue(textView.select(.sentence, at: 30))
        XCTAssertEqual(selected(textView)?.hasPrefix("It runs"), true)
        XCTAssertTrue(textView.select(.paragraph, at: 5))
        XCTAssertEqual(selected(textView), sentence)
        XCTAssertTrue(textView.select(.line, at: 0))
        XCTAssertEqual(textView.selectedRange, textView.textLayout?.engine.rangeOfLine(at: 0))
        XCTAssertTrue(textView.select(.character, at: sentence.utf16.count + 1))
        XCTAssertEqual(selected(textView), "👍🏽")
        XCTAssertTrue(textView.select(.word, at: textView.textLayout!.visibleRange.length))
        XCTAssertEqual(selected(textView), "done")

        // A space, the outside, and no text select nothing and keep what was.
        XCTAssertFalse(textView.select(.word, at: 3))
        XCTAssertFalse(textView.select(.word, at: -1))
        XCTAssertFalse(textView.select(.word, at: 1000))
        XCTAssertEqual(selected(textView), "done")
        XCTAssertFalse(makeTextView(nil).select(.word, at: 0))
        XCTAssertFalse(makeTextView(text("")).select(.word, at: 0))
    }

    func testSelectingAtAPoint() throws {
        let textView = makeTextView()
        textView.layoutIfNeeded()
        let fox = try XCTUnwrap(textView.textLayout?.boundingRect(for: NSRange(location: 16, length: 3)))

        XCTAssertTrue(textView.select(.word, at: CGPoint(x: fox.midX, y: fox.midY)))
        XCTAssertEqual(selected(textView), "fox")
        XCTAssertFalse(textView.select(.word, at: CGPoint(x: 10, y: 190)))
        XCTAssertEqual(selected(textView), "fox")
    }

    func testOverriddenNodesAreSelectedAsAWholeAndCopyAsTheirOverride() {
        let textView = makeTextView(AttributedText {
            Paragraph {
                "Pay "
                Text("¥1,299").copyText("1299")
                " now"
            }
        })
        textView.selectedRange = NSRange(location: 6, length: 1)
        XCTAssertEqual(textView.selectedRange, NSRange(location: 4, length: 6))
        XCTAssertEqual(textView.selectedText, "1299")
        XCTAssertTrue(textView.select(.word, at: 6))
        XCTAssertEqual(textView.selectedRange, NSRange(location: 4, length: 6))
        textView.selectAll()
        XCTAssertEqual(textView.selectedText, "Pay 1299 now")
    }

    func testNothingToCopyReportsFalse() {
        let textView = makeTextView(AttributedText { Paragraph { Text("12").copyText("") } })
        textView.selectAll()
        XCTAssertEqual(textView.selectedText, "")
        XCTAssertFalse(textView.copySelection())
        textView.clearSelection()
        XCTAssertFalse(textView.copySelection())
    }

    func testASelectableTextViewIsReleased() {
        weak var released: Attributed.TextView?

        autoreleasepool {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
            let textView = makeTextView()
            textView.delegate = SelectionDelegate()
            window.addSubview(textView)
            window.isHidden = false
            textView.selectAll()
            textView.showEditMenu()
            textView.hideEditMenu()
            textView.removeFromSuperview()
            window.isHidden = true
            released = textView
        }

        let deadline = Date().addingTimeInterval(3)

        while released != nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        XCTAssertNil(released)
    }

    // MARK: - Reporting

    func testEachChangeIsReportedOnce() {
        let delegate = SelectionDelegate()
        let textView = makeTextView()
        textView.delegate = delegate
        textView.selectAll()
        textView.selectAll()
        textView.selectedRange = NSRange(location: 0, length: 3)
        textView.clearSelection()
        textView.clearSelection()

        XCTAssertEqual(delegate.ranges, [
            NSRange(location: 0, length: sentence.utf16.count),
            NSRange(location: 0, length: 3),
            nil,
        ])
    }

    func testNewTextReportsAfterItIsInPlaceSoTheDelegateMaySetTextAgain() {
        let delegate = SelectionDelegate()
        let textView = makeTextView()
        textView.delegate = delegate
        textView.selectAll()
        delegate.ranges = []
        var seen: [String?] = []
        delegate.onChange = { textView in
            seen.append(textView.display.document?.plainText)

            if seen.count == 1 {
                textView.text = text("third")
                textView.selectAll()
            }
        }
        textView.text = text("second")

        XCTAssertEqual(seen.count, 2)
        XCTAssertEqual(delegate.ranges, [nil, NSRange(location: 0, length: 5)])
        XCTAssertEqual(textView.selectedText, "third")
    }

    func testTheDelegateMaySetTextWhenALayoutCutsTheSelection() {
        let delegate = SelectionDelegate()
        let textView = makeTextView(width: 100)
        textView.delegate = delegate
        textView.selectAll()
        delegate.onChange = { textView in
            delegate.onChange = nil
            textView.text = text("replaced")
        }
        textView.maximumNumberOfLines = 1
        textView.layoutIfNeeded()
        textView.layoutIfNeeded()

        XCTAssertNil(textView.selectedRange)
        XCTAssertEqual(textView.display.document?.plainText, "replaced")
    }

    // MARK: - Changes of text

    func testSameCharactersKeepTheSelection() {
        let delegate = SelectionDelegate()
        let textView = makeTextView()
        textView.select(.word, at: 5)
        textView.delegate = delegate
        textView.text = text(sentence, size: 30)
        textView.setText(text(sentence, size: 12).prepare(in: Attributed.TextContainer(width: 300)))
        XCTAssertEqual(selected(textView), "quick")
        XCTAssertEqual(delegate.ranges.count, 0)
        textView.text = text(sentence + " ")
        XCTAssertNil(textView.selectedRange)
        XCTAssertEqual(delegate.ranges.count, 1)
        textView.text = nil
        XCTAssertEqual(delegate.ranges.count, 1)
    }

    func testTheSelectionFollowsAnInterpolation() throws {
        let pair = Attributed.TextInterpolation(from: text(sentence, size: 12), to: text(sentence, size: 30))
        let textView = makeTextView(nil)
        XCTAssertTrue(textView.setText(pair, progress: 0))
        textView.select(.word, at: 5)
        var previous: CGFloat = 0

        for step in 0...10 {
            textView.setText(pair, progress: Double(step) / 10)
            textView.layoutIfNeeded()
            XCTAssertEqual(selected(textView), "quick")
            let input = try XCTUnwrap(textView.display.selectionView)
            let rect = input.firstRect(for: try XCTUnwrap(input.selectedTextRange))
            XCTAssertGreaterThan(rect.height, previous)
            previous = rect.height
        }
    }

    func testATransitionHidesTheSelectionUntilItEnds() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 400))
        self.window = window
        let textView = makeTextView()
        window.addSubview(textView)
        window.isHidden = false
        textView.select(.word, at: 5)
        textView.layoutIfNeeded()
        let ended = expectation(description: "transition ended")
        textView.setText(text(sentence, size: 24), transition: .interpolate()) { _ in ended.fulfill() }
        let input = try XCTUnwrap(textView.display.selectionView)

        XCTAssertTrue(input.isSuspended)
        XCTAssertEqual(selected(textView), "quick")
        wait(for: [ended], timeout: 5)
        XCTAssertFalse(input.isSuspended)
        XCTAssertEqual(selected(textView), "quick")
    }

    // MARK: - Hit testing

    func testHandlesOutsideTheBoundsStillGetTouches() {
        let textView = makeTextView()
        let above = CGPoint(x: 0, y: -8)
        XCTAssertFalse(textView.point(inside: above, with: nil))
        textView.selectAll()
        XCTAssertTrue(textView.point(inside: above, with: nil))
        XCTAssertTrue(textView.hitTest(above, with: nil) === textView.display.selectionView)
        textView.clearSelection()
        XCTAssertFalse(textView.point(inside: above, with: nil))
    }

    // MARK: - Scrolling

    func testScrollingToARange() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        self.window = window
        let scrollView = UIScrollView(frame: window.bounds)
        scrollView.contentInsetAdjustmentBehavior = .never
        window.addSubview(scrollView)
        window.isHidden = false
        let textView = makeTextView(AttributedText {
            for _ in 0..<60 {
                Paragraph { sentence }
            }
        }
        .font(.systemFont(ofSize: 16)))
        let height = textView.measuredSize(forWidth: 300).height
        textView.frame.size.height = height
        // Auto Layout often leaves the width at zero.
        scrollView.contentSize = CGSize(width: 0, height: height)
        scrollView.addSubview(textView)
        let length = textView.textLayout?.visibleRange.length ?? 0

        textView.scrollRangeToVisible(NSRange(location: length - 1, length: 1), animated: false)
        XCTAssertEqual(scrollView.contentOffset.y, height - 300, accuracy: 1)
        let offset = scrollView.contentOffset.y
        textView.scrollRangeToVisible(NSRange(location: length - 3, length: 2), animated: false)
        XCTAssertEqual(scrollView.contentOffset.y, offset)
        // Too tall to fit: its start.
        textView.scrollRangeToVisible(NSRange(location: 0, length: length), animated: false)
        XCTAssertEqual(scrollView.contentOffset.y, 0, accuracy: 1)
        textView.scrollRangeToVisible(NSRange(location: length * 2, length: 5), animated: false)
    }

    // MARK: - Menu

    @available(iOS 16.0, *)
    func testTheDelegateAddsMenuItems() throws {
        let delegate = SelectionDelegate()
        let textView = makeTextView()
        textView.delegate = delegate
        textView.select(.word, at: 5)
        let input = try XCTUnwrap(textView.display.selectionView)
        let range = try XCTUnwrap(input.selectedTextRange)
        let menu = input.editMenu(for: range, suggestedActions: [UIAction(title: "Copy") { _ in }])

        XCTAssertEqual(menu?.children.map { $0.title }, ["Copy", "Quote"])
        XCTAssertEqual(delegate.menuRanges, [NSRange(location: 4, length: 5)])
        textView.delegate = nil
        XCTAssertNil(input.editMenu(for: range, suggestedActions: []))
    }
}
#endif
