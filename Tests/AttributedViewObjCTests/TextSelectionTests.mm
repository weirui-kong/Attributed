// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#import "ATRDocumentBuilder.h"
#import "ATRSelectionAutoscroller.h"
#import "ATRTextDisplayView.h"

#if !TARGET_OS_OSX

#include <vector>

namespace {

constexpr NSRange kNoRange = {NSNotFound, 0};

NSString *const kLongText =
    @"The quick brown fox jumps over the lazy dog and keeps running across the field.";

struct Piece {
    NSString *text;
    NSString *copyText = nil;
    BOOL tappable = NO;
};

ATRTextStyle fontStyle(ATRDocumentBuilder *builder, CGFloat size) {
    ATRTextStyle style = {};
    style.fields = ATRTextStyleFieldFont;
    style.font = [builder registerFont:[UIFont systemFontOfSize:size]];
    return style;
}

ATRDocument *makeDocument(const std::vector<std::vector<Piece>> &paragraphs, CGFloat size = 16, CGFloat lineSpacing = 0) {
    ATRDocumentBuilder *builder = [[ATRDocumentBuilder alloc] init];
    ATRTextStyle style = fontStyle(builder, size);

    for (const auto &pieces : paragraphs) {
        ATRParagraphStyle paragraphStyle = {};
        paragraphStyle.fields = ATRParagraphStyleFieldLineSpacing;
        paragraphStyle.lineSpacing = lineSpacing;
        [builder beginParagraph:paragraphStyle textStyle:style];

        for (const Piece &piece : pieces) {
            uint32_t interaction = ATRNoInteraction;

            if (piece.tappable) {
                ATRGesture gesture = {};
                gesture.kind = ATRGestureKindTap;
                gesture.tapCount = 1;
                interaction = [builder registerInteractionWithGesture:gesture];
            }

            if (piece.copyText) {
                [builder pushCopyText:piece.copyText];
            }

            [builder pushSpan:{} interaction:interaction];
            [builder appendText:piece.text];
            [builder popSpan];

            if (piece.copyText) {
                [builder popSpan];
            }
        }

        [builder endParagraph];
    }

    return [builder finish];
}

ATRDocument *makeDocument(NSString *text) {
    return makeDocument({{{text}}});
}

ATRTextDisplayView *makeView(ATRDocument *document, CGFloat width = 320) {
    ATRTextDisplayView *view = [[ATRTextDisplayView alloc] initWithFrame:CGRectMake(0, 0, width, 400)];
    view.selectable = YES;
    view.document = document;
    [view layoutIfNeeded];
    return view;
}

UITextPosition *position(ATRTextSelectionView *view, NSInteger offset) {
    return [view positionFromPosition:view.beginningOfDocument offset:offset];
}

UITextRange *range(ATRTextSelectionView *view, NSInteger location, NSInteger length) {
    return [view textRangeFromPosition:position(view, location) toPosition:position(view, location + length)];
}

NSInteger offset(ATRTextSelectionView *view, UITextPosition *value) {
    return value ? [view offsetFromPosition:view.beginningOfDocument toPosition:value] : -1;
}

NSRange rangeOf(ATRTextSelectionView *view, UITextRange *value) {
    if (!value) {
        return kNoRange;
    }

    NSInteger start = offset(view, value.start);
    return NSMakeRange(start, offset(view, value.end) - start);
}

NSUInteger countOf(NSArray<UITextSelectionRect *> *rects, BOOL (^matches)(UITextSelectionRect *)) {
    NSUInteger count = 0;

    for (UITextSelectionRect *rect in rects) {
        count += matches(rect) ? 1 : 0;
    }

    return count;
}

} // namespace

#define AssertRange(value, location, length) XCTAssertEqualObjects( \
    NSStringFromRange(value), NSStringFromRange(NSMakeRange(location, length)))

@interface TouchEvent : UIEvent
@end

@implementation TouchEvent

- (UIEventType)type {
    return UIEventTypeTouches;
}

@end

// Counts the menus shown from code. No view is first responder in these tests.
@interface MenuCountingView : ATRTextSelectionView
@property (nonatomic) BOOL hasFocus;
@property (nonatomic) NSUInteger menuCount;
@end

@implementation MenuCountingView

- (BOOL)isFirstResponder {
    return _hasFocus;
}

- (BOOL)showEditMenu {
    ++_menuCount;
    return YES;
}

@end

@interface TextSelectionTests : XCTestCase
@end

@implementation TextSelectionTests {
    UIWindow *_window;
}

- (void)tearDown {
    _window.hidden = YES;
    _window = nil;
    [super tearDown];
}

- (void)show:(UIView *)view {
    _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 600)];
    [_window addSubview:view];
    _window.hidden = NO;
    [view layoutIfNeeded];
}

#pragma mark - Turning it on

- (void)testNothingChangesByDefault {
    ATRTextDisplayView *view = [[ATRTextDisplayView alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
    view.document = makeDocument(kLongText);
    [view layoutIfNeeded];

    XCTAssertFalse(view.isSelectable);
    XCTAssertNil(view.selectionView);
    XCTAssertEqual(view.subviews.count, 0u);
    XCTAssertFalse(view.canBecomeFirstResponder);
    view.selectedRange = NSMakeRange(0, 3);
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
    XCTAssertEqual([view hitTest:CGPointMake(10, 10) withEvent:nil], view);
}

- (void)testTurningSelectionOffRemovesTheViewAndTheSelection {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    __block NSUInteger changes = 0;
    view.selectionDidChangeHandler = ^{
        changes += 1;
    };
    view.selectedRange = NSMakeRange(4, 5);
    view.selectable = NO;

    XCTAssertEqual(changes, 2u);
    XCTAssertNil(view.selectionView);
    XCTAssertEqual(view.subviews.count, 0u);
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
}

- (void)testSelectionTurnedOnAfterLayoutWorksAtOnce {
    ATRTextDisplayView *view = [[ATRTextDisplayView alloc] initWithFrame:CGRectMake(0, 0, 320, 400)];
    view.document = makeDocument(kLongText);
    [view layoutIfNeeded];
    view.selectable = YES;
    view.selectedRange = NSMakeRange(4, 5);

    AssertRange(view.selectedRange, 4, 5);
    XCTAssertGreaterThan([view.selectionView selectionRectsForRange:view.selectionView.selectedTextRange].count, 0u);
}

#pragma mark - Hit testing and layers

- (void)testPlainTextHitsTheSelectionViewAndInteractiveTextItsHitView {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"Plain text "}, {@"tap me", nil, YES}}}));
    CGPoint plain = CGPointMake(10, 10);
    CGRect tappable = [view.textLayout boundingRectForRange:NSMakeRange(11, 6)];
    CGPoint inside = CGPointMake(CGRectGetMidX(tappable), CGRectGetMidY(tappable));

    XCTAssertEqual([view hitTest:plain withEvent:nil], view.selectionView);
    XCTAssertEqual([view hitTest:inside withEvent:nil], view.hitViews.firstObject);

    // Turned on after the hit views exist, it still goes below them.
    view.selectable = NO;
    view.selectable = YES;
    XCTAssertEqual([view hitTest:inside withEvent:nil], view.hitViews.firstObject);
    XCTAssertEqual([view hitTest:plain withEvent:nil], view.selectionView);
}

- (void)testHandlesComeBeforeInteractiveTextAndReachOutOfTheBounds {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"Plain text "}, {@"tap me", nil, YES}}}));
    CGRect tappable = [view.textLayout boundingRectForRange:NSMakeRange(11, 6)];
    CGPoint nearStart = CGPointMake(CGRectGetMinX(tappable) + 3, CGRectGetMidY(tappable));
    CGPoint above = CGPointMake(CGRectGetMinX(tappable), -10);

    XCTAssertEqual([view hitTest:nearStart withEvent:nil], view.hitViews.firstObject);
    XCTAssertNil([view hitTest:above withEvent:nil]);
    view.selectedRange = NSMakeRange(0, 11);
    XCTAssertEqual([view hitTest:nearStart withEvent:nil], view.selectionView);
    XCTAssertEqual([view hitTest:above withEvent:nil], view.selectionView);
    XCTAssertFalse([view isSelectionHandleAtPoint:CGPointMake(CGRectGetMaxX(tappable) + 60, 10)]);
}

- (void)testTilesStayBelowTheSelectionView {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    view.viewportRenderingEnabled = YES;
    [self show:view];
    XCTAssertGreaterThan(view.renderedTileIndexes.count, 0u);

    for (CALayer *layer in view.layer.sublayers) {
        if (layer != view.selectionView.layer) {
            XCTAssertLessThan(layer.zPosition, view.selectionView.layer.zPosition);
        }
    }
}

- (void)testSelectingRedrawsNothing {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    [self show:view];
    CALayer *surface = nil;

    for (CALayer *layer in view.layer.sublayers) {
        surface = layer.contents ? layer : surface;
    }

    id contents = surface.contents;
    XCTAssertNotNil(contents);
    view.selectedRange = NSMakeRange(4, 20);
    [view layoutIfNeeded];
    XCTAssertEqual(surface.contents, contents);
}

#pragma mark - Selected range

- (void)testSettingARangeWidensClampsAndReportsOnce {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"a "}, {@"¥1,299", @"1299"}, {@" b"}}}));
    __block NSUInteger changes = 0;
    view.selectionDidChangeHandler = ^{
        changes += 1;
    };

    view.selectedRange = NSMakeRange(3, 2);
    AssertRange(view.selectedRange, 2, 6);
    XCTAssertEqual(changes, 1u);
    view.selectedRange = NSMakeRange(4, 1);
    XCTAssertEqual(changes, 1u);
    view.selectedRange = NSMakeRange(9, 100);
    AssertRange(view.selectedRange, 9, 1);
    XCTAssertEqual(changes, 2u);
    view.selectedRange = NSMakeRange(1, 0);
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
    XCTAssertNil(view.selectionView.selectedTextRange);
    XCTAssertEqual(changes, 3u);
    view.selectedRange = kNoRange;
    XCTAssertEqual(changes, 3u);
}

- (void)testARangeSetWithTheTextIsCheckedAgainstItsLayout {
    ATRTextDisplayView *view = makeView(nil);
    view.document = makeDocument(kLongText);
    view.maximumNumberOfLines = 1;
    view.selectedRange = NSMakeRange(0, 1000);
    NSRange before = view.selectedRange;
    [view layoutIfNeeded];

    XCTAssertTrue(view.textLayout.isTruncated);
    AssertRange(before, 0, view.textLayout.visibleRange.length);
    AssertRange(view.selectedRange, 0, view.textLayout.visibleRange.length);
}

- (void)testARangeSetWithoutAWidthWaitsForTheLayout {
    ATRTextDisplayView *view = [[ATRTextDisplayView alloc] initWithFrame:CGRectZero];
    view.selectable = YES;
    view.document = makeDocument({{{@"a "}, {@"¥1,299", @"1299"}}});
    view.selectedRange = NSMakeRange(4, 1000);
    AssertRange(view.selectedRange, 4, 4);
    view.frame = CGRectMake(0, 0, 320, 100);
    [view layoutIfNeeded];
    AssertRange(view.selectedRange, 2, 6);
}

#pragma mark - Text and layout changes

- (void)testNewTextClearsTheSelectionUnlessItsCharactersAreEqual {
    ATRTextDisplayView *view = makeView(makeDocument(@"Hello world"));
    view.selectedRange = NSMakeRange(6, 5);
    view.document = makeDocument({{{@"Hello world"}}}, 30);
    AssertRange(view.selectedRange, 6, 5);
    [view layoutIfNeeded];
    AssertRange(view.selectedRange, 6, 5);

    // The same characters with a new override: the selection grows over it.
    view.document = makeDocument({{{@"Hel"}, {@"lo world", @"x"}}});
    [view layoutIfNeeded];
    AssertRange(view.selectedRange, 3, 8);

    __block NSUInteger changes = 0;
    view.selectionDidChangeHandler = ^{
        changes += 1;
    };
    view.document = makeDocument(@"Hello there");
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
    XCTAssertEqual(changes, 1u);
    [view layoutIfNeeded];
    XCTAssertEqual(changes, 1u);

    view.selectedRange = NSMakeRange(0, 5);
    view.document = nil;
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
}

- (void)testRelayoutKeepsTheSelectionAndMovesItsRects {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    view.selectedRange = NSMakeRange(35, 8);
    CGRect before = [view.selectionView firstRectForRange:view.selectionView.selectedTextRange];
    view.frame = CGRectMake(0, 0, 120, 400);
    [view layoutIfNeeded];
    CGRect after = [view.selectionView firstRectForRange:view.selectionView.selectedTextRange];

    AssertRange(view.selectedRange, 35, 8);
    XCTAssertGreaterThan(CGRectGetMinY(after), CGRectGetMinY(before));
}

- (void)testTruncationCutsTheSelection {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText), 120);
    view.selectedRange = NSMakeRange(4, 60);
    __block NSUInteger changes = 0;
    view.selectionDidChangeHandler = ^{
        changes += 1;
    };
    view.maximumNumberOfLines = 1;
    [view layoutIfNeeded];
    XCTAssertEqual(NSMaxRange(view.selectedRange), NSMaxRange(view.textLayout.visibleRange));
    XCTAssertEqual(changes, 1u);

    view.maximumNumberOfLines = 0;
    [view layoutIfNeeded];
    view.selectedRange = NSMakeRange(60, 5);
    view.maximumNumberOfLines = 1;
    [view layoutIfNeeded];
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
}

#pragma mark - Text input: text and positions

- (void)testTextInputReadsTextAndNeverChangesIt {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"ab"}}, {{@"¥1", @"1"}}}));
    ATRTextSelectionView *input = view.selectionView;

    XCTAssertTrue(input.hasText);
    XCTAssertEqualObjects([input textInRange:range(input, 0, 5)], @"ab\n¥1");
    XCTAssertEqual(offset(input, input.endOfDocument), 5);
    [input insertText:@"x"];
    [input deleteBackward];
    [input replaceRange:range(input, 0, 2) withText:@"zz"];
    [input setMarkedText:@"m" selectedRange:NSMakeRange(0, 1)];
    XCTAssertNil(input.markedTextRange);
    XCTAssertEqualObjects([input textInRange:range(input, 0, 5)], @"ab\n¥1");

    if (@available(iOS 18.0, *)) {
        XCTAssertFalse(input.isEditable);
    }
}

- (void)testTextInputWithoutTextAnswersSafely {
    ATRTextDisplayView *view = makeView(nil);
    ATRTextSelectionView *input = view.selectionView;
    UITextRange *empty = [input textRangeFromPosition:input.beginningOfDocument toPosition:input.endOfDocument];

    XCTAssertFalse(input.hasText);
    XCTAssertTrue(empty.isEmpty);
    XCTAssertEqualObjects([input textInRange:empty], @"");
    XCTAssertEqual([input selectionRectsForRange:empty].count, 0u);
    XCTAssertNotNil([input closestPositionToPoint:CGPointMake(10, 10)]);
    XCTAssertNil([input characterRangeAtPoint:CGPointMake(10, 10)]);
    XCTAssertNil([input.tokenizer rangeEnclosingPosition:input.beginningOfDocument
                                         withGranularity:UITextGranularityWord
                                             inDirection:UITextStorageDirectionForward]);
    XCTAssertFalse([input canPerformAction:@selector(selectAll:) withSender:nil]);
    [input selectAll:nil];
    XCTAssertFalse([input showEditMenu]);
}

- (void)testPositionsMoveByCharacterLineAndDirection {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"a👍🏽b"}}, {{@"שלום"}}, {{kLongText}}}), 160);
    ATRTextSelectionView *input = view.selectionView;
    auto move = [&](NSInteger from, UITextLayoutDirection direction, NSInteger count) {
        return offset(input, [input positionFromPosition:position(input, from) inDirection:direction offset:count]);
    };

    XCTAssertEqual(move(0, UITextLayoutDirectionRight, 2), 5);
    XCTAssertEqual(move(5, UITextLayoutDirectionLeft, 1), 1);
    XCTAssertEqual(move(0, UITextLayoutDirectionLeft, 1), -1);
    // Left goes forward in a right-to-left paragraph.
    XCTAssertEqual(move(7, UITextLayoutDirectionLeft, 1), 8);

    NSRange firstLine = [view.textLayout rangeOfLineAtIndex:2];
    NSRange secondLine = [view.textLayout rangeOfLineAtIndex:3];
    NSInteger down = move(firstLine.location + 4, UITextLayoutDirectionDown, 1);
    XCTAssertTrue(NSLocationInRange(down, secondLine));
    XCTAssertEqual(move(firstLine.location + 4, UITextLayoutDirectionUp, 10), 0);
    XCTAssertEqual(move(firstLine.location, UITextLayoutDirectionDown, 100), offset(input, input.endOfDocument));

    XCTAssertNil(position(input, -1));
    XCTAssertNil(position(input, 10000));
    XCTAssertEqual([input comparePosition:position(input, 1) toPosition:position(input, 2)], NSOrderedAscending);
    XCTAssertEqual([input baseWritingDirectionForPosition:position(input, 8) inDirection:UITextStorageDirectionForward],
                   NSWritingDirectionRightToLeft);
}

- (void)testPointsMapToPositionsAndCharacters {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText), 160);
    ATRTextSelectionView *input = view.selectionView;
    CGRect fox = [view.textLayout boundingRectForRange:NSMakeRange(4, 1)];
    CGPoint point = CGPointMake(CGRectGetMinX(fox) + 1, CGRectGetMidY(fox));

    XCTAssertEqual(offset(input, [input closestPositionToPoint:point]), 4);
    AssertRange(rangeOf(input, [input characterRangeAtPoint:point]), 4, 1);
    XCTAssertEqual(offset(input, [input closestPositionToPoint:point withinRange:range(input, 6, 4)]), 6);
    XCTAssertEqual(offset(input, [input closestPositionToPoint:CGPointMake(0, 9999) withinRange:range(input, 6, 4)]), 10);
}

#pragma mark - Text input: rects

- (void)testOneRectHoldsEachEndOfAnyRange {
    ATRTextDisplayView *view = makeView(makeDocument({{{kLongText}}, {}, {{@"Hello שלום עולם world"}}}), 160);
    ATRTextSelectionView *input = view.selectionView;
    NSInteger length = view.textLayout.textLength;

    for (NSInteger start = 0; start < length; start += 3) {
        for (NSInteger end = start + 1; end <= length; end += 7) {
            NSArray<UITextSelectionRect *> *rects = [input selectionRectsForRange:range(input, start, end - start)];
            NSUInteger starts = countOf(rects, ^BOOL(UITextSelectionRect *rect) {
                return rect.containsStart;
            });
            NSUInteger ends = countOf(rects, ^BOOL(UITextSelectionRect *rect) {
                return rect.containsEnd;
            });
            XCTAssertEqual(starts, 1u, @"%ld-%ld", (long)start, (long)end);
            XCTAssertEqual(ends, 1u, @"%ld-%ld", (long)start, (long)end);
        }
    }
}

- (void)testRectsJoinAcrossLineSpacing {
    ATRTextDisplayView *view = makeView(makeDocument({{{kLongText}}, {{kLongText}}}, 16, 10), 160);
    ATRTextSelectionView *input = view.selectionView;
    NSArray<UITextSelectionRect *> *rects = [input selectionRectsForRange:range(input, 0, view.textLayout.textLength)];

    for (NSUInteger index = 0; index + 1 < view.textLayout.lineCount; ++index) {
        ATRLineInfo line = [view.textLayout lineAtIndex:index];
        ATRLineInfo next = [view.textLayout lineAtIndex:index + 1];
        CGFloat expected = line.paragraph == next.paragraph ? CGRectGetMinY(next.frame) : CGRectGetMaxY(line.frame);
        XCTAssertEqualWithAccuracy(CGRectGetMaxY(rects[index].rect), expected, 0.01);
    }

    // The last selected line keeps its own height.
    NSRange firstLine = [view.textLayout rangeOfLineAtIndex:0];
    rects = [input selectionRectsForRange:range(input, 0, firstLine.length)];
    XCTAssertEqualWithAccuracy(CGRectGetMaxY(rects[0].rect), CGRectGetMaxY([view.textLayout lineAtIndex:0].frame), 0.01);
}

- (void)testRectsAreLimitedToTheVisibleRegionInALongText {
    if (@available(iOS 17.0, *)) {
        std::vector<std::vector<Piece>> paragraphs(2000, {{kLongText}});
        ATRTextDisplayView *view = [[ATRTextDisplayView alloc] initWithFrame:CGRectMake(0, 0, 320, 0)];
        view.document = makeDocument(paragraphs);
        view.viewportRenderingEnabled = YES;
        view.selectable = YES;
        CGFloat height = [view sizeThatFitsWidth:320].height;
        view.frame = CGRectMake(0, 0, 320, height);
        UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 320, 600)];
        scrollView.contentSize = view.bounds.size;
        [scrollView addSubview:view];
        [self show:scrollView];
        [view layoutIfNeeded];
        ATRTextSelectionView *input = view.selectionView;
        [input selectAll:nil];
        NSArray<UITextSelectionRect *> *rects = [input selectionRectsForRange:input.selectedTextRange];
        XCTAssertLessThan(rects.count, 200u);
        XCTAssertTrue(rects.firstObject.containsStart);
        XCTAssertTrue(rects.lastObject.containsEnd);

        scrollView.contentOffset = CGPointMake(0, height / 2);
        rects = [input selectionRectsForRange:input.selectedTextRange];
        XCTAssertLessThan(rects.count, 300u);
        NSUInteger inView = countOf(rects, ^BOOL(UITextSelectionRect *rect) {
            return CGRectIntersectsRect(rect.rect, CGRectMake(0, height / 2, 320, 600));
        });
        XCTAssertGreaterThan(inView, 20u);

        view.viewportRenderingEnabled = NO;
        rects = [input selectionRectsForRange:input.selectedTextRange];
        XCTAssertGreaterThanOrEqual(rects.count, view.textLayout.lineCount);
    }
}

#pragma mark - Text input: tokenizer

- (void)testTokenizerFindsWordsLinesAndParagraphs {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"Hi, big "}, {@"¥1,299 off", @"x"}}, {{kLongText}}}), 160);
    ATRTextSelectionView *input = view.selectionView;
    id<UITextInputTokenizer> tokenizer = input.tokenizer;
    auto unit = [&](NSInteger at, UITextGranularity granularity, UITextStorageDirection direction) {
        return rangeOf(input, [tokenizer rangeEnclosingPosition:position(input, at)
                                                withGranularity:granularity
                                                    inDirection:direction]);
    };

    AssertRange(unit(0, UITextGranularityWord, UITextStorageDirectionForward), 0, 2);
    AssertRange(unit(2, UITextGranularityWord, UITextStorageDirectionBackward), 0, 2);
    XCTAssertEqual(unit(2, UITextGranularityWord, UITextStorageDirectionForward).location, NSNotFound);
    XCTAssertEqual(unit(0, UITextGranularityWord, UITextStorageDirectionBackward).location, NSNotFound);
    // An overridden node is one unit of every kind.
    AssertRange(unit(10, UITextGranularityWord, UITextStorageDirectionForward), 8, 10);
    AssertRange(unit(10, UITextGranularityCharacter, UITextStorageDirectionForward), 8, 10);
    AssertRange(unit(3, UITextGranularityParagraph, UITextStorageDirectionForward), 0, 18);
    // The newline belongs to no paragraph.
    XCTAssertEqual(unit(18, UITextGranularityParagraph, UITextStorageDirectionForward).location, NSNotFound);
    AssertRange(unit(25, UITextGranularityLine, UITextStorageDirectionForward), 19, [view.textLayout rangeOfLineAtIndex:1].length);
    AssertRange(unit(25, UITextGranularityDocument, UITextStorageDirectionForward), 0, view.textLayout.textLength);
}

- (void)testTokenizerFindsBoundaries {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"Hi, big day"}}, {{@"Next"}}}));
    ATRTextSelectionView *input = view.selectionView;
    id<UITextInputTokenizer> tokenizer = input.tokenizer;
    auto boundary = [&](NSInteger from, UITextGranularity granularity, UITextStorageDirection direction) {
        return offset(input, [tokenizer positionFromPosition:position(input, from)
                                                  toBoundary:granularity
                                                 inDirection:direction]);
    };
    auto isAt = [&](NSInteger at, UITextGranularity granularity, UITextStorageDirection direction) {
        return [tokenizer isPosition:position(input, at) atBoundary:granularity inDirection:direction];
    };

    XCTAssertEqual(boundary(0, UITextGranularityWord, UITextStorageDirectionForward), 2);
    XCTAssertEqual(boundary(2, UITextGranularityWord, UITextStorageDirectionForward), 7);
    XCTAssertEqual(boundary(8, UITextGranularityWord, UITextStorageDirectionBackward), 4);
    XCTAssertEqual(boundary(11, UITextGranularityWord, UITextStorageDirectionForward), 16);
    XCTAssertEqual(boundary(16, UITextGranularityWord, UITextStorageDirectionForward), -1);
    XCTAssertEqual(boundary(0, UITextGranularityWord, UITextStorageDirectionBackward), -1);
    XCTAssertEqual(boundary(3, UITextGranularityParagraph, UITextStorageDirectionForward), 11);
    XCTAssertEqual(boundary(11, UITextGranularityParagraph, UITextStorageDirectionForward), 16);
    XCTAssertEqual(boundary(12, UITextGranularityParagraph, UITextStorageDirectionBackward), 0);

    XCTAssertTrue(isAt(2, UITextGranularityWord, UITextStorageDirectionForward));
    XCTAssertFalse(isAt(2, UITextGranularityWord, UITextStorageDirectionBackward));
    XCTAssertTrue(isAt(4, UITextGranularityWord, UITextStorageDirectionBackward));
    XCTAssertFalse(isAt(5, UITextGranularityWord, UITextStorageDirectionBackward));
    XCTAssertTrue(isAt(12, UITextGranularityParagraph, UITextStorageDirectionBackward));
}

#pragma mark - The system's own changes

- (void)testARangeFromTheSystemIsWidenedToWholeOverrides {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"a "}, {@"¥1,299", @"1299"}, {@" b"}}}));
    ATRTextSelectionView *input = view.selectionView;
    __block NSUInteger changes = 0;
    view.selectionDidChangeHandler = ^{
        changes += 1;
    };

    input.selectedTextRange = range(input, 0, 4);
    AssertRange(view.selectedRange, 0, 8);
    AssertRange(rangeOf(input, input.selectedTextRange), 0, 8);
    XCTAssertEqual(changes, 1u);

    // A tap leaves a caret for the system and no selection for the caller.
    input.selectedTextRange = range(input, 1, 0);
    AssertRange(rangeOf(input, input.selectedTextRange), 1, 0);
    XCTAssertEqual(view.selectedRange.location, NSNotFound);
    XCTAssertEqual(changes, 2u);
    input.selectedTextRange = nil;
    XCTAssertEqual(changes, 2u);
}

#pragma mark - Actions

- (void)testCopyAndSelectAll {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"Pay "}, {@"¥1,299", @"1299"}}, {{@"now"}}}));
    ATRTextSelectionView *input = view.selectionView;

    XCTAssertFalse([input canPerformAction:@selector(copy:) withSender:nil]);
    XCTAssertTrue([input canPerformAction:@selector(selectAll:) withSender:nil]);
    [input selectAll:nil];
    AssertRange(view.selectedRange, 0, 14);
    XCTAssertFalse([input canPerformAction:@selector(selectAll:) withSender:nil]);
    XCTAssertTrue([input canPerformAction:@selector(copy:) withSender:nil]);
    for (NSString *action in @[ @"cut:", @"paste:", @"delete:", @"toggleBoldface:" ]) {
        XCTAssertFalse([input canPerformAction:NSSelectorFromString(action) withSender:nil], @"%@", action);
    }
}

- (void)testNothingToCopyOffersNoCopy {
    ATRTextDisplayView *view = makeView(makeDocument({{{@"12 ", @""}, {@"code"}}}));
    view.selectedRange = NSMakeRange(0, 1);
    AssertRange(view.selectedRange, 0, 3);
    XCTAssertFalse([view.selectionView canPerformAction:@selector(copy:) withSender:nil]);
}

#pragma mark - Edit menu

- (MenuCountingView *)makeMenuCountingView {
    MenuCountingView *input = [[MenuCountingView alloc] initWithFrame:CGRectMake(0, 0, 320, 100)];
    input.layout = makeView(makeDocument(@"Some words")).textLayout;
    input.hasFocus = YES;
    input.selectedRange = NSMakeRange(0, 4);
    return input;
}

- (void)waitForTheMenu {
    XCTestExpectation *expectation = [self expectationWithDescription:@"The menu had time to appear"];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 4 / 10), dispatch_get_main_queue(), ^{
        [expectation fulfill];
    });
    [self waitForExpectations:@[ expectation ] timeout:5];
}

- (void)testSelectAllByTheUserShowsTheMenuAgain {
    MenuCountingView *input = [self makeMenuCountingView];
    [input selectAll:[[UIKeyCommand alloc] init]];
    AssertRange(input.selectedRange, 0, 10);
    // Not while the last menu is still closing.
    XCTAssertEqual(input.menuCount, 0);
    [self waitForTheMenu];
    XCTAssertEqual(input.menuCount, 1);

    [input selectAll:[[UIKeyCommand alloc] init]];
    [self waitForTheMenu];
    XCTAssertEqual(input.menuCount, 1);
}

- (void)testSelectAllFromCodeShowsNoMenu {
    MenuCountingView *input = [self makeMenuCountingView];
    [input selectAll:nil];
    AssertRange(input.selectedRange, 0, 10);
    [self waitForTheMenu];
    XCTAssertEqual(input.menuCount, 0);
}

- (void)testTheMenuDoesNotComeBackAfterAChange {
    NSArray<void (^)(MenuCountingView *)> *changes = @[
        ^(MenuCountingView *input) { input.selectedRange = NSMakeRange(5, 5); },
        ^(MenuCountingView *input) { input.selectedRange = kNoRange; },
        ^(MenuCountingView *input) { input.selectedTextRange = range(input, 5, 5); },
        ^(MenuCountingView *input) { [input hideEditMenu]; },
        ^(MenuCountingView *input) { input.suspended = YES; },
        ^(MenuCountingView *input) { [input removeSelectionAndLayout]; },
        ^(MenuCountingView *input) { input.hasFocus = NO; },
    ];
    NSMutableArray<MenuCountingView *> *inputs = [NSMutableArray array];

    for (void (^change)(MenuCountingView *) in changes) {
        MenuCountingView *input = [self makeMenuCountingView];
        [input selectAll:[[UIKeyCommand alloc] init]];
        change(input);
        [inputs addObject:input];
    }

    [self waitForTheMenu];
    [inputs enumerateObjectsUsingBlock:^(MenuCountingView *input, NSUInteger index, BOOL *stop) {
        XCTAssertEqual(input.menuCount, 0, @"change %lu", static_cast<unsigned long>(index));
    }];
}

- (void)testATapThatClosesTheMenuDoesNotOpenAnother {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    ATRTextSelectionView *input = view.selectionView;
    view.selectedRange = NSMakeRange(4, 5);

    if (@available(iOS 16.0, *)) {
        auto touch = [&] {
            [input hitTest:CGPointMake(10, 10) withEvent:[[TouchEvent alloc] init]];
        };
        auto close = [&] {
            auto delegate = static_cast<id<UIEditMenuInteractionDelegate>>(input);
            UIEditMenuInteraction *interaction = [[UIEditMenuInteraction alloc] initWithDelegate:delegate];
            [delegate editMenuInteraction:interaction
                willDismissMenuForConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil
                                                                                         sourcePoint:CGPointZero]
                                       animator:(id<UIEditMenuInteractionAnimating>)[[NSObject alloc] init]];
        };
        // What the interaction shows when it asks: nil is the system's menu.
        auto menu = [&] {
            return [input editMenuForTextRange:range(input, 4, 5) suggestedActions:@[]];
        };

        touch();
        XCTAssertNil(menu());

        touch();
        close();
        UIMenu *empty = menu();
        XCTAssertNotNil(empty);
        XCTAssertEqual(empty.children.count, 0);
        XCTAssertNil(menu());

        touch();
        close();
        touch();
        XCTAssertNil(menu());

        touch();
        close();
        view.selectedRange = NSMakeRange(10, 5);
        XCTAssertNil(menu());

        // Holding another word: the menu closes only when the finger lifts.
        touch();
        input.selectedTextRange = range(input, 4, 5);
        close();
        XCTAssertNil(menu());

        // A handle dragged away and back.
        touch();
        close();
        ATRSelectionAutoscroller *autoscroller = [[ATRSelectionAutoscroller alloc] initWithView:input
                                                                                    recognizers:@[]];
        [static_cast<id<ATRSelectionAutoscrollerDelegate>>(input) autoscroller:autoscroller
                                                           dragDidMoveToPoint:CGPointMake(60, 10)];
        XCTAssertNil(menu());
    }
}

#pragma mark - Transitions

- (void)testAHandleNearAnEdgeWaitsForTheFingerAndTheSystem {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    ATRTextSelectionView *selectionView = view.selectionView;
    view.selectedRange = NSMakeRange(4, 5);
    auto delegate = (id<ATRSelectionAutoscrollerDelegate>)selectionView;
    ATRSelectionAutoscroller *autoscroller = [[ATRSelectionAutoscroller alloc] initWithView:selectionView
                                                                                recognizers:@[]];
    CGPoint handle = CGPointMake(
        CGRectGetMidX([selectionView caretRectForPosition:position(selectionView, 9)]),
        CGRectGetMidY([selectionView caretRectForPosition:position(selectionView, 9)])
    );
    [selectionView hitTest:handle withEvent:[[TouchEvent alloc] init]];

    XCTAssertTrue([delegate autoscrollerShouldBegin:autoscroller]);
    [selectionView closestPositionToPoint:handle];
    [delegate autoscroller:autoscroller dragDidMoveToPoint:handle];
    XCTAssertFalse([delegate autoscrollerCanScroll:autoscroller]);

    [delegate autoscroller:autoscroller dragDidMoveToPoint:CGPointMake(handle.x + 20, handle.y)];
    XCTAssertFalse([delegate autoscrollerCanScroll:autoscroller]);

    [selectionView closestPositionToPoint:CGPointMake(handle.x + 20, handle.y)];
    XCTAssertTrue([delegate autoscrollerCanScroll:autoscroller]);

    [delegate autoscroller:autoscroller dragDidMoveToPoint:handle];
    XCTAssertTrue([delegate autoscrollerCanScroll:autoscroller]);
}

// Drags one handle of a short selection to an edge of a scroll view, in the
// order the system calls, holds it there, and lifts the finger.
- (void)checkHoldingTheHandleOfTheStart:(BOOL)dragsStart {
    NSMutableString *text = [NSMutableString string];

    for (NSUInteger line = 0; line < 100; ++line) {
        [text appendString:line > 0 ? @"\nSome words on a line" : @"Some words on a line"];
    }

    ATRTextDisplayView *view = makeView(makeDocument(text));
    CGFloat height = [view layoutFittingWidth:320].size.height;
    view.frame = CGRectMake(0, 0, 320, height);
    UIScrollView *scrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, 320, 300)];
    scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scrollView.contentSize = CGSizeMake(320, height);
    scrollView.contentOffset = CGPointMake(0, 800);
    [scrollView addSubview:view];
    _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 600)];
    [_window addSubview:scrollView];
    _window.hidden = NO;
    [view layoutIfNeeded];

    ATRTextSelectionView *input = view.selectionView;
    ATRSelectionAutoscroller *autoscroller = [input valueForKey:@"autoscroller"];
    NSUInteger start = offset(input, [input closestPositionToPoint:CGPointMake(60, 950)]);
    NSUInteger end = start + 5;
    view.selectedRange = NSMakeRange(start, 5);
    CGRect startCaret = [input caretRectForPosition:position(input, start)];
    CGRect endCaret = [input caretRectForPosition:position(input, end)];
    CGRect caret = dragsStart ? startCaret : endCaret;
    CGPoint touch = CGPointMake(CGRectGetMidX(caret), CGRectGetMidY(caret));

    [input hitTest:touch withEvent:[[TouchEvent alloc] init]];
    [input closestPositionToPoint:CGPointMake(CGRectGetMidX(startCaret), CGRectGetMidY(startCaret))];
    [input closestPositionToPoint:CGPointMake(CGRectGetMidX(endCaret), CGRectGetMidY(endCaret))];
    [autoscroller beginDragAtPoint:touch];

    CGFloat edge = dragsStart ? 810 : 1090;
    CGPoint finger = CGPointMake(touch.x, edge);
    [autoscroller continueDragAtPoint:finger];
    [input closestPositionToPoint:finger];
    [autoscroller continueDragAtPoint:finger];

    for (NSUInteger step = 0; step < 10; ++step) {
        [autoscroller advanceBy:0.05];
    }

    CGFloat scrolled = scrollView.contentOffset.y - 800;
    XCTAssertGreaterThan(dragsStart ? -scrolled : scrolled, 50);

    // The system still has the place in the text where the finger was.
    CGPoint now = CGPointMake(touch.x, edge + scrolled);
    NSUInteger expected = [view.textLayout closestPositionToPoint:now].offset;
    XCTAssertEqual(offset(input, [input closestPositionToPoint:finger]), (NSInteger)expected);

    NSUInteger stale = [view.textLayout closestPositionToPoint:finger].offset;
    input.selectedTextRange = dragsStart ? range(input, stale, end - stale) : range(input, start, stale - start);
    [autoscroller endDrag];

    if (dragsStart) {
        AssertRange(view.selectedRange, expected, end - expected);
    } else {
        AssertRange(view.selectedRange, start, expected - start);
    }

    // The next drag starts anew.
    XCTAssertEqual(offset(input, [input closestPositionToPoint:finger]), (NSInteger)stale);
}

- (void)testHoldingTheStartHandleAtAnEdgeKeepsTheEnd {
    [self checkHoldingTheHandleOfTheStart:YES];
}

- (void)testHoldingTheEndHandleAtAnEdgeKeepsTheStart {
    [self checkHoldingTheHandleOfTheStart:NO];
}

- (void)testTheSelectionIsNotShownWhileSuspended {
    ATRTextDisplayView *view = makeView(makeDocument(kLongText));
    ATRTextSelectionView *input = view.selectionView;
    view.selectedRange = NSMakeRange(4, 5);
    input.suspended = YES;

    XCTAssertEqual(input.alpha, 0);
    XCTAssertNotEqual([view hitTest:CGPointMake(10, 10) withEvent:nil], input);
    XCTAssertFalse([input showEditMenu]);
    AssertRange(view.selectedRange, 4, 5);
    input.suspended = NO;
    XCTAssertEqual(input.alpha, 1);
    XCTAssertEqual([view hitTest:CGPointMake(10, 10) withEvent:nil], input);
}

@end

#endif
