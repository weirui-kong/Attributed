// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextSelectionView.h"

#import "ATRDocument.h"
#import "ATRSelectionAutoscroller.h"
#import "ATRTextInputTypes.h"

#include <algorithm>
#include <cmath>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

#if !TARGET_OS_OSX

namespace {

constexpr NSRange kNoRange = {NSNotFound, 0};
// How far from the end of the selection a touch still takes its handle.
constexpr CGFloat kHandleReach = 22;
// The same for telling a drag of a handle from other drags. More, because by
// then the system has decided that it is one.
constexpr CGFloat kDragReach = 44;
// How far the finger moves before a handle near an edge scrolls the text.
constexpr CGFloat kDragSlop = 8;
// As long as UITextView waits, by which time the last menu has gone.
constexpr NSTimeInterval kMenuDelay = 0.2;

ATRTextPosition downstream(NSUInteger offset) {
    return {offset, ATRTextAffinityDownstream};
}

ATRTextPosition upstream(NSUInteger offset) {
    return {offset, ATRTextAffinityUpstream};
}

} // namespace

@interface ATRTextSelectionView () <UITextInteractionDelegate, UIEditMenuInteractionDelegate, ATRSelectionAutoscrollerDelegate>
@end

@implementation ATRTextSelectionView {
    UITextInteraction *_interaction;
    ATRTextInputTokenizer *_tokenizer;
    ATRSelectionAutoscroller *_autoscroller;
    // What the text input system set last; may be empty, as after a tap.
    ATRInputRange *_inputRange;
    // The range and the point the system asked about last.
    NSRange _shownRange;
    CGPoint _queriedPoint;
    // Where the last touch went down, what was selected then, whether the
    // finger left that place, and whether the system asked about a point since
    // it did.
    CGPoint _touchPoint;
    NSRange _touchedSelection;
    BOOL _movedSinceTouch;
    BOOL _queriedSinceMoved;
    // For a handle held near an edge, see `autoscrollerShouldBegin:`.
    NSRange _scrolledRange;
    BOOL _scrolledSinceMove;
    CGPoint _fingerPoint;
    CGPoint _previousFingerPoint;
    CGPoint _caretOffset;
    BOOL _knowsCaretOffset;
    // Where the rects given to the system last are complete.
    CGRect _coveredRegion;
    // The menu shown from code; the interaction has its own.
    id _editMenuInteraction;
    BOOL _closedMenuSinceTouch;
}

@synthesize inputDelegate = _inputDelegate;
@synthesize markedTextStyle = _markedTextStyle;

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];

    if (self) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        _selectedRange = kNoRange;
        _shownRange = kNoRange;
        _scrolledRange = kNoRange;
        _touchedSelection = kNoRange;
        _coveredRegion = CGRectInfinite;
        _interaction = [UITextInteraction textInteractionForMode:UITextInteractionModeNonEditable];
        _interaction.textInput = self;
        _interaction.delegate = self;
        [self addInteraction:_interaction];
        _autoscroller = [[ATRSelectionAutoscroller alloc] initWithView:self
                                                            recognizers:_interaction.gesturesForFailureRequirements];
        _autoscroller.delegate = self;
        // No bar above the bottom edge on iPad with a hardware keyboard.
        self.inputAssistantItem.leadingBarButtonGroups = @[];
        self.inputAssistantItem.trailingBarButtonGroups = @[];
    }

    return self;
}

#pragma mark - Selection

- (void)setLayout:(ATRTextLayout *)layout {
    if (_layout == layout) {
        return;
    }

    _layout = layout;

    if (!layout || _selectedRange.location == NSNotFound) {
        return;
    }

    if (![self applySelection:_selectedRange]) {
        [self selectionGeometryDidChange];
    }
}

- (void)setSelectedRange:(NSRange)selectedRange {
    [self applySelection:selectedRange];
}

// Returns whether the selection changed.
- (BOOL)applySelection:(NSRange)range {
    if (range.location != NSNotFound && _layout) {
        range = [_layout selectableRangeForRange:range];
    }

    if (range.location == NSNotFound || range.length == 0) {
        range = kNoRange;
    }

    if (NSEqualRanges(range, _selectedRange)) {
        return NO;
    }

    [self cancelPendingEditMenu];
    [_inputDelegate selectionWillChange:self];
    _inputRange = range.length > 0 ? [ATRInputRange rangeWithRange:range] : nil;
    _selectedRange = range;
    [_inputDelegate selectionDidChange:self];
    [self showSelection];
    [_selectionDelegate selectionViewDidChangeSelection:self];
    return YES;
}

- (void)removeSelectionAndLayout {
    [self cancelGestures];
    _shownRange = kNoRange;
    _scrolledRange = kNoRange;
    [self hideEditMenu];
    [_inputDelegate textWillChange:self];
    _layout = nil;
    [_inputDelegate textDidChange:self];
    [self applySelection:kNoRange];
}

- (void)cancelGestures {
    for (UIGestureRecognizer *recognizer in _interaction.gesturesForFailureRequirements) {
        if (recognizer.state == UIGestureRecognizerStateBegan || recognizer.state == UIGestureRecognizerStateChanged) {
            recognizer.enabled = NO;
            recognizer.enabled = YES;
        }
    }
}

// The interaction shows a selection by itself only once a touch has started
// one, so one set from code is shown through the display interaction it adds.
- (void)showSelection {
    if (@available(iOS 17.0, *)) {
        UITextSelectionDisplayInteraction *display = [self displayInteraction];
        display.activated = _selectedRange.length > 0;
        [display setNeedsSelectionUpdate];
    }
}

- (UITextSelectionDisplayInteraction *)displayInteraction API_AVAILABLE(ios(17.0)) {
    for (id<UIInteraction> interaction in self.interactions) {
        if ([interaction isKindOfClass:UITextSelectionDisplayInteraction.class]) {
            return (UITextSelectionDisplayInteraction *)interaction;
        }
    }

    return nil;
}

// The same range lies elsewhere.
- (void)selectionGeometryDidChange {
    [_inputDelegate selectionWillChange:self];
    [_inputDelegate selectionDidChange:self];
    [self updateDisplayedSelection];
}

- (void)updateDisplayedSelection {
    if (@available(iOS 17.0, *)) {
        [[self displayInteraction] setNeedsSelectionUpdate];
    }
}

- (void)setSuspended:(BOOL)suspended {
    if (_suspended == suspended) {
        return;
    }

    _suspended = suspended;
    // Hiding the view would make it give up first responder.
    self.alpha = suspended ? 0 : 1;
    self.userInteractionEnabled = !suspended;

    if (suspended) {
        [self cancelGestures];
        [self hideEditMenu];
    }
}

- (BOOL)canBecomeFirstResponder {
    return YES;
}

#pragma mark - Touches

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return [super pointInside:point withEvent:event] || [self isHandleAtPoint:point];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) {
        _touchPoint = point;
        _touchedSelection = _selectedRange;
        _closedMenuSinceTouch = NO;
        _movedSinceTouch = NO;
        _queriedSinceMoved = NO;
    }

    return [super hitTest:point withEvent:event];
}

- (BOOL)isHandleAtPoint:(CGPoint)point {
    return [self isHandleAtPoint:point reach:kHandleReach];
}

- (BOOL)isHandleAtPoint:(CGPoint)point reach:(CGFloat)reach {
    if (_suspended || !_layout || _selectedRange.length == 0) {
        return NO;
    }

    CGRect start = [_layout caretRectForPosition:downstream(_selectedRange.location)];
    CGRect end = [_layout caretRectForPosition:upstream(NSMaxRange(_selectedRange))];
    return CGRectContainsPoint(CGRectInset(start, -reach, -reach), point)
        || CGRectContainsPoint(CGRectInset(end, -reach, -reach), point);
}

- (BOOL)interactionShouldBegin:(UITextInteraction *)interaction atPoint:(CGPoint)point {
    return !_suspended && _layout != nil;
}

#pragma mark - Autoscrolling

// While a handle is dragged, the system keeps the range to itself: on each
// move of the finger it asks for the position under the caret, then for the
// rects of its range, and it sets selectedTextRange only when the finger
// lifts. A finger at rest while the text scrolls under it tells the system
// nothing, so until the next move `_scrolledRange` stands in for its range.
// On that move the system asks about the place in the text where the finger was
// before the scrolling; `closestPositionToPoint:` answers for where it is now.

- (BOOL)autoscrollerShouldBegin:(ATRSelectionAutoscroller *)autoscroller {
    _knowsCaretOffset = NO;
    _scrolledSinceMove = NO;
    _fingerPoint = _touchPoint;
    _shownRange = _inputRange ? ATRRangeOf(_inputRange) : kNoRange;
    return [self isHandleAtPoint:_touchPoint reach:kDragReach];
}

- (void)autoscroller:(ATRSelectionAutoscroller *)autoscroller dragDidMoveToPoint:(CGPoint)point {
    _previousFingerPoint = _fingerPoint;
    _fingerPoint = point;
    _knowsCaretOffset = _knowsCaretOffset && _scrolledSinceMove;
    _scrolledSinceMove = NO;
    _scrolledRange = kNoRange;
    _movedSinceTouch |= std::hypot(point.x - _touchPoint.x, point.y - _touchPoint.y) >= kDragSlop;
}

// A handle may be near an edge already when the finger goes down on it. The
// text stays until the finger moves, and until the system has placed the
// caret for that. What it asks about before says nothing: at the start of a
// drag it asks about both ends.
- (BOOL)autoscrollerCanScroll:(ATRSelectionAutoscroller *)autoscroller {
    return _queriedSinceMoved;
}

// The end that stays. The system keeps one end of its range; until it has moved
// the other, the handle nearer to the touch is the one being dragged.
- (NSUInteger)dragAnchor {
    NSRange range = ATRRangeOf(_inputRange);
    NSUInteger start = range.location;
    NSUInteger end = NSMaxRange(range);
    BOOL movesStart = _shownRange.location != start;

    if (movesStart == (NSMaxRange(_shownRange) != end)) {
        auto distance = [&](ATRTextPosition position) {
            CGRect caret = [_layout caretRectForPosition:position];
            return std::hypot(CGRectGetMidX(caret) - _touchPoint.x, CGRectGetMidY(caret) - _touchPoint.y);
        };
        movesStart = distance(downstream(start)) <= distance(upstream(end));
    }

    return movesStart ? end : start;
}

- (void)autoscrollerDragDidEnd:(ATRSelectionAutoscroller *)autoscroller {
    _scrolledSinceMove = NO;

    if (_scrolledRange.location != NSNotFound) {
        _scrolledRange = kNoRange;
        [self updateDisplayedSelection];
    }
}

- (void)autoscroller:(ATRSelectionAutoscroller *)autoscroller didScrollUnderPoint:(CGPoint)point {
    if (!_layout || !_inputRange || _shownRange.location == NSNotFound) {
        return;
    }

    if (!_knowsCaretOffset) {
        // The caret stays as far from the finger as the system put it. While
        // the finger moves up, the caret lags one move behind it.
        CGFloat current = _queriedPoint.y - _fingerPoint.y;
        CGFloat previous = _queriedPoint.y - _previousFingerPoint.y;
        _knowsCaretOffset = YES;
        _caretOffset = CGPointMake(
            _queriedPoint.x - _fingerPoint.x,
            std::abs(previous) < std::abs(current) ? previous : current
        );
    }

    _scrolledSinceMove = YES;
    CGPoint caretPoint = CGPointMake(point.x + _caretOffset.x, point.y + _caretOffset.y);
    NSUInteger offset = [_layout closestPositionToPoint:caretPoint].offset;
    NSUInteger anchor = [self dragAnchor];

    // The two handles never meet.
    if (offset != anchor) {
        NSUInteger location = std::min(anchor, offset);
        _scrolledRange = NSMakeRange(location, std::max(anchor, offset) - location);
        [self updateDisplayedSelection];
    }
}

- (void)scrollRangeToVisible:(NSRange)range animated:(BOOL)animated {
    UIScrollView *scrollView = [ATRSelectionAutoscroller scrollViewEnclosing:self];

    if (!_layout || !scrollView || range.location == NSNotFound) {
        return;
    }

    CGRect rect = [_layout caretRectForPosition:downstream(range.location)];
    CGRect end = [_layout caretRectForPosition:range.length > 0 ? upstream(NSMaxRange(range)) : downstream(range.location)];
    CGRect whole = CGRectUnion(rect, end);
    UIEdgeInsets inset = scrollView.adjustedContentInset;
    CGRect visible = UIEdgeInsetsInsetRect(scrollView.bounds, inset);

    if (CGRectGetHeight(whole) <= CGRectGetHeight(visible) && CGRectGetWidth(whole) <= CGRectGetWidth(visible)) {
        rect = whole;
    }

    rect = [scrollView convertRect:rect fromView:self];

    // How far to move so that [low, high] lies in the visible part, without
    // passing the ends of the content. Not scrollRectToVisible:, which does
    // nothing when the content size has no width, as is common when Auto
    // Layout only sets the height.
    auto adjusted = [](CGFloat offset, CGFloat low, CGFloat high, CGFloat visibleLow, CGFloat visibleHigh, CGFloat least, CGFloat most) {
        CGFloat distance = low < visibleLow ? low - visibleLow : std::max<CGFloat>(high - visibleHigh, 0);
        return distance == 0 ? offset : std::clamp(offset + distance, least, std::max(least, most));
    };
    CGPoint offset = scrollView.contentOffset;
    CGSize content = scrollView.contentSize;
    CGPoint target = CGPointMake(
        adjusted(offset.x, CGRectGetMinX(rect), CGRectGetMaxX(rect), CGRectGetMinX(visible), CGRectGetMaxX(visible),
                 -inset.left, content.width + inset.right - CGRectGetWidth(scrollView.bounds)),
        adjusted(offset.y, CGRectGetMinY(rect), CGRectGetMaxY(rect), CGRectGetMinY(visible), CGRectGetMaxY(visible),
                 -inset.top, content.height + inset.bottom - CGRectGetHeight(scrollView.bounds))
    );

    if (!CGPointEqualToPoint(target, offset)) {
        [scrollView setContentOffset:target animated:animated];
    }
}

#pragma mark - Actions

- (NSRange)visibleRange {
    return _layout ? _layout.visibleRange : NSMakeRange(0, 0);
}

- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (action == @selector(copy:)) {
        return _selectedRange.length > 0 && [_layout copyTextInRange:_selectedRange].length > 0;
    }

    if (action == @selector(selectAll:)) {
        NSRange all = [self visibleRange];
        return all.length > 0 && !NSEqualRanges(all, _selectedRange);
    }

    return [super canPerformAction:action withSender:sender];
}

- (void)copy:(id)sender {
    if (_layout && _selectedRange.length > 0) {
        UIPasteboard.generalPasteboard.string = [_layout copyTextInRange:_selectedRange];
    }
}

// Choosing Select All closes the menu; UITextView then shows it again for the
// new selection. It does the same for Command-A, which sends the same command,
// but not for a call from code, which has no sender.
- (void)selectAll:(id)sender {
    if ([self applySelection:[self visibleRange]] && sender) {
        [self performSelector:@selector(showPendingEditMenu) withObject:nil afterDelay:kMenuDelay];
    }
}

#pragma mark - Edit menu

- (UIMenu *)editMenuForTextRange:(UITextRange *)textRange
                suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions API_AVAILABLE(ios(16.0)) {
    // A tap on the selection opens the interaction's menu or closes it. The
    // interaction does not know about ours, so after a tap that closed ours it
    // would open its own; an empty menu is not shown.
    if (_closedMenuSinceTouch && !_movedSinceTouch && NSEqualRanges(_selectedRange, _touchedSelection)) {
        _closedMenuSinceTouch = NO;
        return [UIMenu menuWithChildren:@[]];
    }

    return [_selectionDelegate selectionView:self editMenuForRange:_selectedRange suggestedActions:suggestedActions];
}

- (void)editMenuInteraction:(UIEditMenuInteraction *)interaction
    willDismissMenuForConfiguration:(UIEditMenuConfiguration *)configuration
                           animator:(id<UIEditMenuInteractionAnimating>)animator API_AVAILABLE(ios(16.0)) {
    _closedMenuSinceTouch = YES;
}

- (UIMenu *)editMenuInteraction:(UIEditMenuInteraction *)interaction
           menuForConfiguration:(UIEditMenuConfiguration *)configuration
               suggestedActions:(NSArray<UIMenuElement *> *)suggestedActions API_AVAILABLE(ios(16.0)) {
    return [_selectionDelegate selectionView:self editMenuForRange:_selectedRange suggestedActions:suggestedActions];
}

- (CGRect)editMenuInteraction:(UIEditMenuInteraction *)interaction
   targetRectForConfiguration:(UIEditMenuConfiguration *)configuration API_AVAILABLE(ios(16.0)) {
    return [self editMenuRect];
}

// The part of the selection that can be seen, so the menu never points off
// the screen.
- (CGRect)editMenuRect {
    CGRect start = [_layout caretRectForPosition:downstream(_selectedRange.location)];
    CGRect end = [_layout caretRectForPosition:upstream(NSMaxRange(_selectedRange))];
    CGRect rect = CGRectUnion(start, end);

    // The start and end of several lines say nothing about their width.
    if (CGRectGetMinY(end) > CGRectGetMinY(start)) {
        rect.origin.x = 0;
        rect.size.width = CGRectGetWidth(self.bounds);
    }

    CGRect visible = CGRectIntersection(rect, [ATRSelectionAutoscroller visibleRegionOfView:self]);
    return CGRectIsNull(visible) ? rect : visible;
}

- (BOOL)showEditMenu {
    if (_selectedRange.length == 0 || !_layout || _suspended || !self.window) {
        return NO;
    }

    // The menu's actions go to the first responder.
    if (!self.isFirstResponder && ![self becomeFirstResponder]) {
        return NO;
    }

    [self showSelection];

    if (@available(iOS 16.0, *)) {
        UIEditMenuInteraction *interaction = _editMenuInteraction;

        if (!interaction) {
            interaction = [[UIEditMenuInteraction alloc] initWithDelegate:self];
            _editMenuInteraction = interaction;
            [self addInteraction:interaction];
        }

        CGRect rect = [self editMenuRect];
        CGPoint point = CGPointMake(CGRectGetMidX(rect), CGRectGetMinY(rect));
        [interaction presentEditMenuWithConfiguration:[UIEditMenuConfiguration configurationWithIdentifier:nil
                                                                                               sourcePoint:point]];
    } else {
        [UIMenuController.sharedMenuController showMenuFromView:self rect:[self editMenuRect]];
    }

    return YES;
}

- (void)showPendingEditMenu {
    if (self.isFirstResponder) {
        [self showEditMenu];
    }
}

- (void)cancelPendingEditMenu {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showPendingEditMenu) object:nil];
}

- (void)hideEditMenu {
    [self cancelPendingEditMenu];

    if (@available(iOS 16.0, *)) {
        for (id<UIInteraction> interaction in self.interactions) {
            if ([interaction isKindOfClass:UIEditMenuInteraction.class]) {
                [(UIEditMenuInteraction *)interaction dismissMenu];
            }
        }
    } else if (self.isFirstResponder) {
        [UIMenuController.sharedMenuController hideMenuFromView:self];
    }
}

#pragma mark - UITextInput: text

- (BOOL)hasText {
    return [self visibleRange].length > 0;
}

- (BOOL)isEditable {
    return NO;
}

- (NSString *)textInRange:(UITextRange *)range {
    return [_layout.document textInRange:ATRRangeOf(range)] ?: @"";
}

- (void)insertText:(NSString *)text {}
- (void)deleteBackward {}
- (void)replaceRange:(UITextRange *)range withText:(NSString *)text {}
- (void)setMarkedText:(NSString *)markedText selectedRange:(NSRange)selectedRange {}
- (void)unmarkText {}

- (UITextRange *)markedTextRange {
    return nil;
}

#pragma mark - UITextInput: selection

- (UITextRange *)selectedTextRange {
    return _inputRange;
}

// Only the text input system sets this.
- (void)setSelectedTextRange:(UITextRange *)selectedTextRange {
    ATRInputRange *requested = (ATRInputRange *)selectedTextRange;
    NSRange range = requested ? ATRRangeOf(requested) : kNoRange;

    if (range.length > 0 && _scrolledRange.location != NSNotFound) {
        range = _scrolledRange;
        requested = [ATRInputRange rangeWithRange:range];
        _scrolledRange = kNoRange;
    }

    if (!requested || !_layout || range.length == 0) {
        _inputRange = requested;
        range = kNoRange;
    } else {
        NSRange widened = [_layout selectableRangeForRange:range];
        BOOL changed = !NSEqualRanges(widened, ATRRangeOf(selectedTextRange));

        if (changed) {
            [_inputDelegate selectionWillChange:self];
        }

        _inputRange = changed ? [ATRInputRange rangeWithRange:widened] : requested;
        range = widened.length > 0 ? widened : kNoRange;

        if (changed) {
            [_inputDelegate selectionDidChange:self];
        }
    }

    if (!NSEqualRanges(range, _selectedRange)) {
        [self cancelPendingEditMenu];
        _selectedRange = range;
        [_selectionDelegate selectionViewDidChangeSelection:self];
    }
}

#pragma mark - UITextInput: positions

- (NSUInteger)endOffset {
    return NSMaxRange([self visibleRange]);
}

- (UITextPosition *)beginningOfDocument {
    return [ATRInputPosition positionWithOffset:0];
}

- (UITextPosition *)endOfDocument {
    return [ATRInputPosition positionWithPosition:upstream([self endOffset])];
}

- (UITextRange *)textRangeFromPosition:(UITextPosition *)fromPosition toPosition:(UITextPosition *)toPosition {
    return [ATRInputRange rangeFromPosition:(ATRInputPosition *)fromPosition toPosition:(ATRInputPosition *)toPosition];
}

- (UITextPosition *)positionFromPosition:(UITextPosition *)position offset:(NSInteger)offset {
    NSInteger target = static_cast<NSInteger>(ATROffsetOf(position)) + offset;

    if (target < 0 || target > static_cast<NSInteger>([self endOffset])) {
        return nil;
    }

    return offset == 0 ? position : [ATRInputPosition positionWithOffset:target];
}

- (UITextPosition *)positionFromPosition:(UITextPosition *)position
                             inDirection:(UITextLayoutDirection)direction
                                  offset:(NSInteger)offset {
    ATRInputPosition *current = (ATRInputPosition *)position;

    if (offset < 0) {
        return nil;
    }

    if (direction == UITextLayoutDirectionUp || direction == UITextLayoutDirectionDown) {
        return [self positionFromPosition:current linesDown:direction == UITextLayoutDirectionDown ? offset : -offset];
    }

    BOOL forward = [self isForward:direction atOffset:current.position.offset];

    for (NSInteger step = 0; step < offset; ++step) {
        NSRange character = [self characterAtOffset:current.position.offset forward:forward];

        if (character.location == NSNotFound) {
            return step == 0 ? nil : current;
        }

        current = [ATRInputPosition positionWithOffset:forward ? NSMaxRange(character) : character.location];
    }

    return current;
}

// Keeps the horizontal place; past the first or last line, goes to the start
// or end of the text, as system text views do.
- (ATRInputPosition *)positionFromPosition:(ATRInputPosition *)position linesDown:(NSInteger)count {
    NSUInteger line = [_layout lineIndexContainingPosition:position.position];

    if (!_layout || line == NSNotFound || count == 0) {
        return position;
    }

    NSInteger target = static_cast<NSInteger>(line) + count;

    if (target < 0) {
        return [ATRInputPosition positionWithOffset:0];
    }

    if (target >= static_cast<NSInteger>(_layout.lineCount)) {
        return [ATRInputPosition positionWithPosition:upstream([self endOffset])];
    }

    CGFloat x = CGRectGetMinX([_layout caretRectForPosition:position.position]);
    CGRect frame = [_layout lineAtIndex:target].frame;
    return [ATRInputPosition positionWithPosition:[_layout closestPositionToPoint:CGPointMake(x, CGRectGetMidY(frame))]];
}

- (NSRange)characterAtOffset:(NSUInteger)offset forward:(BOOL)forward {
    if (!_layout || (forward ? offset >= [self endOffset] : offset == 0)) {
        return kNoRange;
    }

    return [_layout rangeEnclosingIndex:forward ? offset : offset - 1 granularity:ATRTextGranularityCharacter];
}

- (BOOL)isForward:(UITextDirection)direction atOffset:(NSUInteger)offset {
    BOOL rightToLeft = _layout && [_layout writingDirectionAtIndex:offset] == ATRWritingDirectionRightToLeft;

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

- (NSComparisonResult)comparePosition:(UITextPosition *)position toPosition:(UITextPosition *)other {
    NSUInteger first = ATROffsetOf(position);
    NSUInteger second = ATROffsetOf(other);
    return first < second ? NSOrderedAscending : first > second ? NSOrderedDescending : NSOrderedSame;
}

- (NSInteger)offsetFromPosition:(UITextPosition *)from toPosition:(UITextPosition *)toPosition {
    return static_cast<NSInteger>(ATROffsetOf(toPosition)) - static_cast<NSInteger>(ATROffsetOf(from));
}

- (id<UITextInputTokenizer>)tokenizer {
    if (!_tokenizer) {
        _tokenizer = [[ATRTextInputTokenizer alloc] initWithSelectionView:self];
    }

    return _tokenizer;
}

- (UITextPosition *)positionWithinRange:(UITextRange *)range farthestInDirection:(UITextLayoutDirection)direction {
    return [self isForward:direction atOffset:ATROffsetOf(range.start)] ? range.end : range.start;
}

- (UITextRange *)characterRangeByExtendingPosition:(UITextPosition *)position
                                       inDirection:(UITextLayoutDirection)direction {
    NSUInteger offset = ATROffsetOf(position);
    NSRange character = [self characterAtOffset:offset forward:[self isForward:direction atOffset:offset]];
    return character.location == NSNotFound ? nil : [ATRInputRange rangeWithRange:character];
}

- (NSWritingDirection)baseWritingDirectionForPosition:(UITextPosition *)position
                                          inDirection:(UITextStorageDirection)direction {
    BOOL rightToLeft = _layout
        && [_layout writingDirectionAtIndex:ATROffsetOf(position)] == ATRWritingDirectionRightToLeft;
    return rightToLeft ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
}

- (void)setBaseWritingDirection:(NSWritingDirection)writingDirection forRange:(UITextRange *)range {}

#pragma mark - UITextInput: geometry

- (UIView *)textInputView {
    return self;
}

- (CGRect)caretRectForPosition:(UITextPosition *)position {
    return _layout ? [_layout caretRectForPosition:((ATRInputPosition *)position).position] : CGRectZero;
}

- (CGRect)firstRectForRange:(UITextRange *)range {
    ATRTextPosition start = downstream(ATROffsetOf(range.start));

    if (!_layout) {
        return CGRectZero;
    }

    CGRect caret = [_layout caretRectForPosition:start];
    CGFloat middle = CGRectGetMidY(caret);
    // Any rect of the first line; bidirectional text can have several.
    NSArray<NSValue *> *rects = [_layout selectionRectsForRange:ATRRangeOf(range) minY:middle maxY:middle + 0.01];
    CGRect result = CGRectNull;

    for (NSValue *value in rects) {
        ATRSelectionRect rect = {};
        [value getValue:&rect size:sizeof(rect)];
        result = CGRectUnion(result, rect.rect);
    }

    return CGRectIsNull(result) ? caret : result;
}

- (NSArray<UITextSelectionRect *> *)selectionRectsForRange:(UITextRange *)range {
    NSRange characters = ATRRangeOf(range);

    if (!_layout || characters.length == 0) {
        return @[];
    }

    // While a handle is dragged the range is not widened yet, but it is shown
    // as it will be.
    _shownRange = characters;
    characters = _scrolledRange.location != NSNotFound ? _scrolledRange : characters;
    characters = [_layout selectableRangeForRange:characters];

    if (characters.length == 0) {
        return @[];
    }

    CGRect region = CGRectInfinite;

    if (@available(iOS 17.0, *)) {
        if (_limitsRectsToVisibleRegion) {
            region = [ATRSelectionAutoscroller visibleRegionOfView:self];
            region = CGRectIsNull(region) ? CGRectZero : CGRectInset(region, 0, -CGRectGetHeight(region));
        }
    }

    _coveredRegion = region;
    return [ATRInputSelectionRect rectsForRange:characters inLayout:_layout region:region];
}

- (void)updateVisibleRegion {
    if (!_limitsRectsToVisibleRegion || _selectedRange.length == 0 || CGRectIsInfinite(_coveredRegion)) {
        return;
    }

    CGRect visible = [ATRSelectionAutoscroller visibleRegionOfView:self];

    if (!CGRectIsNull(visible) && !CGRectContainsRect(_coveredRegion, visible)) {
        if (@available(iOS 17.0, *)) {
            [[self displayInteraction] setNeedsSelectionUpdate];
        }
    }
}

- (UITextPosition *)closestPositionToPoint:(CGPoint)point {
    if (_scrolledSinceMove) {
        point.y = _autoscroller.dragPoint.y + _caretOffset.y;
    }

    _queriedPoint = point;
    _queriedSinceMoved |= _movedSinceTouch;
    return _layout ? [ATRInputPosition positionWithPosition:[_layout closestPositionToPoint:point]]
                   : [ATRInputPosition positionWithOffset:0];
}

- (UITextPosition *)closestPositionToPoint:(CGPoint)point withinRange:(UITextRange *)range {
    ATRInputPosition *position = (ATRInputPosition *)[self closestPositionToPoint:point];

    if ([self comparePosition:position toPosition:range.start] == NSOrderedAscending) {
        return range.start;
    }

    return [self comparePosition:position toPosition:range.end] == NSOrderedDescending ? range.end : position;
}

- (UITextRange *)characterRangeAtPoint:(CGPoint)point {
    NSUInteger index = _layout ? [_layout characterIndexAtPoint:point] : NSNotFound;

    if (index == NSNotFound) {
        return nil;
    }

    return [ATRInputRange rangeWithRange:[_layout rangeEnclosingIndex:index granularity:ATRTextGranularityCharacter]];
}

@end

#endif
