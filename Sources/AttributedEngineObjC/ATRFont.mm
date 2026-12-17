// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRFont+Internal.h"

#include <algorithm>
#include <cmath>
#include <list>
#include <map>
#include <mutex>
#include <tuple>
#include <unordered_map>

#include "atr/document/Document.hpp"
#include "atr/font/FontVariations.hpp"

#if !__has_feature(objc_arc)
#error "AttributedEngineObjC must be compiled with ARC."
#endif

const ATRTextEnvironment ATRTextEnvironmentDefault = {
    ATRContentSizeCategoryLarge,
    ATRLegibilityWeightRegular,
};

namespace {

#if TARGET_OS_OSX
using PlatformTextStyle = NSFontTextStyle;
#else
using PlatformTextStyle = UIFontTextStyle;
#endif

PlatformTextStyle platformTextStyle(ATRFontTextStyle style) {
    switch (style) {
    case ATRFontTextStyleNone:
    case ATRFontTextStyleBody:
#if TARGET_OS_OSX
        return NSFontTextStyleBody;
#else
        return UIFontTextStyleBody;
#endif
#if TARGET_OS_OSX
    case ATRFontTextStyleLargeTitle: return NSFontTextStyleLargeTitle;
    case ATRFontTextStyleTitle1: return NSFontTextStyleTitle1;
    case ATRFontTextStyleTitle2: return NSFontTextStyleTitle2;
    case ATRFontTextStyleTitle3: return NSFontTextStyleTitle3;
    case ATRFontTextStyleHeadline: return NSFontTextStyleHeadline;
    case ATRFontTextStyleCallout: return NSFontTextStyleCallout;
    case ATRFontTextStyleSubheadline: return NSFontTextStyleSubheadline;
    case ATRFontTextStyleFootnote: return NSFontTextStyleFootnote;
    case ATRFontTextStyleCaption1: return NSFontTextStyleCaption1;
    case ATRFontTextStyleCaption2: return NSFontTextStyleCaption2;
#else
    case ATRFontTextStyleLargeTitle: return UIFontTextStyleLargeTitle;
    case ATRFontTextStyleTitle1: return UIFontTextStyleTitle1;
    case ATRFontTextStyleTitle2: return UIFontTextStyleTitle2;
    case ATRFontTextStyleTitle3: return UIFontTextStyleTitle3;
    case ATRFontTextStyleHeadline: return UIFontTextStyleHeadline;
    case ATRFontTextStyleCallout: return UIFontTextStyleCallout;
    case ATRFontTextStyleSubheadline: return UIFontTextStyleSubheadline;
    case ATRFontTextStyleFootnote: return UIFontTextStyleFootnote;
    case ATRFontTextStyleCaption1: return UIFontTextStyleCaption1;
    case ATRFontTextStyleCaption2: return UIFontTextStyleCaption2;
#endif
    }

    return platformTextStyle(ATRFontTextStyleBody);
}

#if !TARGET_OS_OSX
UIContentSizeCategory platformCategory(ATRContentSizeCategory category) {
    switch (category) {
    case ATRContentSizeCategoryExtraSmall: return UIContentSizeCategoryExtraSmall;
    case ATRContentSizeCategorySmall: return UIContentSizeCategorySmall;
    case ATRContentSizeCategoryMedium: return UIContentSizeCategoryMedium;
    case ATRContentSizeCategoryLarge: return UIContentSizeCategoryLarge;
    case ATRContentSizeCategoryExtraLarge: return UIContentSizeCategoryExtraLarge;
    case ATRContentSizeCategoryExtraExtraLarge: return UIContentSizeCategoryExtraExtraLarge;
    case ATRContentSizeCategoryExtraExtraExtraLarge: return UIContentSizeCategoryExtraExtraExtraLarge;
    case ATRContentSizeCategoryAccessibilityMedium: return UIContentSizeCategoryAccessibilityMedium;
    case ATRContentSizeCategoryAccessibilityLarge: return UIContentSizeCategoryAccessibilityLarge;
    case ATRContentSizeCategoryAccessibilityExtraLarge: return UIContentSizeCategoryAccessibilityExtraLarge;
    case ATRContentSizeCategoryAccessibilityExtraExtraLarge: return UIContentSizeCategoryAccessibilityExtraExtraLarge;
    case ATRContentSizeCategoryAccessibilityExtraExtraExtraLarge:
        return UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    }

    return UIContentSizeCategoryLarge;
}
#endif

// Platform font lookups are not free and their results never change within a
// process, so each value is computed once. Keys: text style, category, and
// the base size (negative for the style's own size).
std::mutex sizeMutex;
std::map<std::tuple<uint8_t, uint8_t, double>, double> sizeCache;
std::map<uint8_t, double> styleWeightCache;

// The text style's size for `category`, or `base` scaled by the style's
// metrics when given.
double scaledSize(ATRFontTextStyle style, ATRContentSizeCategory category, std::optional<double> base) {
    auto key = std::make_tuple(uint8_t(style), uint8_t(category), base.value_or(-1));

    {
        std::lock_guard<std::mutex> lock(sizeMutex);

        if (auto found = sizeCache.find(key); found != sizeCache.end()) {
            return found->second;
        }
    }

    double size = 0;
#if TARGET_OS_OSX
    size = base.value_or([NSFont preferredFontForTextStyle:platformTextStyle(style) options:@{}].pointSize);
#else
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:platformCategory(category)];

    if (base) {
        UIFontMetrics *metrics = [UIFontMetrics metricsForTextStyle:platformTextStyle(style)];
        size = [metrics scaledValueForValue:*base compatibleWithTraitCollection:traits];
    } else {
        size = [UIFont preferredFontForTextStyle:platformTextStyle(style) compatibleWithTraitCollection:traits].pointSize;
    }
#endif

    std::lock_guard<std::mutex> lock(sizeMutex);
    sizeCache[key] = size;
    return size;
}

// The weight a text style uses by default, such as 590 for headline.
double styleWeight(ATRFontTextStyle style) {
    {
        std::lock_guard<std::mutex> lock(sizeMutex);

        if (auto found = styleWeightCache.find(uint8_t(style)); found != styleWeightCache.end()) {
            return found->second;
        }
    }

#if TARGET_OS_OSX
    ATRPlatformFont *font = [NSFont preferredFontForTextStyle:platformTextStyle(style) options:@{}];
#else
    UITraitCollection *traits = [UITraitCollection traitCollectionWithTraitsFromCollections:@[
        [UITraitCollection traitCollectionWithPreferredContentSizeCategory:UIContentSizeCategoryLarge],
        [UITraitCollection traitCollectionWithLegibilityWeight:UILegibilityWeightRegular],
    ]];
    ATRPlatformFont *font = [UIFont preferredFontForTextStyle:platformTextStyle(style) compatibleWithTraitCollection:traits];
#endif
    double weight = atr::variationValue((__bridge CTFontRef)font, atr::axis::weight).value_or(400);
    std::lock_guard<std::mutex> lock(sizeMutex);
    styleWeightCache[uint8_t(style)] = weight;
    return weight;
}

// Bold Text moves a weight one named step up, as UIKit does for text-style
// fonts; weights between the named steps are interpolated.
double boldWeight(double weight) {
    static const std::pair<double, double> steps[] = {
        {30.925, 110.725}, {110.725, 274.315}, {274.315, 400}, {400, 590}, {510, 700},
        {590, 860}, {700, 1000}, {860, 1000}, {1000, 1000},
    };

    if (weight <= steps[0].first) {
        return weight * steps[0].second / steps[0].first;
    }

    for (size_t index = 1; index < std::size(steps); ++index) {
        const auto &low = steps[index - 1];
        const auto &high = steps[index];

        if (weight <= high.first) {
            double t = (weight - low.first) / (high.first - low.first);
            return low.second + t * (high.second - low.second);
        }
    }

    return 1000;
}

atr::CFRef<CTFontDescriptorRef> makeSystemDescriptor(ATRFontDesign design, double size) {
#if TARGET_OS_OSX
    NSFontDescriptor *descriptor = [NSFont systemFontOfSize:size weight:NSFontWeightRegular].fontDescriptor;
    NSFontDescriptorSystemDesign systemDesign = nil;

    switch (design) {
    case ATRFontDesignDefault: break;
    case ATRFontDesignRounded: systemDesign = NSFontDescriptorSystemDesignRounded; break;
    case ATRFontDesignSerif: systemDesign = NSFontDescriptorSystemDesignSerif; break;
    case ATRFontDesignMonospaced: systemDesign = NSFontDescriptorSystemDesignMonospaced; break;
    }
#else
    UIFontDescriptor *descriptor = [UIFont systemFontOfSize:size weight:UIFontWeightRegular].fontDescriptor;
    UIFontDescriptorSystemDesign systemDesign = nil;

    switch (design) {
    case ATRFontDesignDefault: break;
    case ATRFontDesignRounded: systemDesign = UIFontDescriptorSystemDesignRounded; break;
    case ATRFontDesignSerif: systemDesign = UIFontDescriptorSystemDesignSerif; break;
    case ATRFontDesignMonospaced: systemDesign = UIFontDescriptorSystemDesignMonospaced; break;
    }
#endif

    if (systemDesign) {
        descriptor = [descriptor fontDescriptorWithDesign:systemDesign] ?: descriptor;
    }

    // Through a font, because the platform descriptor classes are not
    // documented as toll-free bridged.
#if TARGET_OS_OSX
    ATRPlatformFont *font = [NSFont fontWithDescriptor:descriptor size:size];
#else
    ATRPlatformFont *font = [UIFont fontWithDescriptor:descriptor size:size];
#endif
    return atr::CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor((__bridge CTFontRef)font));
}

// Kept per design and quantized size: going through the platform costs about
// as much as creating the varied font itself.
atr::CFRef<CTFontDescriptorRef> systemDescriptor(ATRFontDesign design, double size) {
    static std::mutex mutex;
    static auto *descriptors = new std::map<std::pair<ATRFontDesign, double>, atr::CFRef<CTFontDescriptorRef>>();
    auto key = std::make_pair(design, size);

    {
        std::lock_guard<std::mutex> lock(mutex);

        if (auto found = descriptors->find(key); found != descriptors->end()) {
            return found->second;
        }
    }

    auto descriptor = makeSystemDescriptor(design, size);
    std::lock_guard<std::mutex> lock(mutex);
    return descriptors->emplace(key, descriptor).first->second;
}

ATRRealizedFont realizeFont(
    ATRFontSpec *spec,
    const atr::ResolvedFont &refinements,
    ATRTextEnvironment environment
);

// Realized fonts by spec, refinements, and environment. Every document lays
// out with fonts of its own, and creating a varied CTFont costs about ten
// times a one-line layout, so measuring many texts (fitting a row) would
// spend most of its time here. A spec equal by value finds the same font, so
// fallbacks shared per font are found again too. Least recently used entries
// go first.
class RealizedFontCache {
public:
    std::optional<ATRRealizedFont> find(ATRFontSpec *spec, const atr::ResolvedFont &refinements, ATRTextEnvironment environment) {
        Key key{spec, refinements.weight, refinements.width, refinements.size, environment};
        std::lock_guard<std::mutex> lock(mutex_);
        auto found = index_.find(key);

        if (found == index_.end()) {
            return std::nullopt;
        }

        entries_.splice(entries_.begin(), entries_, found->second);
        return found->second->second;
    }

    void insert(ATRFontSpec *spec, const atr::ResolvedFont &refinements, ATRTextEnvironment environment, const ATRRealizedFont &font) {
        Key key{spec, refinements.weight, refinements.width, refinements.size, environment};
        std::lock_guard<std::mutex> lock(mutex_);

        if (index_.count(key)) {
            return;
        }

        entries_.emplace_front(key, font);
        index_.emplace(key, entries_.begin());

        if (entries_.size() > kCapacity) {
            index_.erase(entries_.back().first);
            entries_.pop_back();
        }
    }

private:
    // Room for every font of many screens, and for a slider or animation
    // sweeping one axis across its quantization grid many times over.
    static constexpr size_t kCapacity = 1024;

    struct Key {
        ATRFontSpec *spec;
        std::optional<double> weight;
        std::optional<double> width;
        std::optional<double> size;
        ATRTextEnvironment environment;

        bool operator==(const Key &other) const {
            return [spec isEqual:other.spec] && weight == other.weight && width == other.width && size == other.size
                && ATRTextEnvironmentEqual(environment, other.environment);
        }
    };

    struct KeyHash {
        size_t operator()(const Key &key) const {
            size_t hash = key.spec.hash;

            for (const auto &value : {key.weight, key.width, key.size}) {
                hash = hash * 31 + (value ? std::hash<double>{}(*value) : 0x9e3779b9);
            }

            return hash * 31 + (size_t(key.environment.contentSizeCategory) << 8 | size_t(key.environment.legibilityWeight));
        }

    };

    using Entry = std::pair<Key, ATRRealizedFont>;

    std::mutex mutex_;
    std::list<Entry> entries_;
    std::unordered_map<Key, std::list<Entry>::iterator, KeyHash> index_;
};

RealizedFontCache &realizedFonts() {
    static RealizedFontCache *cache = new RealizedFontCache();
    return *cache;
}

} // namespace

ATRRealizedFont ATRRealizeFont(
    ATRFontSpec *spec,
    const atr::ResolvedFont &refinements,
    ATRTextEnvironment environment
) {
    if (auto found = realizedFonts().find(spec, refinements, environment)) {
        return *found;
    }

    // Realized outside the lock: it calls into the platform.
    ATRRealizedFont font = realizeFont(spec, refinements, environment);
    realizedFonts().insert(spec, refinements, environment, font);
    return font;
}

namespace {

ATRRealizedFont realizeFont(
    ATRFontSpec *spec,
    const atr::ResolvedFont &refinements,
    ATRTextEnvironment environment
) {
    ATRFontSpecValues values = spec.values;
    BOOL followsStyle = values.textStyle != ATRFontTextStyleNone;
    CTFontRef given = (__bridge CTFontRef)spec.font;

    std::optional<double> baseSize = refinements.size;

    if (!baseSize && (values.fields & ATRFontSpecFieldSize)) {
        baseSize = values.size;
    }

    if (!baseSize && given) {
        baseSize = CTFontGetSize(given);
    }

    double size = 0;

    if (followsStyle) {
        size = scaledSize(values.textStyle, environment.contentSizeCategory, baseSize);
    } else {
#if TARGET_OS_OSX
        size = baseSize.value_or(NSFont.systemFontSize);
#else
        size = baseSize.value_or(17);
#endif
    }

    if (values.fields & ATRFontSpecFieldMaximumPointSize) {
        size = std::min(size, values.maximumPointSize);
    }

    size = std::max(atr::quantizeSize(size), 0.1);

    std::optional<double> weight = refinements.weight;

    if (!weight && (values.fields & ATRFontSpecFieldWeight)) {
        weight = values.weight;
    }

    if (!weight && !given) {
        weight = followsStyle ? styleWeight(values.textStyle) : 400;
    }

    if (followsStyle && environment.legibilityWeight == ATRLegibilityWeightBold) {
        if (!weight && given && atr::axisRange(given, atr::axis::weight)) {
            weight = atr::variationValue(given, atr::axis::weight).value_or(atr::axisRange(given, atr::axis::weight)->defaultValue);
        }

        if (weight) {
            weight = boldWeight(*weight);
        }
    }

    atr::Variations variations;

    if (weight) {
        variations.push_back({atr::axis::weight, atr::quantizeWeight(*weight)});
    }

    std::optional<double> width = refinements.width;

    if (!width && (values.fields & ATRFontSpecFieldWidth)) {
        width = values.width;
    }

    if (width) {
        variations.push_back({atr::axis::width, atr::quantizeWidth(*width)});
    }

    if (values.fields & ATRFontSpecFieldOpticalSize) {
        variations.push_back({atr::axis::opticalSize, atr::quantizeSize(values.opticalSize)});
    }

    for (NSNumber *tag in spec.variations) {
        variations.push_back({tag.unsignedIntValue, spec.variations[tag].doubleValue});
    }

    // A given font may carry variations of its own; its axes cannot go back
    // to their defaults (see atr::varyFont).
    auto descriptor = given
        ? atr::CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(given))
        : systemDescriptor(values.design, size);
    auto font = atr::createFont(descriptor.get(), size, variations);
    return {std::move(font), std::move(descriptor), std::make_shared<atr::FallbackFontCache>()};
}

} // namespace

ATRFontSpec *ATRDefaultFontSpec(void) {
    ATRFontSpecValues values = {};
    values.matchesFallbackWidth = YES;
#if TARGET_OS_OSX
    values.fields = ATRFontSpecFieldSize;
    values.size = NSFont.systemFontSize;
#else
    values.textStyle = ATRFontTextStyleBody;
#endif
    return [[ATRFontSpec alloc] initWithValues:values font:nil variations:nil];
}

#if !TARGET_OS_OSX
ATRTextEnvironment ATRTextEnvironmentMake(UITraitCollection *traitCollection) {
    ATRTextEnvironment environment = ATRTextEnvironmentDefault;
    UIContentSizeCategory category = traitCollection.preferredContentSizeCategory;

    for (uint8_t value = ATRContentSizeCategoryExtraSmall; value <= ATRContentSizeCategoryAccessibilityExtraExtraExtraLarge; ++value) {
        if ([platformCategory(static_cast<ATRContentSizeCategory>(value)) isEqualToString:category]) {
            environment.contentSizeCategory = static_cast<ATRContentSizeCategory>(value);
        }
    }

    if (traitCollection.legibilityWeight == UILegibilityWeightBold) {
        environment.legibilityWeight = ATRLegibilityWeightBold;
    }

    return environment;
}
#endif

@implementation ATRFontSpec

- (instancetype)initWithValues:(ATRFontSpecValues)values
                          font:(ATRPlatformFont *)font
                    variations:(NSDictionary<NSNumber *, NSNumber *> *)variations {
    self = [super init];

    if (self) {
        _values = values;
        _font = font;
        _variations = [variations copy] ?: @{};
    }

    return self;
}

- (instancetype)initWithFont:(ATRPlatformFont *)font {
    ATRFontSpecValues values = {};
    values.matchesFallbackWidth = YES;
    return [self initWithValues:values font:font variations:nil];
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (BOOL)isEqual:(id)object {
    if (self == object) {
        return YES;
    }

    if (![object isKindOfClass:ATRFontSpec.class]) {
        return NO;
    }

    ATRFontSpec *other = object;
    ATRFontSpecValues a = _values;
    ATRFontSpecValues b = other->_values;
    auto same = [&](ATRFontSpecFields field, double x, double y) {
        return (a.fields & field) == (b.fields & field) && (!(a.fields & field) || x == y);
    };

    return a.design == b.design && a.textStyle == b.textStyle
        && a.matchesFallbackWidth == b.matchesFallbackWidth
        && same(ATRFontSpecFieldSize, a.size, b.size)
        && same(ATRFontSpecFieldMaximumPointSize, a.maximumPointSize, b.maximumPointSize)
        && same(ATRFontSpecFieldWeight, a.weight, b.weight)
        && same(ATRFontSpecFieldWidth, a.width, b.width)
        && same(ATRFontSpecFieldOpticalSize, a.opticalSize, b.opticalSize)
        && (_font == other->_font || [_font isEqual:other->_font])
        && [_variations isEqualToDictionary:other->_variations];
}

- (NSUInteger)hash {
    NSUInteger hash = _font.hash ^ (NSUInteger(_values.textStyle) << 8) ^ (NSUInteger(_values.design) << 16);

    if (_values.fields & ATRFontSpecFieldSize) {
        hash ^= std::hash<double>{}(_values.size);
    }

    if (_values.fields & ATRFontSpecFieldWeight) {
        hash ^= std::hash<double>{}(_values.weight) << 1;
    }

    return hash;
}

- (NSString *)dumpDescription {
    ATRFontSpecValues values = _values;
    BOOL plain = _font && values.fields == 0 && values.textStyle == ATRFontTextStyleNone
        && values.matchesFallbackWidth && _variations.count == 0;

    if (plain) {
        return [NSString stringWithFormat:@"%@ %s", _font.fontName, atr::formatNumber(_font.pointSize).c_str()];
    }

    static NSArray<NSString *> *styles = @[
        @"none", @"largeTitle", @"title1", @"title2", @"title3", @"headline", @"body",
        @"callout", @"subheadline", @"footnote", @"caption1", @"caption2",
    ];
    static NSArray<NSString *> *designs = @[@"default", @"rounded", @"serif", @"monospaced"];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:_font ? [NSString stringWithFormat:@"%@ %s", _font.fontName, atr::formatNumber(_font.pointSize).c_str()] : @"system"];

    if (!_font && values.design != ATRFontDesignDefault) {
        [parts addObject:[@"design=" stringByAppendingString:designs[values.design]]];
    }

    if (values.textStyle != ATRFontTextStyleNone) {
        [parts addObject:[@"style=" stringByAppendingString:styles[values.textStyle]]];
    }

    auto add = [&](ATRFontSpecFields field, NSString *name, double value) {
        if (values.fields & field) {
            [parts addObject:[NSString stringWithFormat:@"%@=%s", name, atr::formatNumber(value).c_str()]];
        }
    };
    add(ATRFontSpecFieldSize, @"size", values.size);
    add(ATRFontSpecFieldMaximumPointSize, @"max", values.maximumPointSize);
    add(ATRFontSpecFieldWeight, @"weight", values.weight);
    add(ATRFontSpecFieldWidth, @"width", values.width);
    add(ATRFontSpecFieldOpticalSize, @"opsz", values.opticalSize);

    NSArray<NSNumber *> *tags = [_variations.allKeys sortedArrayUsingSelector:@selector(compare:)];

    for (NSNumber *tag in tags) {
        uint32_t code = tag.unsignedIntValue;
        char name[5] = {char(code >> 24), char(code >> 16), char(code >> 8), char(code), 0};
        [parts addObject:[NSString stringWithFormat:@"%s=%s", name, atr::formatNumber(_variations[tag].doubleValue).c_str()]];
    }

    if (!values.matchesFallbackWidth) {
        [parts addObject:@"fallbackWidth=off"];
    }

    return [parts componentsJoinedByString:@" "];
}

@end
