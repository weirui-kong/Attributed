// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextDisplayView.h"

#import "ATRGlyphSnapshot.h"
#import "ATRHitViewManager.h"
#import "ATRRenderSnapshot.h"
#import "ATRScrollObserver.h"
#import "ATRTextSelectionView.h"
#import "ATRTileController.h"

#include <cmath>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

namespace {

constexpr CGFloat kDefaultTileHeight = 256;

// Returns a +1 image with orientation applied, or NULL.
CGImageRef copyCGImage(ATRPlatformImage *image) CF_RETURNS_RETAINED {
#if TARGET_OS_OSX
    CGImageRef result = [image CGImageForProposedRect:nullptr context:nil hints:nil];
    return result ? CGImageRetain(result) : nullptr;
#else
    if (image.imageOrientation == UIImageOrientationUp && image.CGImage) {
        return CGImageRetain(image.CGImage);
    }

    // CGImages carry no orientation; bake it in.
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = image.scale;
    // CGImage is owned by the UIImage; keep the owner alive until retained.
    __attribute__((objc_precise_lifetime)) UIImage *upright =
        [[[UIGraphicsImageRenderer alloc] initWithSize:image.size format:format]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [image drawInRect:CGRectMake(0, 0, image.size.width, image.size.height)];
        }];
    return upright.CGImage ? CGImageRetain(upright.CGImage) : nullptr;
#endif
}

NSString *const kDefaultTruncationToken = @"\u2026";

CGSize ceilSize(CGSize size) {
    return CGSizeMake(std::ceil(size.width), std::ceil(size.height));
}

} // namespace

@interface ATRTextDisplayView () <ATRHitViewDelegate>
@end

#if !TARGET_OS_OSX
@interface ATRTextDisplayView () <ATRTextSelectionViewDelegate>
@end
#endif

// Assembles the pieces of a text view: layout for the current width, a
// render snapshot, the tile controller that draws it, the scroll observer
// that drives tiling, and the hit view manager for gestures.
@implementation ATRTextDisplayView {
    ATRTextEnvironment _textEnvironment;
    ATRTextLayout *_textLayout;
    ATRTextLayout *_measureLayout;
    // Supplied with the document; kept only until it is installed or an
    // input changes, so a large stale layout is never held.
    ATRTextLayout *_preparedLayout;
    BOOL _layoutValid;
    CGSize _reportedSize;
    // Loaded sizes of adaptive AsyncImages, keyed by attachment ID.
    NSMutableDictionary<NSNumber *, NSValue *> *_contentSizes;
    NSMutableDictionary<NSNumber *, id> *_images;
    ATRRenderSnapshot *_snapshot;
    ATRTileController *_tiles;
    ATRScrollObserver *_scrollObserver;
    ATRHitViewManager *_hitViews;
    BOOL _transitionPending;
    // Set when the content changed since the effect last got a snapshot.
    BOOL _transitionContentStale;
    // The handler of the call the running effect is heading for.
    void (^_transitionCompletion)(ATRTextTransitionOutcome);
    // Bumped when the running transition gets new text or ends, so a finish
    // waiting for bitmaps can tell whether it still applies.
    uint64_t _transitionGeneration;
    // The two ends shown at `_interpolationProgress`, until another document
    // is set. The shown document is made for the progress and environment.
    ATRDocument *_interpolationFrom;
    ATRDocument *_interpolationTo;
    double _interpolationProgress;
    // Whether the ends share their attachments, so images and their sizes
    // carry over from one progress to the next.
    BOOL _interpolationKeepsAttachments;
}

#pragma mark - Lifecycle

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];

    if (self) {
        [self commonInit];
    }

    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [super initWithCoder:coder];

    if (self) {
        [self commonInit];
    }

    return self;
}

- (void)commonInit {
#if TARGET_OS_OSX
    self.wantsLayer = YES;
    self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
#else
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
#endif

    _textEnvironment = [self environmentFromTraits];
    _images = [NSMutableDictionary dictionary];
    _contentSizes = [NSMutableDictionary dictionary];
    _tiles = [[ATRTileController alloc] initWithHostLayer:self.layer];
    _hitViews = [[ATRHitViewManager alloc] initWithContainerView:self];
    _hitViews.delegate = self;

    __weak ATRTextDisplayView *weakSelf = self;
    _scrollObserver = [[ATRScrollObserver alloc] initWithChangeHandler:^{
        [weakSelf updateRendering];
    }];
}

#pragma mark - Configuration

- (void)setDocument:(ATRDocument *)document {
    [self setDocument:document layout:nil];
}

- (void)setDocument:(ATRDocument *)document layout:(ATRTextLayout *)layout {
    if (!_transitionPending) {
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
    }

    [self replaceDocument:document layout:layout];
}

- (BOOL)setDocumentInterpolatingFrom:(ATRDocument *)from to:(ATRDocument *)to progress:(double)progress {
    if (!_transitionPending) {
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
    }

    BOOL samePair = from == _interpolationFrom && to == _interpolationTo;

    if (!samePair) {
        _interpolationFrom = from;
        _interpolationTo = to;
        // Attachments stay in the same places whenever styles can be
        // interpolated at all.
        _interpolationKeepsAttachments = [ATRTextLayout canInterpolateFromDocument:from
                                                                        toDocument:to
                                                                       environment:_textEnvironment];
    }

    _interpolationProgress = progress;
    return [self showInterpolationKeepingAttachments:samePair && _interpolationKeepsAttachments];
}

- (BOOL)showInterpolationKeepingAttachments:(BOOL)keepsAttachments {
    double progress = _interpolationProgress;
    ATRDocument *document = nil;

    // The ends are shown as themselves, so they match their own layouts
    // exactly.
    if (progress == 0) {
        document = _interpolationFrom;
    } else if (progress == 1) {
        document = _interpolationTo;
    } else {
        document = [ATRDocument documentInterpolatingFrom:_interpolationFrom
                                                       to:_interpolationTo
                                                 progress:progress
                                              environment:_textEnvironment];
    }

    BOOL interpolated = document != nil;

    if (!document) {
        document = progress < 0.5 ? _interpolationFrom : _interpolationTo;
    }

    [self replaceDocument:document layout:nil keepingAttachments:keepsAttachments];
    return interpolated;
}

- (void)replaceDocument:(ATRDocument *)document layout:(ATRTextLayout *)layout {
    _interpolationFrom = nil;
    _interpolationTo = nil;
    [self replaceDocument:document layout:layout keepingAttachments:NO];
}

- (void)replaceDocument:(ATRDocument *)document
                 layout:(ATRTextLayout *)layout
     keepingAttachments:(BOOL)keepsAttachments {
    ATRTextLayout *prepared = layout.document == document ? layout : nil;

    if (_document == document) {
        if (prepared) {
            _preparedLayout = prepared;
            [self setNeedsLayoutPass];
        }

        return;
    }

#if !TARGET_OS_OSX
    BOOL keepsSelection = _selectionView && _document && document && [document hasSameTextAsDocument:_document];
#endif
    _document = document;

    if (!keepsAttachments) {
        [_hitViews removeAll];
        [_images removeAllObjects];
        [_contentSizes removeAllObjects];
    }

    [self invalidateLayout];
    _preparedLayout = prepared;

#if !TARGET_OS_OSX
    // With the same characters the selection still means the same text.
    if (!keepsSelection) {
        [_selectionView removeSelectionAndLayout];
    }
#endif
}

- (void)setMaximumNumberOfLines:(NSUInteger)maximumNumberOfLines {
    if (_maximumNumberOfLines != maximumNumberOfLines) {
        _maximumNumberOfLines = maximumNumberOfLines;
        [self invalidateLayout];
    }
}

- (void)setTruncationToken:(NSString *)truncationToken {
    // Nil means U+2026, so switching between the two keeps the layout.
    BOOL changed = ![(_truncationToken ?: kDefaultTruncationToken)
        isEqualToString:(truncationToken ?: kDefaultTruncationToken)];
    _truncationToken = [truncationToken copy];

    if (changed) {
        [self invalidateLayout];
    }
}

- (void)setLineHeightMode:(ATRLineHeightMode)lineHeightMode {
    if (_lineHeightMode != lineHeightMode) {
        _lineHeightMode = lineHeightMode;
        [self invalidateLayout];
    }
}

- (void)setViewportRenderingEnabled:(BOOL)viewportRenderingEnabled {
    if (_viewportRenderingEnabled == viewportRenderingEnabled) {
        return;
    }

    _viewportRenderingEnabled = viewportRenderingEnabled;
    [self endTransition:ATRTextTransitionOutcomeInterrupted];
    [_tiles removeAllLayers];
#if !TARGET_OS_OSX
    _selectionView.limitsRectsToVisibleRegion = viewportRenderingEnabled;
#endif
    [self updateScrollViewObservation];
    [self setNeedsLayoutPass];
}

- (CGFloat)tileHeight {
    return _tiles.tileHeight;
}

- (void)setTileHeight:(CGFloat)tileHeight {
    _tiles.tileHeight = tileHeight > 0 ? tileHeight : kDefaultTileHeight;
    [self setNeedsLayoutPass];
}

- (BOOL)rendersAsynchronously {
    return _tiles.rendersAsynchronously;
}

- (void)setRendersAsynchronously:(BOOL)rendersAsynchronously {
    _tiles.rendersAsynchronously = rendersAsynchronously;
}

- (void)setAppliesGradientToColorGlyphs:(BOOL)appliesGradientToColorGlyphs {
    if (_appliesGradientToColorGlyphs != appliesGradientToColorGlyphs) {
        _appliesGradientToColorGlyphs = appliesGradientToColorGlyphs;
        [self invalidateContent];
    }
}

- (ATRGestureRecognizerRegistry *)gestureRegistry {
    return _hitViews.registry;
}

- (void)setGestureRegistry:(ATRGestureRecognizerRegistry *)gestureRegistry {
    _hitViews.registry = gestureRegistry;
    [self rebuildHitViews];
}

- (id<ATRGesturePolicy>)gesturePolicy {
    return _hitViews.policy;
}

- (void)setGesturePolicy:(id<ATRGesturePolicy>)gesturePolicy {
    _hitViews.policy = gesturePolicy;
    [self rebuildHitViews];
}

- (void)setImage:(ATRPlatformImage *)image forAttachment:(uint32_t)attachment {
    if (!_document || attachment >= _document.attachmentCount
        || [_document attachmentDescriptorAtIndex:attachment].kind == ATRAttachmentKindSpacer) {
        return;
    }

    if (CGImageRef cgImage = image ? copyCGImage(image) : nullptr) {
        _images[@(attachment)] = (__bridge_transfer id)cgImage;
    } else {
        [_images removeObjectForKey:@(attachment)];
    }

    ATRAttachmentDescriptor descriptor = [_document attachmentDescriptorAtIndex:attachment];

    if (descriptor.pipeline != ATRImagePipelineAsyncImage || descriptor.sizeKind != ATRAttachmentSizeKindAdaptive) {
        [self invalidateContent];
        return;
    }

    if (image && image.size.width > 0 && image.size.height > 0) {
        CGSize size = image.size;
        _contentSizes[@(attachment)] = [NSValue valueWithBytes:&size objCType:@encode(CGSize)];
    } else {
        [_contentSizes removeObjectForKey:@(attachment)];
    }

    [self invalidateLayout];
}

#pragma mark - Layout

- (ATRTextLayout *)textLayout {
    return _layoutValid ? _textLayout : nil;
}

- (ATRTextContainer)containerForWidth:(CGFloat)width {
    return {
        width,
        INFINITY,
        static_cast<uint32_t>(MIN(_maximumNumberOfLines, (NSUInteger)UINT32_MAX)),
        _lineHeightMode,
    };
}

- (ATRTextEnvironment)environmentFromTraits {
#if TARGET_OS_OSX
    return ATRTextEnvironmentDefault;
#else
    return ATRTextEnvironmentMake(self.traitCollection);
#endif
}

- (ATRTextEnvironment)textEnvironment {
    return _textEnvironment;
}

- (ATRTextLayout *)layoutForWidth:(CGFloat)width {
    // The current layout, even if invalidated, lets an image arriving
    // relayout only its own paragraph.
    return [_document layoutWithContainer:[self containerForWidth:width]
                              environment:_textEnvironment
                          truncationToken:_truncationToken
                   attachmentContentSizes:_contentSizes
                           previousLayout:_textLayout];
}

// Whether `layout` is what layoutForWidth: would produce right now.
- (BOOL)layout:(ATRTextLayout *)layout matchesWidth:(CGFloat)width {
    if (!layout || layout.document != _document) {
        return NO;
    }

    ATRTextContainer expected = [self containerForWidth:width];
    ATRTextContainer container = layout.container;
    NSString *token = layout.truncationToken ?: kDefaultTruncationToken;

    return container.width == expected.width && container.maxHeight == expected.maxHeight
        && container.maximumNumberOfLines == expected.maximumNumberOfLines
        && container.lineHeightMode == expected.lineHeightMode
        && ATRTextEnvironmentEqual(layout.environment, _textEnvironment)
        && [token isEqualToString:_truncationToken ?: kDefaultTruncationToken]
        && [layout.attachmentContentSizes isEqualToDictionary:_contentSizes];
}

// A layout already at hand for `width`, without laying out.
- (ATRTextLayout *)existingLayoutForWidth:(CGFloat)width {
    if (_layoutValid && _textLayout.container.width == width) {
        return _textLayout;
    }

    for (ATRTextLayout *candidate in @[ _preparedLayout ?: NSNull.null, _measureLayout ?: NSNull.null ]) {
        if (candidate != (id)NSNull.null && [self layout:candidate matchesWidth:width]) {
            return candidate;
        }
    }

    return nil;
}

- (CGSize)sizeThatFitsWidth:(CGFloat)width {
    ATRTextLayout *layout = [self layoutFittingWidth:width];
    return layout ? ceilSize(layout.size) : CGSizeZero;
}

- (ATRTextLayout *)layoutFittingWidth:(CGFloat)width {
    if (!_document || !(width > 0)) {
        return nil;
    }

    if (ATRTextLayout *existing = [self existingLayoutForWidth:width]) {
        return existing;
    }

    _measureLayout = [self layoutForWidth:width];
    return _measureLayout;
}

- (CGSize)intrinsicContentSize {
    CGFloat width = self.bounds.size.width;

    if (!_document || width <= 0) {
#if TARGET_OS_OSX
        return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric);
#else
        return CGSizeMake(UIViewNoIntrinsicMetric, UIViewNoIntrinsicMetric);
#endif
    }

    return [self sizeThatFitsWidth:width];
}

- (void)invalidateLayout {
    _layoutValid = NO;
    _measureLayout = nil;
    _preparedLayout = nil;
    [self notifyContentSizeChange];
    [self setNeedsLayoutPass];
}

- (void)invalidateContent {
    _snapshot = nil;
    _transitionContentStale = YES;
    [_tiles invalidateContent];
    [self setNeedsLayoutPass];
}

- (void)notifyContentSizeChange {
    [self invalidateIntrinsicContentSize];

    if (_contentSizeDidChangeHandler) {
        _contentSizeDidChangeHandler();
    }
}

- (void)setNeedsLayoutPass {
#if TARGET_OS_OSX
    self.needsLayout = YES;
#else
    [self setNeedsLayout];
#endif
}

#if TARGET_OS_OSX
- (BOOL)isFlipped {
    return YES;
}

- (void)layout {
    [super layout];
    [self performLayoutPass];
}
#else
- (void)layoutSubviews {
    [super layoutSubviews];
    [self performLayoutPass];
}
#endif

- (void)performLayoutPass {
    CGFloat width = self.bounds.size.width;

    if (!_document || width <= 0) {
        _textLayout = nil;
        _layoutValid = NO;
        [_tiles removeAllLayers];
        [_hitViews removeAll];
        [self updateTransitionAfterLayout];
        return;
    }

#if !TARGET_OS_OSX
    _selectionView.frame = self.bounds;
#endif

    if (!_layoutValid || _textLayout.container.width != width) {
        // Applying a layout is always synchronous, so the view never shows
        // or reports a layout for other inputs. Laying out ahead of time
        // belongs to the caller, through setDocument:layout:.
        ATRTextLayout *existing = [self existingLayoutForWidth:width];
        [self installLayout:existing ?: [self layoutForWidth:width]];
    }

    [self updateRendering];
    [self updateTransitionAfterLayout];
#if !TARGET_OS_OSX
    // Last, because it can report a change of selection, and whoever hears of
    // it may change the text.
    _selectionView.layout = _textLayout;
#endif
}

- (void)installLayout:(ATRTextLayout *)layout {
    _textLayout = layout;
    _preparedLayout = nil;
    _layoutValid = YES;
    _snapshot = nil;
    _transitionContentStale = YES;
    [_tiles invalidateContent];
    [_hitViews updateWithLayout:layout visibleRect:[self hitViewRect]];

    CGSize size = ceilSize(layout.size);

    if (!CGSizeEqualToSize(size, _reportedSize)) {
        _reportedSize = size;
        [self notifyContentSizeChange];
    }
}

- (void)rebuildHitViews {
    [_hitViews removeAll];

    if (_layoutValid) {
        [_hitViews updateWithLayout:_textLayout visibleRect:[self hitViewRect]];
    }
}

// Where hit views are kept: everywhere without viewport rendering, else the
// visible region plus one tile above and below, like drawn tiles.
- (CGRect)hitViewRect {
    if (!_viewportRenderingEnabled) {
        return CGRectInfinite;
    }

    CGRect visible = [_scrollObserver visibleRegionOfView:self];
    return CGRectIsNull(visible) ? CGRectNull : CGRectInset(visible, 0, -_tiles.tileHeight);
}

#pragma mark - Rendering

- (CGFloat)renderScale {
#if TARGET_OS_OSX
    CGFloat scale = self.window.backingScaleFactor ?: NSScreen.mainScreen.backingScaleFactor;
#else
    CGFloat scale = self.traitCollection.displayScale;
#endif
    return scale > 0 ? scale : 2;
}

- (ATRRenderSnapshot *)currentSnapshot {
    if (!_snapshot) {
#if TARGET_OS_OSX
        ATRPlatformAppearance *appearance = self.effectiveAppearance;
#else
        ATRPlatformAppearance *appearance = self.traitCollection;
#endif
        _snapshot = [[ATRRenderSnapshot alloc] initWithLayout:_textLayout
                                                   appearance:appearance
                                                       images:[_images copy]
                                  gradientsIncludeColorGlyphs:_appliesGradientToColorGlyphs];
    }

    return _snapshot;
}

- (void)updateRendering {
    if (!_layoutValid) {
        return;
    }

    __weak ATRTextDisplayView *weakSelf = self;
    ATRSnapshotProvider snapshot = ^ATRRenderSnapshot * {
        return [weakSelf currentSnapshot];
    };

    [_hitViews updateVisibleRect:[self hitViewRect]];

#if !TARGET_OS_OSX
    [_selectionView updateVisibleRegion];
#endif

    if (_viewportRenderingEnabled) {
        [_tiles renderTilesInBounds:self.bounds
                      visibleRegion:[_scrollObserver visibleRegionOfView:self]
                              scale:[self renderScale]
                           snapshot:snapshot];
    } else {
        [_tiles renderSurfaceInBounds:self.bounds scale:[self renderScale] snapshot:snapshot];
    }
}

- (NSIndexSet *)renderedTileIndexes {
    return _tiles.renderedTileIndexes;
}

#pragma mark - Transitions

- (void)setDocument:(ATRDocument *)document
             layout:(ATRTextLayout *)layout
         transition:(id<ATRTextTransitionEffect> (^)(id<ATRTextTransitionEffect>))resolve
         completion:(void (^)(ATRTextTransitionOutcome))completion {
    // Told last, so a handler that sets a document again finds this call done.
    void (^superseded)(ATRTextTransitionOutcome) = _transitionCompletion;
    _transitionCompletion = nil;
    id<ATRTextTransitionEffect> effect = resolve(_transitionEffect);

    // An effect that cannot take this change leaves the text to be replaced.
    if ([effect respondsToSelector:@selector(acceptsDocument:fromDocument:environment:)]
        && ![effect acceptsDocument:document fromDocument:_document environment:_textEnvironment]) {
        _transitionCompletion = superseded;
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
        [self replaceDocument:document layout:layout];

        if (completion) {
            completion(ATRTextTransitionOutcomeSkipped);
        }

        return;
    }

    if (effect != _transitionEffect) {
        [self endTransition:ATRTextTransitionOutcomeSuperseded];
        __weak ATRTextDisplayView *weakSelf = self;

        if (self.window && !_viewportRenderingEnabled && !CGRectIsEmpty(self.bounds)
            && [effect beginOnHost:self snapshot:[self glyphSnapshot] completion:^{
                   [weakSelf transitionDidFinish];
               }]) {
            _transitionEffect = effect;
            _tiles.hidden = YES;
#if !TARGET_OS_OSX
            // The glyphs on their way are not where the layout has them.
            _selectionView.suspended = YES;
#endif
        }
    }

    BOOL running = _transitionEffect != nil;
    _transitionGeneration += 1;
    _transitionPending = running;
    _transitionCompletion = running ? [completion copy] : nil;
    [self replaceDocument:document layout:layout];

    // The same document again changes no layout, but the effect still waits
    // for a layout pass to hand it the content.
    if (running) {
        [self setNeedsLayoutPass];
    }

    if (superseded) {
        superseded(ATRTextTransitionOutcomeSuperseded);
    }

    if (!running && completion) {
        completion(ATRTextTransitionOutcomeSkipped);
    }
}

// The content as drawn now, over the same extent the view draws.
- (ATRGlyphSnapshot *)glyphSnapshot {
    ATRRenderSnapshot *snapshot = _document && _textLayout ? [self currentSnapshot] : nil;
    return [[ATRGlyphSnapshot alloc] initWithRenderSnapshot:snapshot bounds:self.bounds scale:[self renderScale]];
}

// New content is only handed over here, never when it is set: a change of
// intrinsic size means the bounds it is laid out for are not known before.
- (void)updateTransitionAfterLayout {
    id<ATRTextTransitionEffect> effect = _transitionEffect;
    BOOL stale = _transitionContentStale;
    _transitionContentStale = NO;

    if (!effect || !(_transitionPending || stale)) {
        return;
    }

    if (_transitionPending) {
        _transitionPending = NO;
        [effect transitionToSnapshot:[self glyphSnapshot]];
    } else if (![effect relayoutWithSnapshot:[self glyphSnapshot]]) {
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
    }
}

// With asynchronous drawing the new content's bitmap may still be on its
// way; the effect keeps showing its last frame until it lands.
- (void)transitionDidFinish {
    uint64_t generation = _transitionGeneration;
    __weak ATRTextDisplayView *weakSelf = self;

    [_tiles performWhenRendered:^{
        ATRTextDisplayView *view = weakSelf;

        if (view && view->_transitionGeneration == generation) {
            [view endTransition:ATRTextTransitionOutcomeFinished];
        }
    }];
}

- (void)endTransition:(ATRTextTransitionOutcome)outcome {
    id<ATRTextTransitionEffect> effect = _transitionEffect;

    if (!effect) {
        return;
    }

    void (^completion)(ATRTextTransitionOutcome) = _transitionCompletion;
    _transitionEffect = nil;
    _transitionPending = NO;
    _transitionContentStale = NO;
    _transitionCompletion = nil;
    _transitionGeneration += 1;
    [effect cancel];
    _tiles.hidden = NO;
#if !TARGET_OS_OSX
    _selectionView.suspended = NO;
#endif

    if (completion) {
        completion(outcome);
    }
}

#pragma mark - Appearance and hierarchy

#if TARGET_OS_OSX
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self invalidateContent];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self setNeedsLayoutPass];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];

    if (!self.window) {
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
    }

    [self updateScrollViewObservation];
    [self setNeedsLayoutPass];
}
#else
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    ATRTextEnvironment environment = [self environmentFromTraits];

    // Dynamic Type and Bold Text are layout inputs like the width: fonts are
    // realized again and the text is laid out again.
    if (!ATRTextEnvironmentEqual(environment, _textEnvironment)) {
        _textEnvironment = environment;

        // An interpolated document holds fonts for one environment.
        if (_interpolationFrom) {
            [self showInterpolationKeepingAttachments:_interpolationKeepsAttachments];
        } else {
            [self invalidateLayout];
        }
    }

    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self invalidateContent];
    } else if (self.traitCollection.displayScale != previousTraitCollection.displayScale) {
        [self setNeedsLayoutPass];
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];

    if (!self.window) {
        [self endTransition:ATRTextTransitionOutcomeInterrupted];
    }

    [self updateScrollViewObservation];
    [self setNeedsLayoutPass];
}
#endif

// Observation starts and stops only when the view enters or leaves a window,
// plus when viewport rendering is switched while already in one.
- (void)updateScrollViewObservation {
    if (_viewportRenderingEnabled) {
        [_scrollObserver observeFirstScrollViewEnclosing:self];
    } else {
        [_scrollObserver stop];
    }
}

- (ATRPlatformView *)observedScrollView {
    return _scrollObserver.scrollView;
}

#pragma mark - Selection

#if !TARGET_OS_OSX
- (void)setSelectable:(BOOL)selectable {
    if (_selectable == selectable) {
        return;
    }

    _selectable = selectable;

    if (!selectable) {
        ATRTextSelectionView *selectionView = _selectionView;
        [selectionView resignFirstResponder];
        [selectionView removeSelectionAndLayout];
        [selectionView removeFromSuperview];
        _selectionView = nil;
        return;
    }

    _selectionView = [[ATRTextSelectionView alloc] initWithFrame:self.bounds];
    _selectionView.selectionDelegate = self;
    _selectionView.limitsRectsToVisibleRegion = _viewportRenderingEnabled;
    _selectionView.suspended = _transitionEffect != nil;
    _selectionView.layout = self.textLayout;
    // Below the hit views, so interactive text keeps its touches.
    [self insertSubview:_selectionView atIndex:0];
}

- (NSRange)selectedRange {
    return _selectionView ? _selectionView.selectedRange : NSMakeRange(NSNotFound, 0);
}

- (void)setSelectedRange:(NSRange)selectedRange {
    if (!_selectionView || !_document) {
        return;
    }

    // The layout that comes next tells what is visible, so it is made now
    // and kept for the layout pass.
    if (!_layoutValid) {
        if (ATRTextLayout *layout = [self layoutFittingWidth:self.bounds.size.width]) {
            _selectionView.layout = layout;
        }
    }

    if (selectedRange.location != NSNotFound) {
        selectedRange = NSIntersectionRange(selectedRange, NSMakeRange(0, _document.textLength));
    }

    _selectionView.selectedRange = selectedRange;
}

- (void)selectionViewDidChangeSelection:(ATRTextSelectionView *)selectionView {
    if (_selectionDidChangeHandler) {
        _selectionDidChangeHandler();
    }
}

- (UIMenu *)selectionView:(ATRTextSelectionView *)selectionView
         editMenuForRange:(NSRange)range
         suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions {
    return _editMenuHandler ? _editMenuHandler(range, suggestedActions) : nil;
}

- (BOOL)isSelectionHandleAtPoint:(CGPoint)point {
    return _selectionView && [_selectionView isHandleAtPoint:[self convertPoint:point toView:_selectionView]];
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [super pointInside:point withEvent:event] || [self isSelectionHandleAtPoint:point];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *view = [super hitTest:point withEvent:event];
    // A handle can lie over interactive text and then comes first.
    return view && [self isSelectionHandleAtPoint:point]
        ? [_selectionView hitTest:[self convertPoint:point toView:_selectionView] withEvent:event]
        : view;
}
#endif

#pragma mark - Gestures

- (NSArray<ATRHitView *> *)hitViews {
    return _hitViews.hitViews;
}

- (NSUInteger)reusableHitViewCount {
    return _hitViews.reusableHitViewCount;
}

- (void)hitView:(ATRHitView *)hitView didTriggerInteraction:(uint32_t)interaction atLocation:(CGPoint)location {
    if (_interactionHandler) {
        _interactionHandler(interaction, location);
    }
}

@end
