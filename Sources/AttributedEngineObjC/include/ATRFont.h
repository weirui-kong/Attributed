// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTypes.h"

typedef NS_ENUM(uint8_t, ATRFontDesign) {
    ATRFontDesignDefault,
    ATRFontDesignRounded,
    ATRFontDesignSerif,
    ATRFontDesignMonospaced,
};

// The platform text styles. None means the font does not follow Dynamic
// Type.
typedef NS_ENUM(uint8_t, ATRFontTextStyle) {
    ATRFontTextStyleNone,
    ATRFontTextStyleLargeTitle,
    ATRFontTextStyleTitle1,
    ATRFontTextStyleTitle2,
    ATRFontTextStyleTitle3,
    ATRFontTextStyleHeadline,
    ATRFontTextStyleBody,
    ATRFontTextStyleCallout,
    ATRFontTextStyleSubheadline,
    ATRFontTextStyleFootnote,
    ATRFontTextStyleCaption1,
    ATRFontTextStyleCaption2,
};

typedef NS_OPTIONS(uint32_t, ATRFontSpecFields) {
    ATRFontSpecFieldSize = 1 << 0,
    ATRFontSpecFieldMaximumPointSize = 1 << 1,
    ATRFontSpecFieldWeight = 1 << 2,
    ATRFontSpecFieldWidth = 1 << 3,
    ATRFontSpecFieldOpticalSize = 1 << 4,
};

// A cleared field bit means the value is ignored: the size comes from the
// text style or the given font, the weight from the text style (or the
// given font), the width is the font's own, and the optical size follows
// the size.
typedef struct ATRFontSpecValues {
    ATRFontSpecFields fields;
    ATRFontDesign design;
    ATRFontTextStyle textStyle;
    double size;
    double maximumPointSize;
    // OpenType wght, 1–1000.
    double weight;
    // OpenType wdth, percent of the normal width.
    double width;
    double opticalSize;
    BOOL matchesFallbackWidth;
} ATRFontSpecValues;

// What a font is, before it is realized for an environment: the system font
// in a design, or a given platform font; optionally tied to a text style
// for Dynamic Type; with axis values. Immutable; equal specs share an index
// in a document.
@interface ATRFontSpec : NSObject <NSCopying>

@property (nonatomic, readonly) ATRFontSpecValues values;
// Nil for the system font.
@property (nonatomic, readonly, nullable) ATRPlatformFont *font;
// Axis tag (four-character code) to value, applied after the named axes.
@property (nonatomic, readonly, copy, nonnull) NSDictionary<NSNumber *, NSNumber *> *variations;

- (nonnull instancetype)initWithValues:(ATRFontSpecValues)values
                                  font:(nullable ATRPlatformFont *)font
                            variations:(nullable NSDictionary<NSNumber *, NSNumber *> *)variations
    NS_DESIGNATED_INITIALIZER;
// A given font as it is, not following Dynamic Type.
- (nonnull instancetype)initWithFont:(nonnull ATRPlatformFont *)font;
- (nonnull instancetype)init NS_UNAVAILABLE;
+ (nonnull instancetype)new NS_UNAVAILABLE;

// Stable text form for document dumps.
@property (nonatomic, readonly, copy, nonnull) NSString *dumpDescription;

@end

typedef NS_ENUM(uint8_t, ATRContentSizeCategory) {
    ATRContentSizeCategoryExtraSmall,
    ATRContentSizeCategorySmall,
    ATRContentSizeCategoryMedium,
    ATRContentSizeCategoryLarge,
    ATRContentSizeCategoryExtraLarge,
    ATRContentSizeCategoryExtraExtraLarge,
    ATRContentSizeCategoryExtraExtraExtraLarge,
    ATRContentSizeCategoryAccessibilityMedium,
    ATRContentSizeCategoryAccessibilityLarge,
    ATRContentSizeCategoryAccessibilityExtraLarge,
    ATRContentSizeCategoryAccessibilityExtraExtraLarge,
    ATRContentSizeCategoryAccessibilityExtraExtraExtraLarge,
};

typedef NS_ENUM(uint8_t, ATRLegibilityWeight) {
    ATRLegibilityWeightRegular,
    ATRLegibilityWeightBold,
};

// Inputs besides the container that decide how fonts are realized. macOS
// has neither setting, so only the default applies there.
typedef struct ATRTextEnvironment {
    ATRContentSizeCategory contentSizeCategory;
    ATRLegibilityWeight legibilityWeight;
} ATRTextEnvironment;

// Large, regular weight.
FOUNDATION_EXTERN const ATRTextEnvironment ATRTextEnvironmentDefault;

static inline BOOL ATRTextEnvironmentEqual(ATRTextEnvironment a, ATRTextEnvironment b) {
    return a.contentSizeCategory == b.contentSizeCategory && a.legibilityWeight == b.legibilityWeight;
}

#if !TARGET_OS_OSX
FOUNDATION_EXTERN ATRTextEnvironment ATRTextEnvironmentMake(UITraitCollection *_Nonnull traitCollection);
#endif
