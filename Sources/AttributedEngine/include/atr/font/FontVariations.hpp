// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#pragma once

#include <CoreText/CoreText.h>

#include <cstdint>
#include <optional>
#include <utility>
#include <vector>

#include "atr/support/CFRef.hpp"

namespace atr {

constexpr uint32_t fourCharCode(const char (&tag)[5]) {
    return (uint32_t(uint8_t(tag[0])) << 24) | (uint32_t(uint8_t(tag[1])) << 16)
        | (uint32_t(uint8_t(tag[2])) << 8) | uint32_t(uint8_t(tag[3]));
}

namespace axis {
constexpr uint32_t weight = fourCharCode("wght");
constexpr uint32_t width = fourCharCode("wdth");
constexpr uint32_t opticalSize = fourCharCode("opsz");
// PingFang UI's private width axis, 1–500–1000.
constexpr uint32_t privateWidth = fourCharCode("WDTH");
} // namespace axis

// Every distinct value creates a font instance that CoreText and the
// platform keep for the life of the process (decision 33), so values are
// snapped to a grid before a font is made (decision 56).
double quantizeWeight(double value);
double quantizeWidth(double value);
double quantizeSize(double value);

using Variations = std::vector<std::pair<uint32_t, double>>;

// `base` at `size` with `variations` set on top of the variations it already
// has. CoreText clamps values to each axis and ignores axes the font lacks.
CFRef<CTFontRef> createFont(CTFontDescriptorRef _Nonnull base, double size, const Variations &variations);

// `font` at `size` with `variations` set on top of the values it already
// has. CoreText ignores an axis set to its default on a descriptor that
// already carries another value for it, so the font is rebuilt from `base`,
// the variation-free descriptor it was made from. Without one it starts from
// the font's own descriptor, where an axis cannot go back to its default.
CFRef<CTFontRef> varyFont(
    CTFontRef _Nonnull font,
    CTFontDescriptorRef _Nullable base,
    double size,
    const Variations &variations
);

// The value the font sets for `tag`, if any; absent means the axis default.
std::optional<double> variationValue(CTFontRef _Nonnull font, uint32_t tag);

struct AxisRange {
    double minimum = 0;
    double defaultValue = 0;
    double maximum = 0;
};

std::optional<AxisRange> axisRange(CTFontRef _Nonnull font, uint32_t tag);

// The face nearest `weight` in the family of `fallback`, which CoreText picked
// for the start of `range` in `string`. For families that come as separate
// faces and have no weight axis: Korean, and Chinese and Japanese before
// PingFang UI (iOS 17). CoreText picks the regular face for a font whose weight
// is set as a variation. Returns `fallback` itself when no face is found.
CFRef<CTFontRef> faceOfWeight(
    CTFontRef _Nonnull fallback,
    double weight,
    CFStringRef _Nonnull string,
    CFRange range
);

// `fallback` adjusted to follow `base`'s weight and, when `matchesWidth`,
// its width. `baseDescriptor` is what `base` was made from (see varyFont).
// Returns `fallback` itself when nothing applies.
CFRef<CTFontRef> followVariations(
    CTFontRef _Nonnull base,
    CTFontDescriptorRef _Nullable baseDescriptor,
    CTFontRef _Nonnull fallback,
    bool matchesWidth
);

// Whether two fonts are faces of one family, so values between them can be
// drawn.
bool canInterpolateFonts(CTFontRef _Nonnull a, CTFontRef _Nonnull b);

// `b`'s face with the size and every axis value between `a`'s and `b`'s at
// `t`, quantized. An axis one font does not set takes its default. `t` may
// leave 0...1, as a spring overshoots. `bDescriptor` is what `b` was made from
// (see varyFont).
CFRef<CTFontRef> interpolateFont(
    CTFontRef _Nonnull a,
    CTFontRef _Nonnull b,
    CTFontDescriptorRef _Nullable bDescriptor,
    double t
);

} // namespace atr
