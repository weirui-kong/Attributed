// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextLayout+Internal.h"

#import "ATRDocument+Internal.h"

#include <algorithm>

#include "atr/font/FontVariations.hpp"
#include "atr/resolve/Interpolate.hpp"

#if !__has_feature(objc_arc)
#error "AttributedEngineObjC must be compiled with ARC."
#endif

namespace {

#if TARGET_OS_OSX
NSColor *blendedColor(NSColor *from, NSColor *to, CGFloat t) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        __block NSColor *result = to;
        [appearance performAsCurrentDrawingAppearance:^{
            NSColor *first = [from colorUsingColorSpace:NSColorSpace.extendedSRGBColorSpace];
            NSColor *second = [to colorUsingColorSpace:NSColorSpace.extendedSRGBColorSpace];

            if (first && second) {
                // Component by component in extended sRGB, as on iOS;
                // blendedColorWithFraction: works in another space.
                result = [NSColor colorWithSRGBRed:first.redComponent + (second.redComponent - first.redComponent) * t
                                             green:first.greenComponent + (second.greenComponent - first.greenComponent) * t
                                              blue:first.blueComponent + (second.blueComponent - first.blueComponent) * t
                                             alpha:first.alphaComponent + (second.alphaComponent - first.alphaComponent) * t];
            }
        }];
        return result;
    }];
}
#else
UIColor *blendedColor(UIColor *from, UIColor *to, CGFloat t) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;

        if (![[from resolvedColorWithTraitCollection:traits] getRed:&r1 green:&g1 blue:&b1 alpha:&a1]
            || ![[to resolvedColorWithTraitCollection:traits] getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) {
            return [to resolvedColorWithTraitCollection:traits];
        }

        return [UIColor colorWithRed:r1 + (r2 - r1) * t
                               green:g1 + (g2 - g1) * t
                                blue:b1 + (b2 - b1) * t
                               alpha:a1 + (a2 - a1) * t];
    }];
}
#endif

ATRDocument *interpolatedDocument(
    ATRDocument *source,
    ATRTextEnvironment sourceEnvironment,
    ATRDocument *target,
    ATRTextEnvironment targetEnvironment,
    double progress
) {
    auto colorBase = static_cast<int32_t>(target.colorCount);
    auto interpolation = atr::interpolateStyles(source.resolvedDocument, target.resolvedDocument, progress, colorBase);

    if (!interpolation) {
        return nil;
    }

    auto fromFonts = [source fontTableForEnvironment:sourceEnvironment];
    auto toFonts = [target fontTableForEnvironment:targetEnvironment];
    auto fonts = std::make_shared<atr::FontTable>();
    fonts->defaultFont = toFonts->defaultFont;
    fonts->defaultBase = toFonts->defaultBase;
    fonts->defaultMatchesFallbackWidth = toFonts->defaultMatchesFallbackWidth;

    for (const auto &[first, second] : interpolation->fonts) {
        CTFontRef a = fromFonts->font(first);
        CTFontRef b = toFonts->font(second);

        if (!atr::canInterpolateFonts(a, b)) {
            return nil;
        }

        CTFontDescriptorRef base = toFonts->base(second);
        fonts->fonts.push_back(atr::interpolateFont(a, b, base, progress));
        fonts->bases.push_back(atr::CFRef<CTFontDescriptorRef>::retain(base));
        fonts->matchesFallbackWidth.push_back(toFonts->matchesWidth(second));
    }

    CGFloat t = std::clamp(progress, 0.0, 1.0);
    NSMutableArray<ATRPlatformColor *> *colors = [target.colors mutableCopy];

    for (const auto &[first, second] : interpolation->colors) {
        [colors addObject:blendedColor(source.colors[first], target.colors[second], t)];
    }

    return [[ATRDocument alloc] initWithDocument:target.sharedEngineDocument
                                        resolved:std::move(interpolation->resolved)
                                       fontTable:fonts
                                       fontSpecs:target.fontSpecs
                                          colors:colors
                                 defaultFontSpec:target.defaultFontSpec];
}

} // namespace

@implementation ATRTextLayout (Interpolation)

+ (BOOL)canInterpolateFromDocument:(ATRDocument *)from
                        toDocument:(ATRDocument *)to
                       environment:(ATRTextEnvironment)environment {
    auto interpolation = atr::interpolateStyles(from.resolvedDocument, to.resolvedDocument, 0, 0);

    if (!interpolation) {
        return NO;
    }

    auto fromFonts = [from fontTableForEnvironment:environment];
    auto toFonts = [to fontTableForEnvironment:environment];

    for (const auto &[first, second] : interpolation->fonts) {
        if (!atr::canInterpolateFonts(fromFonts->font(first), toFonts->font(second))) {
            return NO;
        }
    }

    return YES;
}

+ (ATRTextLayout *)layoutInterpolatingFrom:(ATRTextLayout *)from to:(ATRTextLayout *)to progress:(double)progress {
    ATRDocument *document = interpolatedDocument(from.document, from.environment, to.document, to.environment, progress);
    return [document layoutWithContainer:to.container
                             environment:to.environment
                         truncationToken:to.truncationToken
                  attachmentContentSizes:to.attachmentContentSizes
                          previousLayout:nil];
}

@end

@implementation ATRDocument (Interpolation)

+ (ATRDocument *)documentInterpolatingFrom:(ATRDocument *)from
                                        to:(ATRDocument *)to
                                  progress:(double)progress
                               environment:(ATRTextEnvironment)environment {
    return interpolatedDocument(from, environment, to, environment, progress);
}

@end
