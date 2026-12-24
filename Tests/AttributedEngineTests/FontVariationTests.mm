// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import <XCTest/XCTest.h>

#include "atr/font/FontVariations.hpp"
#include "atr/layout/Layout.hpp"

#include <string>

namespace {

// The system font's variation-free descriptor, as ATRRealizeFont keeps it.
atr::CFRef<CTFontDescriptorRef> systemBase(double size) {
    auto font = atr::CFRef<CTFontRef>::adopt(CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, size, nullptr));
    return atr::CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(font.get()));
}

atr::CFRef<CTFontRef> systemFont(double size, const atr::Variations &variations = {}) {
    return atr::createFont(systemBase(size).get(), size, variations);
}

double latinAdvance(CTFontRef font) {
    const UniChar text[] = {'n', 'a', 'r', 'r', 'o', 'w'};
    CGGlyph glyphs[6] = {};
    CTFontGetGlyphsForCharacters(font, text, glyphs, 6);
    return CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, glyphs, nullptr, 6);
}

atr::CFRef<CTFontRef> fallbackFor(CTFontRef base, const char16_t *text) {
    std::u16string value(text);
    auto string = atr::CFRef<CFStringRef>::adopt(CFStringCreateWithCharacters(
        nullptr,
        reinterpret_cast<const UniChar *>(value.data()),
        static_cast<CFIndex>(value.size())
    ));
    return atr::CFRef<CTFontRef>::adopt(CTFontCreateForString(base, string.get(), CFRangeMake(0, value.size())));
}

std::shared_ptr<const atr::Layout> layoutText(
    const std::u16string &text,
    const atr::TextStyle &style,
    const atr::FontTable &fonts
) {
    atr::DocumentBuilder builder;
    builder.beginParagraph({}, style);
    builder.appendText(text.data(), text.size());
    builder.endParagraph();
    std::shared_ptr<const atr::Document> document;
    builder.finish(document);
    atr::ResolvedDocument resolved = atr::resolve(*document);
    return atr::computeLayout(*document, resolved, fonts, atr::Container{});
}

CTFontRef runFont(const atr::LineRun &run) {
    return static_cast<CTFontRef>(CFDictionaryGetValue(CTRunGetAttributes(run.run.get()), kCTFontAttributeName));
}

std::string postScriptName(CTFontRef font) {
    auto name = atr::CFRef<CFStringRef>::adopt(CTFontCopyPostScriptName(font));
    return [(__bridge NSString *)name.get() UTF8String];
}

double weightTraitOf(CTFontRef font) {
    auto traits = atr::CFRef<CFDictionaryRef>::adopt(CTFontCopyTraits(font));
    return [((__bridge NSDictionary *)traits.get())[(__bridge id)kCTFontWeightTrait] doubleValue];
}

} // namespace

@interface FontVariationTests : XCTestCase
@end

@implementation FontVariationTests

- (void)testQuantizationSnapsToTheGrid {
    XCTAssertEqual(atr::quantizeWeight(590.3), 590.5);
    XCTAssertEqual(atr::quantizeWeight(590.2), 590);
    XCTAssertEqualWithAccuracy(atr::quantizeWidth(72.53), 72.5, 1e-9);
    XCTAssertEqualWithAccuracy(atr::quantizeSize(15.26), 15.3, 1e-9);
}

- (void)testCreateFontSetsAndKeepsVariations {
    auto font = systemFont(17, {{atr::axis::weight, 590}, {atr::axis::width, 72.5}});
    XCTAssertEqual(atr::variationValue(font.get(), atr::axis::weight), 590);
    XCTAssertEqual(atr::variationValue(font.get(), atr::axis::width), 72.5);

    // A later variation goes on top of the descriptor's own.
    auto descriptor = atr::CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(font.get()));
    auto heavier = atr::createFont(descriptor.get(), 17, {{atr::axis::weight, 700}});
    XCTAssertEqual(atr::variationValue(heavier.get(), atr::axis::weight), 700);
    XCTAssertEqual(atr::variationValue(heavier.get(), atr::axis::width), 72.5);
}

// CoreText clamps out-of-range values itself, so the engine does not.
- (void)testOutOfRangeValuesAreClampedByCoreText {
    auto font = systemFont(17, {{atr::axis::width, 10}, {atr::axis::weight, 5000}});
    XCTAssertEqual(atr::variationValue(font.get(), atr::axis::width), 30);
    XCTAssertEqual(atr::variationValue(font.get(), atr::axis::weight), 1000);
}

- (void)testSystemFontAxisRanges {
    auto font = systemFont(17);
    auto width = atr::axisRange(font.get(), atr::axis::width);
    XCTAssertTrue(width.has_value());
    XCTAssertEqual(width->defaultValue, 100);
    XCTAssertFalse(atr::axisRange(font.get(), atr::axis::privateWidth).has_value());
}

// CoreText ignores an axis set to its default on a descriptor that already
// carries another value, so varying again must start from the base.
- (void)testAnAxisGoesBackToItsDefaultFromTheBase {
    auto base = systemBase(22);
    auto standard = systemFont(22, {{atr::axis::weight, 510}});
    auto narrow = systemFont(22, {{atr::axis::width, 60}, {atr::axis::weight, 510}});
    XCTAssertLessThan(latinAdvance(narrow.get()), latinAdvance(standard.get()) - 1);

    auto reset = atr::varyFont(narrow.get(), base.get(), 22, {{atr::axis::width, 100}});
    XCTAssertEqualWithAccuracy(latinAdvance(reset.get()), latinAdvance(standard.get()), 0.01);
    XCTAssertEqual(atr::variationValue(reset.get(), atr::axis::weight), 510);

    // Interpolating toward the narrow font starts exactly at the standard one.
    auto start = atr::interpolateFont(standard.get(), narrow.get(), base.get(), 0);
    XCTAssertEqualWithAccuracy(latinAdvance(start.get()), latinAdvance(standard.get()), 0.01);
}

- (void)testFallbackFollowsWeight {
    auto base = systemFont(17, {{atr::axis::weight, 590}});
    // Variable on every system, unlike the Chinese fallback.
    auto fallback = fallbackFor(base.get(), u"مرحبا");
    auto followed = atr::followVariations(base.get(), systemBase(17).get(), fallback.get(), true);
    XCTAssertEqual(atr::variationValue(followed.get(), atr::axis::weight), 590);
}

// Korean has no variable font on any system.
- (void)testAFallbackMadeOfSeparateFacesUsesTheOneOfTheBaseWeight {
    const std::pair<double, double> weights[] = {{274.315, -0.4}, {400, 0}, {510, 0.23}, {590, 0.3}, {700, 0.4}};

    for (const auto &[weight, trait] : weights) {
        atr::FontTable fonts;
        fonts.defaultFont = systemFont(17);
        fonts.fonts.push_back(systemFont(17, {{atr::axis::weight, weight}}));
        atr::TextStyle style;
        style.font = 0;
        auto layout = layoutText(u"한글", style, fonts);
        CTFontRef font = runFont(layout->lines.at(0).runs.at(0));
        XCTAssertFalse(atr::axisRange(font, atr::axis::weight).has_value());
        XCTAssertEqualWithAccuracy(weightTraitOf(font), trait, 0.01, @"%f", weight);
        XCTAssertEqual(CTFontGetSize(font), 17);
    }
}

- (void)testFaceOfWeightFindsPublicFamiliesByName {
    auto string = atr::CFRef<CFStringRef>::retain(CFSTR("한글"));
    auto regular = atr::CFRef<CTFontRef>::adopt(CTFontCreateWithName(CFSTR("AppleSDGothicNeo-Regular"), 17, nullptr));
    auto bold = atr::faceOfWeight(regular.get(), 700, string.get(), CFRangeMake(0, 2));
    XCTAssertEqual(postScriptName(bold.get()), "AppleSDGothicNeo-Bold");
    XCTAssertEqual(CTFontGetSize(bold.get()), 17);
}

- (void)testFaceOfWeightKeepsAFamilyWithOneFace {
    auto string = atr::CFRef<CFStringRef>::retain(CFSTR("\U0001F600"));
    auto emoji = fallbackFor(systemFont(17).get(), u"\U0001F600");
    auto bold = atr::faceOfWeight(emoji.get(), 700, string.get(), CFRangeMake(0, 2));
    XCTAssertEqual(postScriptName(bold.get()), postScriptName(emoji.get()));
}

- (void)testFallbackFollowsWidthThroughThePrivateAxis {
    auto regular = systemFont(17);
    auto narrow = systemFont(17, {{atr::axis::width, 80}});
    auto fallback = fallbackFor(regular.get(), u"压");
    auto range = atr::axisRange(fallback.get(), atr::axis::privateWidth);

    if (!range) {
        XCTSkip(@"This system's CJK fallback has no private width axis.");
    }

    auto followed = atr::followVariations(narrow.get(), systemBase(17).get(), fallback.get(), true);
    auto value = atr::variationValue(followed.get(), atr::axis::privateWidth);
    XCTAssertTrue(value.has_value());
    XCTAssertLessThan(*value, range->defaultValue);
    XCTAssertGreaterThanOrEqual(*value, range->minimum);

    CGGlyph glyph = 0;
    const UniChar character = 0x538B;
    CTFontGetGlyphsForCharacters(followed.get(), &character, &glyph, 1);
    double narrowed = CTFontGetAdvancesForGlyphs(followed.get(), kCTFontOrientationHorizontal, &glyph, nullptr, 1);
    CTFontGetGlyphsForCharacters(fallback.get(), &character, &glyph, 1);
    double natural = CTFontGetAdvancesForGlyphs(fallback.get(), kCTFontOrientationHorizontal, &glyph, nullptr, 1);
    XCTAssertLessThan(narrowed, natural);

    // Opting out leaves the fallback's width alone.
    auto unmatched = atr::followVariations(narrow.get(), systemBase(17).get(), fallback.get(), false);
    XCTAssertFalse(atr::variationValue(unmatched.get(), atr::axis::privateWidth).has_value());

    // Wider than normal goes the other way.
    auto wide = systemFont(17, {{atr::axis::width, 130}});
    auto widened = atr::followVariations(wide.get(), systemBase(17).get(), fallback.get(), true);
    XCTAssertGreaterThan(*atr::variationValue(widened.get(), atr::axis::privateWidth), range->defaultValue);
}

- (void)testLayoutGivesFallbackRunsTheBaseWeight {
    atr::FontTable fonts;
    fonts.defaultFont = systemFont(17);
    fonts.fonts.push_back(systemFont(17, {{atr::axis::weight, 590}}));
    atr::TextStyle style;
    style.font = 0;
    auto layout = layoutText(u"Hi压缩", style, fonts);
    bool sawFallback = false;

    for (const atr::LineRun &run : layout->lines.at(0).runs) {
        CTFontRef font = runFont(run);

        if (postScriptName(font).find("PingFang") != std::string::npos) {
            sawFallback = true;

            // On iOS 17 PingFang comes as separate faces.
            if (atr::axisRange(font, atr::axis::weight)) {
                XCTAssertEqual(atr::variationValue(font, atr::axis::weight), 590);
            } else {
                XCTAssertEqualWithAccuracy(weightTraitOf(font), 0.3, 0.01);
            }
        }
    }

    XCTAssertTrue(sawFallback);
}

- (void)testFontTableCanTurnOffFallbackWidth {
    atr::FontTable fonts;
    fonts.defaultFont = systemFont(17);
    fonts.fonts.push_back(systemFont(17, {{atr::axis::width, 70}}));
    fonts.matchesFallbackWidth = {false};
    atr::TextStyle style;
    style.font = 0;
    auto layout = layoutText(u"压缩", style, fonts);
    CTFontRef font = runFont(layout->lines.at(0).runs.at(0));
    XCTAssertFalse(atr::variationValue(font, atr::axis::privateWidth).has_value());
    XCTAssertTrue(fonts.matchesWidth(atr::kDefaultFont));
}

- (void)testRefinementsInheritOneByOne {
    atr::DocumentBuilder builder;
    atr::TextStyle paragraph;
    paragraph.font = 0;
    paragraph.fontWidth = 80;
    builder.beginParagraph({}, paragraph);
    builder.appendText(u"a", 1);
    atr::TextStyle selected;
    selected.fontWeight = 590;
    builder.pushSpan(selected, atr::kNoInteraction);
    builder.appendText(u"b", 1);
    atr::TextStyle tracked;
    tracked.tracking = -0.4;
    builder.pushSpan(tracked, atr::kNoInteraction);
    builder.appendText(u"c", 1);
    builder.popSpan();
    builder.popSpan();
    builder.endParagraph();
    builder.beginParagraph({}, {});
    builder.appendText(u"d", 1);
    builder.endParagraph();
    std::shared_ptr<const atr::Document> document;
    XCTAssertEqual(builder.finish(document), atr::BuildStatus::Ok);
    atr::ResolvedDocument resolved = atr::resolve(*document);

    XCTAssertEqualObjects(@(resolved.dump().c_str()), (@"s0 = font=f1 fg=c0\n"
                                                        "s1 = font=f2 fg=c0\n"
                                                        "s2 = font=f2 tracking=-0.4 fg=c0\n"
                                                        "s3 = font=default fg=c0\n"
                                                        "f1 = spec=f0 width=80\n"
                                                        "f2 = spec=f0 weight=590 width=80\n"
                                                        "P0 align=natural direction=leftToRight lineSpacing=0 paragraphSpacing=0 s0\n"
                                                        "  [0,1) s0 \"a\"\n"
                                                        "  [1,1) s1 \"b\"\n"
                                                        "  [2,1) s2 \"c\"\n"
                                                        "P1 align=natural direction=leftToRight lineSpacing=0 paragraphSpacing=0 s3\n"
                                                        "  [0,1) s3 \"d\""));
    // A spec without refinements keeps its own index.
    XCTAssertEqual(resolved.fonts.at(0), (atr::ResolvedFont{0, std::nullopt, std::nullopt, std::nullopt}));
}

- (void)testTrackingWidensTheLine {
    atr::FontTable fonts;
    fonts.defaultFont = systemFont(17);
    auto plain = layoutText(u"Tracking", {}, fonts);
    atr::TextStyle style;
    style.tracking = 2;
    auto tracked = layoutText(u"Tracking", style, fonts);
    XCTAssertGreaterThan(tracked->width, plain->width + 8);
}

@end
