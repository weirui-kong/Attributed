// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRDocument.h"
#import "ATRFont.h"
#import "ATRGestures.h"
#import "ATRHitView.h"
#import "ATRTextLayout.h"
#import "ATRTextSelectionView.h"
#import "ATRTextTransition.h"
#import "ATRTypes.h"

// The display surface behind the public Swift text view. It lays out its
// document for its own width, draws into layer bitmaps (optionally off the
// main thread), splits drawing into tiles when viewport rendering is on, and
// manages the hit views that recognize gestures on interactive text.
@interface ATRTextDisplayView : ATRPlatformView

@property (nonatomic, strong, nullable) ATRDocument *document;
// Sets the document with a layout made ahead of time, for example on a
// background queue. The layout is used whenever it matches the view's width
// and settings; otherwise the view lays out again. A layout of another
// document is ignored.
- (void)setDocument:(nullable ATRDocument *)document layout:(nullable ATRTextLayout *)layout;
// Replaces the document with a transition. `resolve` gets the effect running
// now, if any, and returns the one to run: the same object to carry on from
// where it is, or a new one. The effect gets the new content at the next
// layout pass, when the bounds it is laid out for are known, and again on
// every relayout while it runs. Outside a window, with viewport rendering,
// with empty bounds, or when the effect cannot begin, the document is simply
// replaced. A plain document assignment while a transition runs shows the
// new document at once. `completion` is called once on the main thread with
// how this call ended, unless the view goes away first.
- (void)setDocument:(nullable ATRDocument *)document
             layout:(nullable ATRTextLayout *)layout
         transition:(id<ATRTextTransitionEffect> _Nonnull (^_Nonnull)(id<ATRTextTransitionEffect> _Nullable running))resolve
         completion:(nullable void (^)(ATRTextTransitionOutcome outcome))completion;
// Shows `to`'s content with styles between `from`'s and `to`'s at
// `progress`, set by the caller, for example from a scroll position, and
// cheap enough to call on every frame. At 0 and 1 the ends are shown as
// themselves. The fonts follow the view's environment. Returns NO when the
// two cannot be interpolated; the end nearer to `progress` is shown then.
// Setting a document in any other way ends it, as it ends a transition.
- (BOOL)setDocumentInterpolatingFrom:(nonnull ATRDocument *)from
                                  to:(nonnull ATRDocument *)to
                            progress:(double)progress;
// The effect showing the content in place of the view's own drawing.
@property (nonatomic, readonly, nullable) id<ATRTextTransitionEffect> transitionEffect;
// Zero means unlimited.
@property (nonatomic) NSUInteger maximumNumberOfLines;
// Nil uses U+2026.
@property (nonatomic, copy, nullable) NSString *truncationToken;
@property (nonatomic) ATRLineHeightMode lineHeightMode;
// The content size category and legibility weight of the view's traits on
// iOS, the default on macOS. A change lays the text out again; a layout
// made ahead of time is used only for the same environment.
@property (nonatomic, readonly) ATRTextEnvironment textEnvironment;

// Off by default. When on, drawing is split into horizontal tiles of
// `tileHeight` points, and only tiles near the visible part of the first
// enclosing scroll view are kept; the view observes that scroll view's
// position while it is in a window. Hit views follow the same region and
// are reused as interactive text scrolls in and out.
@property (nonatomic, getter=isViewportRenderingEnabled) BOOL viewportRenderingEnabled;
// 256 by default.
@property (nonatomic) CGFloat tileHeight;
// Off by default: color glyphs such as emoji keep their own colors.
@property (nonatomic) BOOL appliesGradientToColorGlyphs;
// Off by default. When on, bitmaps are drawn on a background queue and
// installed on the main thread. A tile that scrolls into view stays blank
// until its bitmap is ready, so fast scrolling can briefly show blank areas.
@property (nonatomic) BOOL rendersAsynchronously;

// Interactive text gets one ATRHitView per interaction set; the hit views
// host the gesture recognizers and this view manages them. Defaults to
// +[ATRGestureRecognizerRegistry defaultRegistry] and ATRDefaultGesturePolicy;
// replacing either rebuilds the hit views.
@property (nonatomic, strong, nonnull) ATRGestureRecognizerRegistry *gestureRegistry;
@property (nonatomic, strong, nonnull) id<ATRGesturePolicy> gesturePolicy;

// Receives the ID of an interaction whose gesture was recognized, and where,
// in this view's coordinates.
@property (nonatomic, copy, nullable) void (^interactionHandler)(uint32_t interaction, CGPoint location);
// Called after the measured size changes, for example so an enclosing view
// can invalidate its intrinsic content size.
@property (nonatomic, copy, nullable) void (^contentSizeDidChangeHandler)(void);

// The layout for the current width, or nil before the first layout pass.
@property (nonatomic, readonly, nullable) ATRTextLayout *textLayout;

// Installs an attachment's image. An adaptive AsyncImage relays out with the
// image's size; other attachments only redraw. Nil removes the image.
- (void)setImage:(nullable ATRPlatformImage *)image forAttachment:(uint32_t)attachment;

#if !TARGET_OS_OSX
// Off by default. When on, a selection view lies between the drawn text and
// the hit views; turning it off removes the view and the selection.
@property (nonatomic, getter=isSelectable) BOOL selectable;
// {NSNotFound, 0} without a selection; ignored while not selectable. See
// ATRTextSelectionView. New text clears it unless the characters are equal.
@property (nonatomic) NSRange selectedRange;
@property (nonatomic, readonly, nullable) ATRTextSelectionView *selectionView;
@property (nonatomic, copy, nullable) void (^selectionDidChangeHandler)(void);
// Returns the menu for a selection, or nil for the system's. iOS 16+.
@property (nonatomic, copy, nullable) UIMenu *_Nullable (^editMenuHandler)
    (NSRange range, NSArray<UIMenuElement *> *_Nonnull suggestedActions);
// Whether a touch there is for a selection handle, which can reach out of
// the bounds.
- (BOOL)isSelectionHandleAtPoint:(CGPoint)point;
#endif

// The rounded-up layout size for `width`.
- (CGSize)sizeThatFitsWidth:(CGFloat)width;

// The layout for `width`: one already at hand, or a new one kept for the next
// layout pass at that width. Nil without a document or a positive width.
- (nullable ATRTextLayout *)layoutFittingWidth:(CGFloat)width;

// Diagnostics.
@property (nonatomic, readonly, nonnull) NSIndexSet *renderedTileIndexes;
// The visible hit views, and the hidden ones waiting for reuse.
@property (nonatomic, readonly, nonnull) NSArray<ATRHitView *> *hitViews;
@property (nonatomic, readonly) NSUInteger reusableHitViewCount;
@property (nonatomic, readonly, nullable) ATRPlatformView *observedScrollView;

@end
