// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextLayout.h"
#import "ATRTypes.h"

#if !TARGET_OS_OSX

@class ATRTextSelectionView;

// Equal at the same offset, whatever the affinity.
@interface ATRInputPosition : UITextPosition

@property (nonatomic, readonly) ATRTextPosition position;

+ (nonnull instancetype)positionWithPosition:(ATRTextPosition)position;
// Downstream.
+ (nonnull instancetype)positionWithOffset:(NSUInteger)offset;

@end

@interface ATRInputRange : UITextRange

// Starts downstream and ends upstream, so at a soft break both ends stay on
// the lines that hold the range.
+ (nonnull instancetype)rangeWithRange:(NSRange)range;
// In either order.
+ (nonnull instancetype)rangeFromPosition:(nonnull ATRInputPosition *)from toPosition:(nonnull ATRInputPosition *)to;

@end

NSUInteger ATROffsetOf(UITextPosition *_Nonnull position);
NSRange ATRRangeOf(UITextRange *_Nonnull range);

@interface ATRInputSelectionRect : UITextSelectionRect

// The rects of the lines in `region`, joined across line spacing. One rect
// always holds the start and one the end, empty if need be, because the
// system places the handles by them.
+ (nonnull NSArray<UITextSelectionRect *> *)rectsForRange:(NSRange)range
                                                 inLayout:(nonnull ATRTextLayout *)layout
                                                   region:(CGRect)region;

@end

// Units come from the layout, so lines are the lines shown, and a node that
// overrides its copied text is never split.
@interface ATRTextInputTokenizer : UITextInputStringTokenizer

- (nonnull instancetype)initWithSelectionView:(nonnull ATRTextSelectionView *)selectionView;

@end

#endif
