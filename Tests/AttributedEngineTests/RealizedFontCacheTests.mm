// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#import "ATRDocument+Internal.h"
#import "ATRDocumentBuilder.h"

namespace {

ATRFontSpec *spec(double size, double width) {
    ATRFontSpecValues values = {};
    values.fields = ATRFontSpecFieldSize | ATRFontSpecFieldWidth;
    values.size = size;
    values.width = width;
    values.matchesFallbackWidth = YES;
    return [[ATRFontSpec alloc] initWithValues:values font:nil variations:nil];
}

// One paragraph in a fresh spec object each time, as every lowering makes.
ATRDocument *document(double size, double width) {
    ATRDocumentBuilder *builder = [[ATRDocumentBuilder alloc] init];
    ATRTextStyle style = {};
    style.fields = ATRTextStyleFieldFont;
    style.font = [builder registerFontSpec:spec(size, width)];
    [builder beginParagraph:ATRParagraphStyle{} textStyle:style];
    [builder appendText:@"Quality 质量"];
    [builder endParagraph];
    return [builder finish];
}

ATRTextEnvironment environment(ATRContentSizeCategory category) {
    ATRTextEnvironment result = ATRTextEnvironmentDefault;
    result.contentSizeCategory = category;
    return result;
}

} // namespace

@interface RealizedFontCacheTests : XCTestCase
@end

@implementation RealizedFontCacheTests

// Measuring many texts makes many documents; equal specs must not create
// their fonts and fallbacks again.
- (void)testDocumentsWithEqualSpecsShareFontsAndFallbacks {
    auto first = [document(17, 80) fontTableForEnvironment:ATRTextEnvironmentDefault];
    auto second = [document(17, 80) fontTableForEnvironment:ATRTextEnvironmentDefault];
    XCTAssertEqual(first->font(0), second->font(0));
    XCTAssertEqual(first->fallbacksFor(0).first, second->fallbacksFor(0).first);
    XCTAssertTrue(first->base(0) != nullptr);

    auto other = [document(17, 70) fontTableForEnvironment:ATRTextEnvironmentDefault];
    XCTAssertNotEqual(first->font(0), other->font(0));
    XCTAssertNotEqual(first->fallbacksFor(0).first, other->fallbacksFor(0).first);
}

- (void)testTheEnvironmentIsPartOfTheKey {
    ATRDocument *shared = document(17, 80);
    auto regular = [shared fontTableForEnvironment:ATRTextEnvironmentDefault];
    auto larger = [shared fontTableForEnvironment:environment(ATRContentSizeCategoryExtraExtraExtraLarge)];
    // A fixed size reads the same in every environment, but each environment
    // keeps its own entry, as text styles would differ.
    XCTAssertEqualWithAccuracy(CTFontGetSize(regular->font(0)), CTFontGetSize(larger->font(0)), 0.001);
    XCTAssertEqual(regular->font(0), [document(17, 80) fontTableForEnvironment:ATRTextEnvironmentDefault]->font(0));
}

@end
