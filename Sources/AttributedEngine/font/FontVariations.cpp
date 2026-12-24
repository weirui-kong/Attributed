// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#include "atr/font/FontVariations.hpp"

#include <algorithm>
#include <cmath>

namespace atr {

namespace {

double snap(double value, double step) {
    return std::round(value / step) * step;
}

CFRef<CFNumberRef> number(double value) {
    return CFRef<CFNumberRef>::adopt(CFNumberCreate(nullptr, kCFNumberDoubleType, &value));
}

CFRef<CFNumberRef> number(uint32_t value) {
    auto signedValue = static_cast<int64_t>(value);
    return CFRef<CFNumberRef>::adopt(CFNumberCreate(nullptr, kCFNumberSInt64Type, &signedValue));
}

// Sum of the advances of `text`'s glyphs; characters without a glyph count
// as zero.
double advance(CTFontRef font, const UniChar *text, CFIndex count) {
    std::vector<CGGlyph> glyphs(count);
    CTFontGetGlyphsForCharacters(font, text, glyphs.data(), count);
    return CTFontGetAdvancesForGlyphs(font, kCTFontOrientationHorizontal, glyphs.data(), nullptr, count);
}

// Lowercase Latin: the base fonts this rule serves are Latin, and their
// width axes scale lowercase like the rest.
const UniChar kLatinReference[] = {
    'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j', 'k', 'l', 'm',
    'n', 'o', 'p', 'q', 'r', 's', 't', 'u', 'v', 'w', 'x', 'y', 'z',
};

// U+56FD, a full-width ideograph present in every CJK font.
const UniChar kIdeographReference[] = {0x56FD};

double fontAdvance(
    CTFontRef font,
    CTFontDescriptorRef base,
    const UniChar *text,
    CFIndex count,
    uint32_t tag,
    double value
) {
    auto varied = varyFont(font, base, CTFontGetSize(font), {{tag, value}});
    return advance(varied.get(), text, count);
}

// Every axis value `font` sets.
Variations variationsOf(CTFontRef font) {
    Variations result;
    auto variation = CFRef<CFDictionaryRef>::adopt(CTFontCopyVariation(font));

    if (!variation) {
        return result;
    }

    CFIndex count = CFDictionaryGetCount(variation.get());
    std::vector<const void *> keys(count);
    std::vector<const void *> values(count);
    CFDictionaryGetKeysAndValues(variation.get(), keys.data(), values.data());

    for (CFIndex index = 0; index < count; ++index) {
        int64_t tag = 0;
        double value = 0;
        CFNumberGetValue(static_cast<CFNumberRef>(keys[index]), kCFNumberSInt64Type, &tag);
        CFNumberGetValue(static_cast<CFNumberRef>(values[index]), kCFNumberDoubleType, &value);
        result.push_back({static_cast<uint32_t>(tag), value});
    }

    return result;
}

// The weight trait the system gives a `wght` value, interpolated between the
// named weights. Asking a varied font does not work: iOS reports 0 for it.
double weightTrait(double weight) {
    constexpr std::pair<double, double> kNamedWeights[] = {
        {30.925, -0.8}, {110.725, -0.6}, {274.315, -0.4}, {400, 0}, {510, 0.23},
        {590, 0.3}, {700, 0.4}, {860, 0.56}, {1000, 0.62},
    };
    auto previous = kNamedWeights[0];

    for (auto next : kNamedWeights) {
        if (weight <= next.first) {
            double span = next.first - previous.first;
            double t = span > 0 ? (weight - previous.first) / span : 0;
            return previous.second + (next.second - previous.second) * t;
        }

        previous = next;
    }

    return previous.second;
}

CFRef<CTFontRef> createFontWithWeightTrait(CTFontDescriptorRef base, double size, double trait) {
    auto value = number(trait);
    const void *traitKeys[] = {kCTFontWeightTrait};
    const void *traitValues[] = {value.get()};
    auto traits = CFRef<CFDictionaryRef>::adopt(CFDictionaryCreate(
        nullptr,
        traitKeys,
        traitValues,
        1,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    ));
    const void *keys[] = {kCTFontTraitsAttribute};
    const void *values[] = {traits.get()};
    auto attributes = CFRef<CFDictionaryRef>::adopt(CFDictionaryCreate(
        nullptr,
        keys,
        values,
        1,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    ));
    auto descriptor = CFRef<CTFontDescriptorRef>::adopt(CTFontDescriptorCreateCopyWithAttributes(base, attributes.get()));
    return CFRef<CTFontRef>::adopt(CTFontCreateWithFontDescriptor(descriptor.get(), size, nullptr));
}

// The value of `fallback`'s private width axis whose advance ratio is
// `ratio`, interpolated between the axis minimum, default, and maximum.
double privateWidthValue(CTFontRef fallback, const AxisRange &range, double ratio) {
    const CFIndex count = 1;
    // A fallback comes from CTFontCreateForString without variations, so its
    // own descriptor is its base.
    double atDefault = fontAdvance(fallback, nullptr, kIdeographReference, count, axis::privateWidth, range.defaultValue);

    if (atDefault <= 0) {
        return range.defaultValue;
    }

    if (ratio < 1) {
        double atMinimum = fontAdvance(fallback, nullptr, kIdeographReference, count, axis::privateWidth, range.minimum) / atDefault;

        if (atMinimum >= 1) {
            return range.defaultValue;
        }

        double t = std::min(1.0, (1 - ratio) / (1 - atMinimum));
        return range.defaultValue - t * (range.defaultValue - range.minimum);
    }

    double atMaximum = fontAdvance(fallback, nullptr, kIdeographReference, count, axis::privateWidth, range.maximum) / atDefault;

    if (atMaximum <= 1) {
        return range.defaultValue;
    }

    double t = std::min(1.0, (ratio - 1) / (atMaximum - 1));
    return range.defaultValue + t * (range.maximum - range.defaultValue);
}

} // namespace

double quantizeWeight(double value) {
    return snap(value, 0.5);
}

double quantizeWidth(double value) {
    return snap(value, 0.1);
}

double quantizeSize(double value) {
    return snap(value, 0.1);
}

CFRef<CTFontRef> createFont(CTFontDescriptorRef base, double size, const Variations &variations) {
    if (variations.empty()) {
        return CFRef<CTFontRef>::adopt(CTFontCreateWithFontDescriptor(base, size, nullptr));
    }

    auto existing = CFRef<CFDictionaryRef>::adopt(
        static_cast<CFDictionaryRef>(CTFontDescriptorCopyAttribute(base, kCTFontVariationAttribute))
    );
    auto merged = CFRef<CFMutableDictionaryRef>::adopt(
        existing
            ? CFDictionaryCreateMutableCopy(nullptr, 0, existing.get())
            : CFDictionaryCreateMutable(nullptr, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks)
    );

    for (const auto &[tag, value] : variations) {
        CFDictionarySetValue(merged.get(), number(tag).get(), number(value).get());
    }

    const void *keys[] = {kCTFontVariationAttribute};
    const void *values[] = {merged.get()};
    auto attributes = CFRef<CFDictionaryRef>::adopt(CFDictionaryCreate(
        nullptr,
        keys,
        values,
        1,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    ));
    auto descriptor = CFRef<CTFontDescriptorRef>::adopt(CTFontDescriptorCreateCopyWithAttributes(base, attributes.get()));
    return CFRef<CTFontRef>::adopt(CTFontCreateWithFontDescriptor(descriptor.get(), size, nullptr));
}

CFRef<CTFontRef> varyFont(CTFontRef font, CTFontDescriptorRef base, double size, const Variations &variations) {
    if (!base) {
        auto own = CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(font));
        return createFont(own.get(), size, variations);
    }

    // The font's own values first, so later entries for the same axis win.
    Variations merged = variationsOf(font);
    merged.insert(merged.end(), variations.begin(), variations.end());
    return createFont(base, size, merged);
}

std::optional<double> variationValue(CTFontRef font, uint32_t tag) {
    auto variation = CFRef<CFDictionaryRef>::adopt(CTFontCopyVariation(font));

    if (!variation) {
        return std::nullopt;
    }

    auto value = static_cast<CFNumberRef>(CFDictionaryGetValue(variation.get(), number(tag).get()));
    double result = 0;

    if (!value || !CFNumberGetValue(value, kCFNumberDoubleType, &result)) {
        return std::nullopt;
    }

    return result;
}

std::optional<AxisRange> axisRange(CTFontRef font, uint32_t tag) {
    auto axes = CFRef<CFArrayRef>::adopt(CTFontCopyVariationAxes(font));

    if (!axes) {
        return std::nullopt;
    }

    for (CFIndex index = 0; index < CFArrayGetCount(axes.get()); ++index) {
        auto axisInfo = static_cast<CFDictionaryRef>(CFArrayGetValueAtIndex(axes.get(), index));
        auto identifier = static_cast<CFNumberRef>(CFDictionaryGetValue(axisInfo, kCTFontVariationAxisIdentifierKey));
        int64_t value = 0;

        if (!identifier || !CFNumberGetValue(identifier, kCFNumberSInt64Type, &value) || uint32_t(value) != tag) {
            continue;
        }

        AxisRange range;
        auto read = [&](CFStringRef key, double &out) {
            auto number = static_cast<CFNumberRef>(CFDictionaryGetValue(axisInfo, key));
            return number && CFNumberGetValue(number, kCFNumberDoubleType, &out);
        };

        if (read(kCTFontVariationAxisMinimumValueKey, range.minimum)
            && read(kCTFontVariationAxisDefaultValueKey, range.defaultValue)
            && read(kCTFontVariationAxisMaximumValueKey, range.maximum)) {
            return range;
        }
    }

    return std::nullopt;
}

CFRef<CTFontRef> faceOfWeight(CTFontRef fallback, double weight, CFStringRef string, CFRange range) {
    double size = CTFontGetSize(fallback);
    double trait = weightTrait(weight);
    auto family = CFRef<CFStringRef>::adopt(CTFontCopyFamilyName(fallback));

    // The face CoreText picks for the string with `descriptor` at the weight,
    // if it is one of the same family.
    auto face = [&](CTFontDescriptorRef descriptor) -> CFRef<CTFontRef> {
        auto weighted = createFontWithWeightTrait(descriptor, size, trait);
        auto candidate = CFRef<CTFontRef>::adopt(CTFontCreateForString(weighted.get(), string, range));
        auto candidateFamily = CFRef<CFStringRef>::adopt(CTFontCopyFamilyName(candidate.get()));
        return CFEqual(family.get(), candidateFamily.get()) ? candidate : CFRef<CTFontRef>();
    };

    auto system = CFRef<CTFontRef>::adopt(CTFontCreateUIFontForLanguage(kCTFontUIFontSystem, size, nullptr));
    auto systemDescriptor = CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(system.get()));

    if (auto result = face(systemDescriptor.get())) {
        return result;
    }

    // The system font falls back to private families. A given font falls back
    // to public ones, which can be looked up by name; private ones cannot.
    if (!CFStringHasPrefix(family.get(), CFSTR("."))) {
        const void *keys[] = {kCTFontFamilyNameAttribute};
        const void *values[] = {family.get()};
        auto attributes = CFRef<CFDictionaryRef>::adopt(CFDictionaryCreate(
            nullptr,
            keys,
            values,
            1,
            &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks
        ));
        auto descriptor = CFRef<CTFontDescriptorRef>::adopt(CTFontDescriptorCreateWithAttributes(attributes.get()));

        if (auto result = face(descriptor.get())) {
            return result;
        }
    }

    return CFRef<CTFontRef>::retain(fallback);
}

CFRef<CTFontRef> followVariations(
    CTFontRef base,
    CTFontDescriptorRef baseDescriptor,
    CTFontRef fallback,
    bool matchesWidth
) {
    Variations variations;

    if (auto weight = variationValue(base, axis::weight); weight && axisRange(fallback, axis::weight)) {
        if (variationValue(fallback, axis::weight) != weight) {
            variations.push_back({axis::weight, *weight});
        }
    }

    auto width = matchesWidth ? variationValue(base, axis::width) : std::nullopt;

    if (width && *width != 100) {
        if (axisRange(fallback, axis::width)) {
            variations.push_back({axis::width, *width});
        } else if (auto range = axisRange(fallback, axis::privateWidth)) {
            const CFIndex count = sizeof(kLatinReference) / sizeof(kLatinReference[0]);
            double natural = fontAdvance(base, baseDescriptor, kLatinReference, count, axis::width, 100);

            if (natural > 0) {
                double ratio = advance(base, kLatinReference, count) / natural;
                double value = std::round(privateWidthValue(fallback, *range, ratio) * 2) / 2;

                if (value != range->defaultValue) {
                    variations.push_back({axis::privateWidth, value});
                }
            }
        }
    }

    if (variations.empty()) {
        return CFRef<CTFontRef>::retain(fallback);
    }

    auto descriptor = CFRef<CTFontDescriptorRef>::adopt(CTFontCopyFontDescriptor(fallback));
    return createFont(descriptor.get(), CTFontGetSize(fallback), variations);
}

bool canInterpolateFonts(CTFontRef a, CTFontRef b) {
    // The family name is not stable: the system font reports
    // ".AppleSystemUIFont" or ".SF NS" depending on its variations. The file
    // a face comes from is.
    auto first = CFRef<CFURLRef>::adopt(static_cast<CFURLRef>(CTFontCopyAttribute(a, kCTFontURLAttribute)));
    auto second = CFRef<CFURLRef>::adopt(static_cast<CFURLRef>(CTFontCopyAttribute(b, kCTFontURLAttribute)));

    if (first && second) {
        return CFEqual(first.get(), second.get());
    }

    // The monospaced and rounded system fonts report no file until they are
    // varied. Their header, with its checksum and dates, is the file's.
    auto firstHeader = CFRef<CFDataRef>::adopt(CTFontCopyTable(a, kCTFontTableHead, kCTFontTableOptionNoOptions));
    auto secondHeader = CFRef<CFDataRef>::adopt(CTFontCopyTable(b, kCTFontTableHead, kCTFontTableOptionNoOptions));

    if (firstHeader && secondHeader) {
        return CFEqual(firstHeader.get(), secondHeader.get());
    }

    auto firstName = CFRef<CFStringRef>::adopt(CTFontCopyFamilyName(a));
    auto secondName = CFRef<CFStringRef>::adopt(CTFontCopyFamilyName(b));
    return firstName && secondName && CFEqual(firstName.get(), secondName.get());
}

CFRef<CTFontRef> interpolateFont(CTFontRef a, CTFontRef b, CTFontDescriptorRef bDescriptor, double t) {
    if (t == 1 || a == b) {
        return CFRef<CTFontRef>::retain(b);
    }

    std::vector<uint32_t> tags;

    for (CTFontRef font : {a, b}) {
        auto variation = CFRef<CFDictionaryRef>::adopt(CTFontCopyVariation(font));

        if (!variation) {
            continue;
        }

        CFIndex count = CFDictionaryGetCount(variation.get());
        std::vector<const void *> keys(count);
        CFDictionaryGetKeysAndValues(variation.get(), keys.data(), nullptr);

        for (const void *key : keys) {
            int64_t tag = 0;
            CFNumberGetValue(static_cast<CFNumberRef>(key), kCFNumberSInt64Type, &tag);
            tags.push_back(static_cast<uint32_t>(tag));
        }
    }

    std::sort(tags.begin(), tags.end());
    tags.erase(std::unique(tags.begin(), tags.end()), tags.end());

    Variations variations;

    for (uint32_t tag : tags) {
        auto range = axisRange(b, tag);

        if (!range) {
            continue;
        }

        double from = variationValue(a, tag).value_or(range->defaultValue);
        double to = variationValue(b, tag).value_or(range->defaultValue);
        double value = from + (to - from) * t;

        if (tag == axis::weight) {
            value = quantizeWeight(value);
        } else if (tag == axis::width) {
            value = quantizeWidth(value);
        } else {
            value = quantizeSize(value);
        }

        variations.push_back({tag, value});
    }

    double size = CTFontGetSize(a) + (CTFontGetSize(b) - CTFontGetSize(a)) * t;
    return varyFont(b, bDescriptor, std::max(0.1, quantizeSize(size)), variations);
}

} // namespace atr
