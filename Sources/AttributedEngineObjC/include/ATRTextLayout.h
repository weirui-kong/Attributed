// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRFont.h"
#import "ATRTypes.h"

@class ATRDocument;

// Immutable layout of a document for one container. Safe to create and read
// on any thread.
@interface ATRTextLayout : NSObject

@property (nonatomic, readonly, nonnull) ATRDocument *document;
@property (nonatomic, readonly) ATRTextContainer container;
@property (nonatomic, readonly) ATRTextEnvironment environment;
// The inputs besides the container, so a view can tell whether a layout made
// elsewhere still matches its own settings.
@property (nonatomic, readonly, copy, nullable) NSString *truncationToken;
@property (nonatomic, readonly, copy, nonnull) NSDictionary<NSNumber *, NSValue *> *attachmentContentSizes;
// Used width and total height, unrounded.
@property (nonatomic, readonly) CGSize size;
@property (nonatomic, readonly, getter=isTruncated) BOOL truncated;
@property (nonatomic, readonly) NSUInteger lineCount;
@property (nonatomic, readonly) NSUInteger attachmentFrameCount;
@property (nonatomic, readonly) NSUInteger gradientGroupCount;
@property (nonatomic, readonly) NSUInteger decorationCount;

- (nonnull instancetype)init NS_UNAVAILABLE;
+ (nonnull instancetype)new NS_UNAVAILABLE;

- (ATRLineInfo)lineAtIndex:(NSUInteger)index;
- (ATRAttachmentFrame)attachmentFrameAtIndex:(NSUInteger)index;
- (ATRGradientGroupInfo)gradientGroupAtIndex:(NSUInteger)index;
- (ATRDecorationInfo)decorationAtIndex:(NSUInteger)index;

@property (nonatomic, readonly) NSUInteger hitRegionCount;
- (ATRHitRegion)hitRegionAtIndex:(NSUInteger)index;
// Interaction IDs of a set, innermost first.
- (nonnull NSArray<NSNumber *> *)interactionsInSet:(uint32_t)interactionSet;
// Every hit rect whose set includes `interaction`, as CGRect values.
- (nonnull NSArray<NSValue *> *)rectsForInteraction:(uint32_t)interaction;

// Position and rect queries. Offsets are document-global UTF-16 units, where
// paragraphs are joined by one newline and each attachment is one U+FFFC.
// Missing results are NSNotFound, {NSNotFound, 0}, or CGRectNull.
@property (nonatomic, readonly) NSUInteger textLength;
// The drawn text; excludes text cut by truncation or container limits.
@property (nonatomic, readonly) NSRange visibleRange;
- (NSRange)rangeOfLineAtIndex:(NSUInteger)index;
// NSNotFound in the gap between lines.
- (NSUInteger)lineIndexAtY:(CGFloat)y;
// NSNotFound past the visible text.
- (NSUInteger)lineIndexContainingPosition:(ATRTextPosition)position;
// Lines whose frames overlap [minY, maxY).
- (NSRange)lineIndexesBetweenMinY:(CGFloat)minY maxY:(CGFloat)maxY;
// NSNotFound off glyphs, in line gaps, and on a truncation token.
- (NSUInteger)characterIndexAtPoint:(CGPoint)point;
- (ATRTextPosition)closestPositionToPoint:(CGPoint)point;
- (CGRect)caretRectForPosition:(ATRTextPosition)position;
// ATRSelectionRect values for lines overlapping [minY, maxY).
- (nonnull NSArray<NSValue *> *)selectionRectsForRange:(NSRange)range minY:(CGFloat)minY maxY:(CGFloat)maxY;
- (CGRect)boundingRectForRange:(NSRange)range;
- (NSRange)rangeEnclosingIndex:(NSUInteger)index granularity:(ATRTextGranularity)granularity;
// NO for the spaces and punctuation between words, which are word units too.
- (BOOL)isWordAtIndex:(NSUInteger)index;
// The resolved direction of the paragraph; never natural.
- (ATRWritingDirection)writingDirectionAtIndex:(NSUInteger)index;
// `range` within the visible text, widened to whole characters and to whole
// nodes that override their copied text.
- (NSRange)selectableRangeForRange:(NSRange)range;
// What copying `range`, widened like that, yields: overrides replace their
// text, and attachments without one are left out.
- (nonnull NSString *)copyTextInRange:(NSRange)range NS_SWIFT_NAME(copyText(in:));

@end

// Styles between two documents with the same text, for animating weight,
// width, size, tracking, kern, baseline offset, and colors.
@interface ATRTextLayout (Interpolation)

// Whether `to` can follow `from` with styles in between: the same text with
// attachments in the same places, and each pair of fonts from one family.
+ (BOOL)canInterpolateFromDocument:(nonnull ATRDocument *)from
                        toDocument:(nonnull ATRDocument *)to
                       environment:(ATRTextEnvironment)environment;

// `to`'s content laid out in `to`'s container and environment with styles
// between `from`'s and `to`'s at `progress`, which may leave 0...1 (colors
// stay within it). Fonts are quantized like any others. Nil when the two
// cannot be interpolated. Its document is made for this layout.
+ (nullable ATRTextLayout *)layoutInterpolatingFrom:(nonnull ATRTextLayout *)from
                                                 to:(nonnull ATRTextLayout *)to
                                           progress:(double)progress;

@end
