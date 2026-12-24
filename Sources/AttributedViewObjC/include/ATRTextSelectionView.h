// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextLayout.h"
#import "ATRTypes.h"

#if !TARGET_OS_OSX

@class ATRTextSelectionView;

@protocol ATRTextSelectionViewDelegate <NSObject>
// Once per change of `selectedRange`, whoever made it.
- (void)selectionViewDidChangeSelection:(nonnull ATRTextSelectionView *)selectionView;
// Nil shows the system's menu.
- (nullable UIMenu *)selectionView:(nonnull ATRTextSelectionView *)selectionView
                  editMenuForRange:(NSRange)range
                  suggestedActions:(nonnull NSArray<UIMenuElement *> *)suggestedActions;
@end

// Read-only text input over a layout, for UITextInteraction: the system
// recognizes the gestures and draws the highlight, handles, and menu inside
// this view. The interaction only accepts touches that hit this very view, so
// it lies above the drawn text and below the hit views of interactive text.
@interface ATRTextSelectionView : UIView <UITextInput>

@property (nonatomic, weak, nullable) id<ATRTextSelectionViewDelegate> selectionDelegate;

// A layout of the same characters keeps the selection, cut to what is still
// visible. Nil only while the view has no layout for its text yet.
@property (nonatomic, strong, nullable) ATRTextLayout *layout;

// {NSNotFound, 0} without a selection. Setting it widens the range as in
// -[ATRTextLayout selectableRangeForRange:]; without a layout the range waits
// for one. An empty range clears the selection.
@property (nonatomic) NSRange selectedRange;

// For a change of the text: also ends a gesture in progress and drops the
// layout.
- (void)removeSelectionAndLayout;

// While suspended, for example during a transition, the selection is kept but
// not shown, and none can start.
@property (nonatomic, getter=isSuspended) BOOL suspended;

// When set, only rects near the visible part are given to the system, and
// updateVisibleRegion must be called as that changes. Needs iOS 17; before
// that every rect is given.
@property (nonatomic) BOOL limitsRectsToVisibleRegion;
- (void)updateVisibleRegion;

// Whether a touch at `point` is meant for a selection handle, which reaches
// past the text and over interactive text.
- (BOOL)isHandleAtPoint:(CGPoint)point;

// Presents the menu for the selection; NO without one or outside a window.
- (BOOL)showEditMenu;
- (void)hideEditMenu;

// Scrolls the enclosing scroll view just far enough, or to the start of a
// range that is taller than what it shows.
- (void)scrollRangeToVisible:(NSRange)range animated:(BOOL)animated;

@end

#endif
