// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#import "ATRDocumentBuilder.h"
#import "ATRTextDisplayView.h"

namespace {

void layoutNow(ATRPlatformView *view) {
#if TARGET_OS_OSX
    [view layoutSubtreeIfNeeded];
#else
    [view layoutIfNeeded];
#endif
}

ATRDocument *document(NSString *text, double weight) {
    ATRDocumentBuilder *builder = [[ATRDocumentBuilder alloc] init];
    ATRFontSpecValues values = {};
    values.fields = ATRFontSpecFieldSize | ATRFontSpecFieldWeight;
    values.size = 24;
    values.weight = weight;
    values.matchesFallbackWidth = YES;
    ATRTextStyle style = {};
    style.fields = ATRTextStyleFieldFont;
    style.font = [builder registerFontSpec:[[ATRFontSpec alloc] initWithValues:values font:nil variations:nil]];
    [builder beginParagraph:{} textStyle:style];
    [builder appendText:text];
    [builder endParagraph];
    return [builder finish];
}

void spin(NSTimeInterval seconds) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

} // namespace

@interface InterpolatingTransitionTests : XCTestCase
@end

@implementation InterpolatingTransitionTests {
#if TARGET_OS_OSX
    NSWindow *_window;
#else
    UIWindow *_window;
#endif
}

- (void)setUp {
#if TARGET_OS_OSX
    _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 600)
                                          styleMask:NSWindowStyleMaskBorderless
                                            backing:NSBackingStoreBuffered
                                              defer:YES];
    _window.releasedWhenClosed = NO;
#else
    _window = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 600)];
    _window.hidden = NO;
#endif
}

- (void)tearDown {
#if TARGET_OS_OSX
    [_window close];
#else
    _window.hidden = YES;
#endif
    _window = nil;
}

- (ATRTextDisplayView *)displayInWindow:(ATRDocument *)document {
    ATRTextDisplayView *display = [[ATRTextDisplayView alloc] initWithFrame:CGRectMake(0, 0, 300, 60)];
    display.document = document;
#if TARGET_OS_OSX
    [_window.contentView addSubview:display];
#else
    [_window addSubview:display];
#endif
    layoutNow(display);
    return display;
}

- (void)set:(ATRDocument *)document
         on:(ATRTextDisplayView *)display
   duration:(NSTimeInterval)duration
   outcomes:(NSMutableArray<NSNumber *> *)outcomes {
    [display setDocument:document
                  layout:nil
              transition:^id<ATRTextTransitionEffect>(id<ATRTextTransitionEffect> running) {
                  ATRInterpolatingTextTransition *effect = [running isKindOfClass:ATRInterpolatingTextTransition.class]
                      ? (ATRInterpolatingTextTransition *)running
                      : [[ATRInterpolatingTextTransition alloc] init];
                  effect.curve = ATRTextAnimationCurveLinear;
                  effect.duration = duration;
                  return effect;
              }
              completion:^(ATRTextTransitionOutcome outcome) {
                  [outcomes addObject:@(outcome)];
              }];
}

- (void)testCurves {
    auto progress = [](ATRTextAnimationCurve curve, double bounce, double elapsed, BOOL *finished) {
        return [ATRInterpolatingTextTransition progressForCurve:curve duration:1 bounce:bounce elapsed:elapsed finished:finished];
    };
    BOOL finished = NO;
    XCTAssertEqualWithAccuracy(progress(ATRTextAnimationCurveLinear, 0, 0.25, &finished), 0.25, 1e-9);
    XCTAssertFalse(finished);
    XCTAssertEqual(progress(ATRTextAnimationCurveLinear, 0, 1, &finished), 1);
    XCTAssertTrue(finished);

    XCTAssertEqualWithAccuracy(progress(ATRTextAnimationCurveEaseInOut, 0, 0.5, nullptr), 0.5, 1e-6);
    XCTAssertLessThan(progress(ATRTextAnimationCurveEaseInOut, 0, 0.25, nullptr), 0.25);

    double previous = 0;

    for (double elapsed = 0.05; elapsed < 1; elapsed += 0.05) {
        double value = progress(ATRTextAnimationCurveSpring, 0, elapsed, nullptr);
        XCTAssertGreaterThanOrEqual(value, previous);
        XCTAssertLessThanOrEqual(value, 1);
        previous = value;
    }

    XCTAssertFalse((progress(ATRTextAnimationCurveSpring, 0, 1.2, &finished), finished));
    XCTAssertEqual(progress(ATRTextAnimationCurveSpring, 0, 1.5, &finished), 1);
    XCTAssertTrue(finished);

    double peak = 0;

    for (double elapsed = 0; elapsed < 1; elapsed += 0.01) {
        double value = progress(ATRTextAnimationCurveSpring, 0.5, elapsed, nullptr);
        peak = value > peak ? value : peak;
    }

    XCTAssertGreaterThan(peak, 1.05);
}

- (void)testSameTextAnimatesAndFinishes {
    ATRTextDisplayView *display = [self displayInWindow:document(@"Format", 400)];
    NSMutableArray<NSNumber *> *outcomes = [NSMutableArray array];
    NSUInteger layers = display.layer.sublayers.count;
    [self set:document(@"Format", 590) on:display duration:0.2 outcomes:outcomes];
    layoutNow(display);

    XCTAssertTrue([display.transitionEffect isKindOfClass:ATRInterpolatingTextTransition.class]);
    XCTAssertEqual(display.layer.sublayers.count, layers + 1);
    spin(0.5);
    XCTAssertEqualObjects(outcomes, @[@(ATRTextTransitionOutcomeFinished)]);
    XCTAssertNil(display.transitionEffect);
    XCTAssertEqual(display.layer.sublayers.count, layers);
}

- (void)testDifferentTextIsReplacedAtOnce {
    ATRTextDisplayView *display = [self displayInWindow:document(@"PNG", 400)];
    NSMutableArray<NSNumber *> *outcomes = [NSMutableArray array];
    [self set:document(@"JPEG", 590) on:display duration:0.2 outcomes:outcomes];
    XCTAssertEqualObjects(outcomes, @[@(ATRTextTransitionOutcomeSkipped)]);
    XCTAssertNil(display.transitionEffect);
}

- (void)testANewTargetCarriesOnFromTheStylesShown {
    ATRTextDisplayView *display = [self displayInWindow:document(@"Width", 400)];
    NSMutableArray<NSNumber *> *first = [NSMutableArray array];
    NSMutableArray<NSNumber *> *second = [NSMutableArray array];
    [self set:document(@"Width", 700) on:display duration:0.3 outcomes:first];
    layoutNow(display);
    spin(0.1);
    id<ATRTextTransitionEffect> running = display.transitionEffect;
    [self set:document(@"Width", 300) on:display duration:0.2 outcomes:second];
    layoutNow(display);

    XCTAssertEqualObjects(first, @[@(ATRTextTransitionOutcomeSuperseded)]);
    XCTAssertEqual(display.transitionEffect, running);
    spin(0.5);
    XCTAssertEqualObjects(second, @[@(ATRTextTransitionOutcomeFinished)]);
}

- (void)testIncompatibleTextInterruptsARunningAnimation {
    ATRTextDisplayView *display = [self displayInWindow:document(@"Size", 400)];
    NSMutableArray<NSNumber *> *first = [NSMutableArray array];
    NSMutableArray<NSNumber *> *second = [NSMutableArray array];
    [self set:document(@"Size", 700) on:display duration:1 outcomes:first];
    layoutNow(display);
    [self set:document(@"Other", 700) on:display duration:1 outcomes:second];

    XCTAssertEqualObjects(first, @[@(ATRTextTransitionOutcomeInterrupted)]);
    XCTAssertEqualObjects(second, @[@(ATRTextTransitionOutcomeSkipped)]);
    XCTAssertNil(display.transitionEffect);
}

@end
