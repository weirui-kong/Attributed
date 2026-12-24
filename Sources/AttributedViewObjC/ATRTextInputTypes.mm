// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextInputTypes.h"

#import "ATRTextSelectionView.h"

#include <algorithm>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

#if !TARGET_OS_OSX

@implementation ATRInputPosition

+ (instancetype)positionWithPosition:(ATRTextPosition)position {
    ATRInputPosition *result = [[self alloc] init];
    result->_position = position;
    return result;
}

+ (instancetype)positionWithOffset:(NSUInteger)offset {
    return [self positionWithPosition:{offset, ATRTextAffinityDownstream}];
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:ATRInputPosition.class]
        && ((ATRInputPosition *)object).position.offset == _position.offset;
}

- (NSUInteger)hash {
    return _position.offset;
}

@end

@implementation ATRInputRange {
    ATRInputPosition *_start;
    ATRInputPosition *_end;
}

+ (instancetype)rangeWithRange:(NSRange)range {
    return [self rangeFromPosition:[ATRInputPosition positionWithOffset:range.location]
                        toPosition:[ATRInputPosition positionWithPosition:{NSMaxRange(range), ATRTextAffinityUpstream}]];
}

+ (instancetype)rangeFromPosition:(ATRInputPosition *)from toPosition:(ATRInputPosition *)to {
    ATRInputRange *result = [[self alloc] init];
    BOOL ordered = from.position.offset <= to.position.offset;
    result->_start = ordered ? from : to;
    result->_end = ordered ? to : from;
    return result;
}

- (UITextPosition *)start {
    return _start;
}

- (UITextPosition *)end {
    return _end;
}

- (BOOL)isEmpty {
    return _start.position.offset == _end.position.offset;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:ATRInputRange.class] && NSEqualRanges(ATRRangeOf(object), ATRRangeOf(self));
}

- (NSUInteger)hash {
    return _start.position.offset * 31 + _end.position.offset;
}

@end

NSUInteger ATROffsetOf(UITextPosition *position) {
    return ((ATRInputPosition *)position).position.offset;
}

NSRange ATRRangeOf(UITextRange *range) {
    NSUInteger start = ATROffsetOf(range.start);
    return NSMakeRange(start, ATROffsetOf(range.end) - start);
}

@implementation ATRInputSelectionRect {
    CGRect _rect;
    BOOL _rightToLeft;
    BOOL _containsStart;
    BOOL _containsEnd;
}

+ (ATRInputSelectionRect *)rectWithRect:(CGRect)rect
                            rightToLeft:(BOOL)rightToLeft
                          containsStart:(BOOL)containsStart
                            containsEnd:(BOOL)containsEnd {
    ATRInputSelectionRect *result = [[self alloc] init];
    result->_rect = rect;
    result->_rightToLeft = rightToLeft;
    result->_containsStart = containsStart;
    result->_containsEnd = containsEnd;
    return result;
}

+ (NSArray<UITextSelectionRect *> *)rectsForRange:(NSRange)range
                                         inLayout:(ATRTextLayout *)layout
                                           region:(CGRect)region {
    BOOL everything = CGRectIsInfinite(region);
    NSArray<NSValue *> *values = [layout selectionRectsForRange:range
                                                           minY:everything ? -INFINITY : CGRectGetMinY(region)
                                                           maxY:everything ? INFINITY : CGRectGetMaxY(region)];
    NSMutableArray<UITextSelectionRect *> *result = [NSMutableArray arrayWithCapacity:values.count + 2];
    NSUInteger lineCount = layout.lineCount;
    NSUInteger extendedLine = NSNotFound;
    CGFloat extendedBottom = 0;
    BOOL hasStart = NO;
    BOOL hasEnd = NO;

    for (NSValue *value in values) {
        ATRSelectionRect selection = {};
        [value getValue:&selection size:sizeof(selection)];
        CGRect rect = selection.rect;

        // Line spacing between two selected lines of a paragraph belongs to
        // the highlight; the gap between paragraphs does not.
        if (extendedLine != selection.line) {
            extendedLine = selection.line;
            extendedBottom = CGRectGetMaxY(rect);
            NSUInteger next = extendedLine + 1;

            if (next < lineCount && [layout rangeOfLineAtIndex:next].location < NSMaxRange(range)) {
                ATRLineInfo nextLine = [layout lineAtIndex:next];

                if (nextLine.paragraph == [layout lineAtIndex:extendedLine].paragraph) {
                    extendedBottom = std::max(extendedBottom, CGRectGetMinY(nextLine.frame));
                }
            }
        }

        rect.size.height = extendedBottom - CGRectGetMinY(rect);
        hasStart = hasStart || selection.containsStart;
        hasEnd = hasEnd || selection.containsEnd;
        [result addObject:[self rectWithRect:rect
                                 rightToLeft:selection.rightToLeft
                               containsStart:selection.containsStart
                                 containsEnd:selection.containsEnd]];
    }

    if (!hasStart) {
        ATRTextPosition start = {range.location, ATRTextAffinityDownstream};
        [result insertObject:[self rectWithRect:[layout caretRectForPosition:start]
                                    rightToLeft:[self isRightToLeft:range.location inLayout:layout]
                                  containsStart:YES
                                    containsEnd:NO]
                     atIndex:0];
    }

    if (!hasEnd) {
        ATRTextPosition end = {NSMaxRange(range), ATRTextAffinityUpstream};
        [result addObject:[self rectWithRect:[layout caretRectForPosition:end]
                                 rightToLeft:[self isRightToLeft:NSMaxRange(range) inLayout:layout]
                               containsStart:NO
                                 containsEnd:YES]];
    }

    return result;
}

+ (BOOL)isRightToLeft:(NSUInteger)offset inLayout:(ATRTextLayout *)layout {
    return [layout writingDirectionAtIndex:offset] == ATRWritingDirectionRightToLeft;
}

- (CGRect)rect {
    return _rect;
}

- (NSWritingDirection)writingDirection {
    return _rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
}

- (BOOL)containsStart {
    return _containsStart;
}

- (BOOL)containsEnd {
    return _containsEnd;
}

- (BOOL)isVertical {
    return NO;
}

@end

@implementation ATRTextInputTokenizer {
    __weak ATRTextSelectionView *_selectionView;
}

- (instancetype)initWithSelectionView:(ATRTextSelectionView *)selectionView {
    self = [super initWithTextInput:selectionView];

    if (self) {
        _selectionView = selectionView;
    }

    return self;
}

- (BOOL)isForward:(UITextDirection)direction from:(UITextPosition *)position {
    BOOL rightToLeft = [_selectionView baseWritingDirectionForPosition:position
                                                           inDirection:UITextStorageDirectionForward]
        == NSWritingDirectionRightToLeft;

    switch (direction) {
    case UITextStorageDirectionForward:
    case UITextLayoutDirectionDown:
        return YES;
    case UITextLayoutDirectionRight:
        return !rightToLeft;
    case UITextLayoutDirectionLeft:
        return rightToLeft;
    default:
        return NO;
    }
}

// The unit holding the character after `offset`, or before it when looking
// backward. Location is NSNotFound without one. Spaces and punctuation are no
// words; `isUnit` tells them apart.
- (NSRange)unitAtOffset:(NSUInteger)offset
            granularity:(UITextGranularity)granularity
                forward:(BOOL)forward
                 isUnit:(BOOL *)isUnit {
    *isUnit = NO;
    ATRTextLayout *layout = _selectionView.layout;
    NSRange visible = layout ? layout.visibleRange : NSMakeRange(0, 0);

    if (forward ? offset >= visible.length : offset == 0 || offset > visible.length) {
        return NSMakeRange(NSNotFound, 0);
    }

    NSUInteger index = forward ? offset : offset - 1;
    ATRTextGranularity engineGranularity = ATRTextGranularityCharacter;

    switch (granularity) {
    case UITextGranularityCharacter:
        break;
    case UITextGranularityWord:
        engineGranularity = ATRTextGranularityWord;
        break;
    case UITextGranularitySentence:
        engineGranularity = ATRTextGranularitySentence;
        break;
    case UITextGranularityParagraph:
        engineGranularity = ATRTextGranularityParagraph;
        break;
    case UITextGranularityLine:
        engineGranularity = ATRTextGranularityLine;
        break;
    case UITextGranularityDocument:
        *isUnit = YES;
        return visible;
    }

    NSRange range = [layout rangeEnclosingIndex:index granularity:engineGranularity];

    // A newline is part of no word, sentence, line, or paragraph.
    if (range.location == NSNotFound || !NSLocationInRange(index, range)) {
        return NSMakeRange(index, 1);
    }

    *isUnit = granularity != UITextGranularityWord || [layout isWordAtIndex:index];
    return [layout selectableRangeForRange:range];
}

- (UITextRange *)rangeEnclosingPosition:(UITextPosition *)position
                        withGranularity:(UITextGranularity)granularity
                            inDirection:(UITextDirection)direction {
    BOOL isUnit = NO;
    NSRange range = [self unitAtOffset:ATROffsetOf(position)
                           granularity:granularity
                               forward:[self isForward:direction from:position]
                                isUnit:&isUnit];
    return isUnit ? [ATRInputRange rangeWithRange:range] : nil;
}

- (BOOL)isPosition:(UITextPosition *)position
    withinTextUnit:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction {
    return [self rangeEnclosingPosition:position withGranularity:granularity inDirection:direction] != nil;
}

// A forward boundary is the end of a unit, a backward one the start.
- (BOOL)isPosition:(UITextPosition *)position
        atBoundary:(UITextGranularity)granularity
       inDirection:(UITextDirection)direction {
    BOOL forward = [self isForward:direction from:position];
    NSUInteger offset = ATROffsetOf(position);
    BOOL isUnit = NO;
    NSRange range = [self unitAtOffset:offset granularity:granularity forward:!forward isUnit:&isUnit];
    return isUnit && (forward ? NSMaxRange(range) == offset : range.location == offset);
}

- (UITextPosition *)positionFromPosition:(UITextPosition *)position
                              toBoundary:(UITextGranularity)granularity
                             inDirection:(UITextDirection)direction {
    BOOL forward = [self isForward:direction from:position];
    NSUInteger offset = ATROffsetOf(position);

    while (true) {
        BOOL isUnit = NO;
        NSRange range = [self unitAtOffset:offset granularity:granularity forward:forward isUnit:&isUnit];

        if (range.location == NSNotFound) {
            return nil;
        }

        offset = forward ? NSMaxRange(range) : range.location;

        if (isUnit) {
            return [ATRInputPosition positionWithPosition:{
                offset,
                forward ? ATRTextAffinityUpstream : ATRTextAffinityDownstream,
            }];
        }
    }
}

@end

#endif
