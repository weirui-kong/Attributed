// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTypes.h"

#if !TARGET_OS_OSX

@class ATRSelectionAutoscroller;

@protocol ATRSelectionAutoscrollerDelegate <NSObject>
// Whether the drag that just began moves a selection handle.
- (BOOL)autoscrollerShouldBegin:(nonnull ATRSelectionAutoscroller *)autoscroller;
// The finger moved on the screen.
- (void)autoscroller:(nonnull ATRSelectionAutoscroller *)autoscroller dragDidMoveToPoint:(CGPoint)point;
// Asked before each step, while the finger is near an edge.
- (BOOL)autoscrollerCanScroll:(nonnull ATRSelectionAutoscroller *)autoscroller;
- (void)autoscrollerDragDidEnd:(nonnull ATRSelectionAutoscroller *)autoscroller;
// The text moved under a finger at rest, which is now at `point`.
- (void)autoscroller:(nonnull ATRSelectionAutoscroller *)autoscroller didScrollUnderPoint:(CGPoint)point;
@end

// Scrolls the enclosing scroll view while a selection handle is held near its
// top or bottom edge, which the system does not do for custom text input.
// Points are in the view's coordinates.
@interface ATRSelectionAutoscroller : NSObject

@property (nonatomic, weak, nullable) id<ATRSelectionAutoscrollerDelegate> delegate;
@property (nonatomic, readonly, getter=isScrolling) BOOL scrolling;
// Where the finger of the current drag is now.
@property (nonatomic, readonly) CGPoint dragPoint;

- (nonnull instancetype)initWithView:(nonnull UIView *)view
                         recognizers:(nonnull NSArray<UIGestureRecognizer *> *)recognizers NS_DESIGNATED_INITIALIZER;
- (nonnull instancetype)init NS_UNAVAILABLE;

// Called by the recognizers.
- (void)beginDragAtPoint:(CGPoint)point;
- (void)continueDragAtPoint:(CGPoint)point;
- (void)endDrag;
// Scrolls for `duration` seconds of time passed.
- (void)advanceBy:(CFTimeInterval)duration;

// The nearest one that can scroll vertically.
+ (nullable UIScrollView *)scrollViewEnclosing:(nonnull UIView *)view;
// The part of the view inside its window and every scroll view around it;
// null outside a window or when nothing is visible.
+ (CGRect)visibleRegionOfView:(nonnull UIView *)view;

@end

#endif
