// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#import "ATRDocumentBuilder.h"
#import "ATRRenderSnapshot.h"

#include "atr/resolve/Interpolate.hpp"

namespace {

ATRFontSpec *systemSpec(double size, double weight, ATRFontDesign design = ATRFontDesignDefault) {
    ATRFontSpecValues values = {};
    values.fields = ATRFontSpecFieldSize | ATRFontSpecFieldWeight;
    values.size = size;
    values.weight = weight;
    values.design = design;
    values.matchesFallbackWidth = YES;
    return [[ATRFontSpec alloc] initWithValues:values font:nil variations:nil];
}

// "Plain " in the paragraph's font, then `tail` in `spec` and `color`.
ATRDocument *makeDocument(NSString *tail, ATRFontSpec *spec, ATRPlatformColor *color, double tracking = 0) {
    ATRDocumentBuilder *builder = [[ATRDocumentBuilder alloc] init];
    ATRTextStyle paragraph = {};
    paragraph.fields = ATRTextStyleFieldFont;
    paragraph.font = [builder registerFontSpec:systemSpec(17, 400)];
    [builder beginParagraph:ATRParagraphStyle{} textStyle:paragraph];
    [builder appendText:@"Plain "];
    ATRTextStyle span = {};
    span.fields = ATRTextStyleFieldFont | ATRTextStyleFieldForeground | ATRTextStyleFieldTracking;
    span.font = [builder registerFontSpec:spec];
    span.foreground = {ATRFillKindColor, [builder registerColor:color]};
    span.tracking = tracking;
    [builder pushSpan:span interaction:ATRNoInteraction];
    [builder appendText:tail];
    [builder popSpan];
    [builder endParagraph];
    return [builder finish];
}

ATRTextLayout *layout(ATRDocument *document) {
    return [document layoutWithContainer:{INFINITY, INFINITY, 0, ATRLineHeightModeTypographic}
                             environment:ATRTextEnvironmentDefault
                         truncationToken:nil
                  attachmentContentSizes:nil
                          previousLayout:nil];
}

ATRPlatformColor *rgb(CGFloat red, CGFloat green, CGFloat blue) {
#if TARGET_OS_OSX
    return [NSColor colorWithSRGBRed:red green:green blue:blue alpha:1];
#else
    return [UIColor colorWithRed:red green:green blue:blue alpha:1];
#endif
}

} // namespace

@interface InterpolationTests : XCTestCase
@end

@implementation InterpolationTests

- (void)testStylesAreCutAtEitherDocumentsBoundaries {
    atr::DocumentBuilder first;
    atr::TextStyle light;
    light.tracking = 0;
    first.beginParagraph({}, {});
    first.appendText(u"abcd", 4);
    first.endParagraph();
    std::shared_ptr<const atr::Document> a;
    first.finish(a);

    atr::DocumentBuilder second;
    atr::TextStyle tracked;
    tracked.tracking = 1;
    tracked.kern = 2;
    second.beginParagraph({}, {});
    second.appendText(u"ab", 2);
    second.pushSpan(tracked, atr::kNoInteraction);
    second.appendText(u"cd", 2);
    second.popSpan();
    second.endParagraph();
    std::shared_ptr<const atr::Document> b;
    second.finish(b);

    auto result = atr::interpolateStyles(atr::resolve(*a), atr::resolve(*b), 0.25, 10);
    XCTAssertTrue(result.has_value());
    const auto &runs = result->resolved.paragraphs.at(0).runs;
    XCTAssertEqual(runs.size(), 2u);
    XCTAssertEqual(runs[1].location, 2u);
    const atr::ResolvedTextStyle &style = result->resolved.styles.at(runs[1].style);
    XCTAssertEqual(style.tracking, 0.25);
    XCTAssertEqual(style.kern, 0.5);
    // Both sides use the root label color: one blended pair, numbered after
    // the target's colors.
    XCTAssertEqual(style.foreground.index, 10);
    XCTAssertEqual(result->colors.size(), 1u);
}

- (void)testDifferentTextCannotBeInterpolated {
    ATRDocument *a = makeDocument(@"JPEG", systemSpec(17, 400), rgb(1, 0, 0));
    ATRDocument *b = makeDocument(@"HEIC", systemSpec(17, 590), rgb(0, 0, 1));
    XCTAssertFalse([ATRTextLayout canInterpolateFromDocument:a toDocument:b environment:ATRTextEnvironmentDefault]);
    XCTAssertNil([ATRTextLayout layoutInterpolatingFrom:layout(a) to:layout(b) progress:0.5]);
}

- (void)testAnotherDesignCannotBeInterpolated {
    ATRDocument *a = makeDocument(@"JPEG", systemSpec(17, 400), rgb(1, 0, 0));
    ATRDocument *b = makeDocument(@"JPEG", systemSpec(17, 400, ATRFontDesignRounded), rgb(1, 0, 0));
    XCTAssertFalse([ATRTextLayout canInterpolateFromDocument:a toDocument:b environment:ATRTextEnvironmentDefault]);
}

- (void)testWeightSizeTrackingAndColorMoveBetweenTheEnds {
    ATRDocument *a = makeDocument(@"JPEG", systemSpec(17, 400), rgb(1, 0, 0));
    ATRDocument *b = makeDocument(@"JPEG", systemSpec(21, 600), rgb(0, 0, 1), 1);
    XCTAssertTrue([ATRTextLayout canInterpolateFromDocument:a toDocument:b environment:ATRTextEnvironmentDefault]);

    ATRTextLayout *from = layout(a);
    ATRTextLayout *to = layout(b);
    ATRTextLayout *middle = [ATRTextLayout layoutInterpolatingFrom:from to:to progress:0.5];
    XCTAssertNotNil(middle);
    XCTAssertGreaterThan(middle.size.width, from.size.width);
    XCTAssertLessThan(middle.size.width, to.size.width);

    NSString *fonts = [middle.document fontTableDumpForEnvironment:ATRTextEnvironmentDefault];
    XCTAssertTrue([fonts containsString:@" 19 "], @"%@", fonts);
    XCTAssertTrue([fonts containsString:@"wght=500"], @"%@", fonts);

    ATRPlatformColor *blended = [middle.document colorAtIndex:middle.document.colorCount - 1];
#if TARGET_OS_OSX
    __block CGFloat red = 0, blue = 0;
    [[NSAppearance appearanceNamed:NSAppearanceNameAqua] performAsCurrentDrawingAppearance:^{
        NSColor *resolved = [NSColor colorWithCGColor:blended.CGColor];
        resolved = [resolved colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        red = resolved.redComponent;
        blue = resolved.blueComponent;
    }];
    XCTAssertEqualWithAccuracy(red, 0.5, 0.01);
    XCTAssertEqualWithAccuracy(blue, 0.5, 0.01);
#else
    CGFloat red = 0, green = 0, blue = 0, alpha = 0;
    [[blended resolvedColorWithTraitCollection:[UITraitCollection traitCollectionWithUserInterfaceStyle:UIUserInterfaceStyleLight]]
        getRed:&red green:&green blue:&blue alpha:&alpha];
    XCTAssertEqualWithAccuracy(red, 0.5, 0.01);
    XCTAssertEqualWithAccuracy(blue, 0.5, 0.01);
#endif

    // The ends match the documents themselves.
    XCTAssertNotNil([ATRTextLayout layoutInterpolatingFrom:from to:to progress:0]);
    XCTAssertEqualWithAccuracy([ATRTextLayout layoutInterpolatingFrom:from to:to progress:0].size.width, from.size.width, 0.01);
    XCTAssertEqualWithAccuracy([ATRTextLayout layoutInterpolatingFrom:from to:to progress:1].size.width, to.size.width, 0.01);

    // An interpolated layout can be a source itself, as when a running
    // animation is retargeted.
    XCTAssertNotNil([ATRTextLayout layoutInterpolatingFrom:middle to:from progress:0.5]);

    ATRRenderSnapshot *snapshot = [[ATRRenderSnapshot alloc] initWithLayout:middle
                                                                 appearance:nil
                                                                     images:@{}
                                                gradientsIncludeColorGlyphs:NO];
    CGImageRef image = [snapshot newImageForRect:CGRectMake(0, 0, middle.size.width, middle.size.height) scale:2];
    XCTAssertTrue(image != NULL);
    CGImageRelease(image);
}

// The Demo's "tap to narrow": the Chinese fallback must look the same at
// either end as in the documents themselves, or the first frame jumps.
- (void)testFallbackTextMatchesTheEnds {
    ATRFontSpecValues wide = {};
    wide.fields = ATRFontSpecFieldSize | ATRFontSpecFieldWeight | ATRFontSpecFieldWidth;
    wide.size = 22;
    wide.weight = 510;
    wide.width = 100;
    wide.matchesFallbackWidth = YES;
    ATRFontSpecValues narrow = wide;
    narrow.width = 60;
    ATRPlatformColor *black = rgb(0, 0, 0);
    ATRTextLayout *from = layout(makeDocument(@"Tap to narrow · 点按收窄", [[ATRFontSpec alloc] initWithValues:wide font:nil variations:nil], black));
    ATRTextLayout *to = layout(makeDocument(@"Tap to narrow · 点按收窄", [[ATRFontSpec alloc] initWithValues:narrow font:nil variations:nil], black, -0.4));
    XCTAssertGreaterThan(from.size.width, to.size.width + 10);

    for (double progress : {0.0, 1e-6, 1.0}) {
        ATRTextLayout *at = [ATRTextLayout layoutInterpolatingFrom:from to:to progress:progress];
        ATRTextLayout *end = progress < 0.5 ? from : to;
        XCTAssertEqualWithAccuracy(at.size.width, end.size.width, 0.05, @"progress %g", progress);
        XCTAssertEqualObjects([at.document fontTableDumpForEnvironment:ATRTextEnvironmentDefault],
                              [end.document fontTableDumpForEnvironment:ATRTextEnvironmentDefault], @"progress %g", progress);
    }
}

@end
