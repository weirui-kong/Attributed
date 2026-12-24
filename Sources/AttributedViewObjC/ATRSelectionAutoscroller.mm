// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRSelectionAutoscroller.h"

#include <algorithm>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

#if !TARGET_OS_OSX

namespace {

// Distance from the visible edge where scrolling starts, and points per
// second at its inner side and at the edge.
constexpr CGFloat kEdge = 44;
constexpr CGFloat kSlowest = 60;
constexpr CGFloat kFastest = 900;

} // namespace

@implementation ATRSelectionAutoscroller {
    __weak UIView *_view;
    __weak UIGestureRecognizer *_dragging;
    CADisplayLink *_displayLink;
    BOOL _dragsHandle;
    // In window coordinates, where a finger at rest stays put.
    CGPoint _windowPoint;
}

- (instancetype)initWithView:(UIView *)view recognizers:(NSArray<UIGestureRecognizer *> *)recognizers {
    self = [super init];

    if (self) {
        _view = view;

        for (UIGestureRecognizer *recognizer in recognizers) {
            [recognizer addTarget:self action:@selector(recognizerDidChange:)];
        }
    }

    return self;
}

- (void)dealloc {
    [_displayLink invalidate];
}

- (void)recognizerDidChange:(UIGestureRecognizer *)recognizer {
    CGPoint point = [recognizer locationInView:_view];

    switch (recognizer.state) {
    case UIGestureRecognizerStateBegan:
        _dragging = recognizer;
        [self beginDragAtPoint:point];
        break;
    case UIGestureRecognizerStateChanged:
        if (recognizer == _dragging) {
            [self continueDragAtPoint:point];
        }
        break;
    default:
        if (recognizer == _dragging) {
            [self endDrag];
        }
        break;
    }
}

- (void)beginDragAtPoint:(CGPoint)point {
    [self endDrag];
    _dragsHandle = [_delegate autoscrollerShouldBegin:self];
    [self continueDragAtPoint:point];
}

- (void)continueDragAtPoint:(CGPoint)point {
    if (!_dragsHandle || !_view.window) {
        return;
    }

    _windowPoint = [_view convertPoint:point toView:nil];
    [_delegate autoscroller:self dragDidMoveToPoint:point];

    if ([self velocity] == 0) {
        [self stop];
    } else if (!_displayLink) {
        _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(displayLinkDidFire:)];
        [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

- (void)endDrag {
    [self stop];

    if (_dragsHandle) {
        _dragsHandle = NO;
        [_delegate autoscrollerDragDidEnd:self];
    }
}

- (void)stop {
    [_displayLink invalidate];
    _displayLink = nil;
}

- (CGPoint)dragPoint {
    UIView *view = _view;
    return _dragging ? [_dragging locationInView:view] : [view convertPoint:_windowPoint fromView:nil];
}

- (BOOL)isScrolling {
    return _displayLink != nil;
}

- (void)displayLinkDidFire:(CADisplayLink *)displayLink {
    [self advanceBy:displayLink.targetTimestamp - displayLink.timestamp];
}

// Points per second; negative scrolls towards the start.
- (CGFloat)velocity {
    UIScrollView *scrollView = _view ? [ATRSelectionAutoscroller scrollViewEnclosing:_view] : nil;

    if (!scrollView.window) {
        return 0;
    }

    CGRect frame = UIEdgeInsetsInsetRect(scrollView.bounds, scrollView.adjustedContentInset);
    frame = CGRectIntersection([scrollView convertRect:frame toView:nil], scrollView.window.bounds);

    if (CGRectIsNull(frame)) {
        return 0;
    }

    auto speed = [](CGFloat depth) {
        CGFloat fraction = std::clamp<CGFloat>(depth / kEdge, 0, 1);
        return kSlowest + (kFastest - kSlowest) * fraction * fraction;
    };
    CGFloat above = CGRectGetMinY(frame) + kEdge - _windowPoint.y;
    CGFloat below = _windowPoint.y - (CGRectGetMaxY(frame) - kEdge);

    if (above > 0) {
        return -speed(above);
    }

    return below > 0 ? speed(below) : 0;
}

- (void)advanceBy:(CFTimeInterval)duration {
    UIView *view = _view;
    UIScrollView *scrollView = view ? [ATRSelectionAutoscroller scrollViewEnclosing:view] : nil;
    CGFloat velocity = [self velocity];

    if (!_dragsHandle || !scrollView || velocity == 0) {
        [self stop];
        return;
    }

    if (![_delegate autoscrollerCanScroll:self]) {
        return;
    }

    UIEdgeInsets inset = scrollView.adjustedContentInset;
    CGFloat lowest = -inset.top;
    CGFloat highest = std::max(
        lowest,
        scrollView.contentSize.height + inset.bottom - CGRectGetHeight(scrollView.bounds)
    );
    CGPoint offset = scrollView.contentOffset;
    CGFloat target = std::clamp<CGFloat>(offset.y + velocity * duration, lowest, highest);

    if (target != offset.y) {
        scrollView.contentOffset = CGPointMake(offset.x, target);
        [_delegate autoscroller:self didScrollUnderPoint:[view convertPoint:_windowPoint fromView:nil]];
    }
}

+ (UIScrollView *)scrollViewEnclosing:(UIView *)view {
    for (UIView *ancestor = view.superview; ancestor; ancestor = ancestor.superview) {
        if (![ancestor isKindOfClass:UIScrollView.class]) {
            continue;
        }

        UIScrollView *scrollView = (UIScrollView *)ancestor;
        UIEdgeInsets inset = scrollView.adjustedContentInset;

        if (scrollView.scrollEnabled
            && scrollView.contentSize.height + inset.top + inset.bottom > CGRectGetHeight(scrollView.bounds)) {
            return scrollView;
        }
    }

    return nil;
}

+ (CGRect)visibleRegionOfView:(UIView *)view {
    if (!view.window) {
        return CGRectNull;
    }

    CGRect region = CGRectIntersection(view.bounds, [view convertRect:view.window.bounds fromView:nil]);

    for (UIView *ancestor = view.superview; ancestor && !CGRectIsNull(region); ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:UIScrollView.class]) {
            region = CGRectIntersection(region, [view convertRect:ancestor.bounds fromView:ancestor]);
        }
    }

    return region;
}

@end

#endif
