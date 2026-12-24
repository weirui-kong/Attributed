// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#import "ATRSelectionAutoscroller.h"

#if !TARGET_OS_OSX

// Records what the autoscroller reports.
@interface AutoscrollerRecorder : NSObject <ATRSelectionAutoscrollerDelegate>
@property (nonatomic) BOOL dragsHandle;
@property (nonatomic) BOOL canScroll;
@property (nonatomic) NSUInteger moves;
@property (nonatomic) NSUInteger ends;
@property (nonatomic) NSUInteger scrolls;
@property (nonatomic) CGPoint point;
@end

@implementation AutoscrollerRecorder

- (BOOL)autoscrollerShouldBegin:(ATRSelectionAutoscroller *)autoscroller {
    return self.dragsHandle;
}

- (void)autoscroller:(ATRSelectionAutoscroller *)autoscroller dragDidMoveToPoint:(CGPoint)point {
    self.moves += 1;
    self.point = point;
}

- (BOOL)autoscrollerCanScroll:(ATRSelectionAutoscroller *)autoscroller {
    return self.canScroll;
}

- (void)autoscrollerDragDidEnd:(ATRSelectionAutoscroller *)autoscroller {
    self.ends += 1;
}

- (void)autoscroller:(ATRSelectionAutoscroller *)autoscroller didScrollUnderPoint:(CGPoint)point {
    self.scrolls += 1;
    self.point = point;
}

@end

@interface SelectionAutoscrollerTests : XCTestCase
@end

@implementation SelectionAutoscrollerTests {
    UIWindow *_window;
    UIScrollView *_scrollView;
    UIView *_view;
    AutoscrollerRecorder *_recorder;
    ATRSelectionAutoscroller *_autoscroller;
}

- (void)setUp {
    [super setUp];
    _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 300, 400)];
    _scrollView = [[UIScrollView alloc] initWithFrame:_window.bounds];
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scrollView.contentSize = CGSizeMake(300, 2000);
    _view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 2000)];
    [_scrollView addSubview:_view];
    [_window addSubview:_scrollView];
    _window.hidden = NO;
    _recorder = [[AutoscrollerRecorder alloc] init];
    _recorder.dragsHandle = YES;
    _recorder.canScroll = YES;
    _autoscroller = [[ATRSelectionAutoscroller alloc] initWithView:_view recognizers:@[]];
    _autoscroller.delegate = _recorder;
}

- (void)tearDown {
    [_autoscroller endDrag];
    _window.hidden = YES;
    [super tearDown];
}

- (void)testWaitsUntilTheDelegateAllowsScrolling {
    _recorder.canScroll = NO;
    [_autoscroller beginDragAtPoint:CGPointMake(50, 390)];
    [_autoscroller advanceBy:0.1];

    XCTAssertEqual(_scrollView.contentOffset.y, 0);
    XCTAssertEqual(_recorder.scrolls, 0);
    XCTAssertTrue(_autoscroller.isScrolling);

    _recorder.canScroll = YES;
    [_autoscroller advanceBy:0.1];

    XCTAssertGreaterThan(_scrollView.contentOffset.y, 0);
    XCTAssertEqual(_recorder.scrolls, 1);
}

- (void)testHoldingNearTheBottomEdgeScrollsUnderTheFinger {
    [_autoscroller beginDragAtPoint:CGPointMake(50, 290)];
    XCTAssertFalse(_autoscroller.isScrolling);
    [_autoscroller continueDragAtPoint:CGPointMake(50, 390)];
    XCTAssertTrue(_autoscroller.isScrolling);
    CGFloat previous = 0;

    for (int step = 0; step < 30; ++step) {
        [_autoscroller advanceBy:1.0 / 60];
        XCTAssertGreaterThan(_scrollView.contentOffset.y, previous);
        previous = _scrollView.contentOffset.y;
        XCTAssertEqualWithAccuracy(_recorder.point.y, 390 + previous, 0.01);
    }

    XCTAssertEqual(_recorder.moves, 2u);
    XCTAssertEqual(_recorder.scrolls, 30u);
    [_autoscroller continueDragAtPoint:CGPointMake(50, 200 + previous)];
    XCTAssertFalse(_autoscroller.isScrolling);
    [_autoscroller endDrag];
    [_autoscroller endDrag];
    XCTAssertEqual(_recorder.ends, 1u);
}

- (void)testHoldingNearTheTopEdgeScrollsToTheStart {
    _scrollView.contentOffset = CGPointMake(0, 1000);
    [_autoscroller beginDragAtPoint:CGPointMake(50, 1090)];
    [_autoscroller continueDragAtPoint:CGPointMake(50, 1005)];

    for (int step = 0; step < 600; ++step) {
        [_autoscroller advanceBy:1.0 / 60];
    }

    XCTAssertEqual(_scrollView.contentOffset.y, 0);
    XCTAssertEqualWithAccuracy(_recorder.point.y, 5, 0.01);
}

- (void)testItStopsAtTheEndOfTheContent {
    [_autoscroller beginDragAtPoint:CGPointMake(50, 399)];
    [_autoscroller advanceBy:100];
    XCTAssertEqual(_scrollView.contentOffset.y, 1600);
    [_autoscroller advanceBy:100];
    XCTAssertEqual(_scrollView.contentOffset.y, 1600);
    XCTAssertEqual(_recorder.scrolls, 1u);
}

- (void)testCloserToTheEdgeIsFaster {
    [_autoscroller beginDragAtPoint:CGPointMake(50, 360)];
    [_autoscroller advanceBy:0.1];
    CGFloat slow = _scrollView.contentOffset.y;
    [_autoscroller continueDragAtPoint:CGPointMake(50, 398 + slow)];
    [_autoscroller advanceBy:0.1];
    XCTAssertGreaterThan(_scrollView.contentOffset.y - slow, slow * 2);
}

- (void)testOnlyADragOfAHandleScrolls {
    _recorder.dragsHandle = NO;
    [_autoscroller beginDragAtPoint:CGPointMake(50, 390)];
    [_autoscroller continueDragAtPoint:CGPointMake(50, 395)];
    XCTAssertFalse(_autoscroller.isScrolling);
    [_autoscroller advanceBy:1];
    [_autoscroller endDrag];
    XCTAssertEqual(_scrollView.contentOffset.y, 0);
    XCTAssertEqual(_recorder.moves + _recorder.scrolls + _recorder.ends, 0u);
}

- (void)testNothingToScrollNeverScrolls {
    _scrollView.contentSize = CGSizeMake(300, 400);
    [_autoscroller beginDragAtPoint:CGPointMake(50, 390)];
    XCTAssertFalse(_autoscroller.isScrolling);
    XCTAssertNil([ATRSelectionAutoscroller scrollViewEnclosing:_view]);
}

- (void)testVisibleRegionIsLimitedByEveryScrollView {
    UIScrollView *outer = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 100, 300, 200)];
    [_window addSubview:outer];
    [outer addSubview:_scrollView];
    _scrollView.contentOffset = CGPointMake(0, 500);
    CGRect region = [ATRSelectionAutoscroller visibleRegionOfView:_view];
    XCTAssertTrue(CGRectEqualToRect(region, CGRectMake(0, 500, 300, 200)), @"%@", NSStringFromCGRect(region));
    [outer removeFromSuperview];
    XCTAssertTrue(CGRectIsNull([ATRSelectionAutoscroller visibleRegionOfView:_view]));
}

@end

#endif
