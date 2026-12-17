// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#pragma once

#include <optional>
#include <utility>
#include <vector>

#include "atr/resolve/Resolve.hpp"

namespace atr {

// The styles between two resolved documents with the same text, as one
// resolved document over `b`'s paragraphs: every run boundary of either
// document cuts a run, and each piece gets a style between the two pieces'
// styles at `t`. Numbers (tracking, kern, baseline offset) are interpolated
// here. Fonts and colors are only paired: each style's font indexes `fonts`
// and each new color index at or past `colorBase` indexes `colors`; the
// caller makes the fonts and colors between each pair. Everything else
// (gradients, underline styles, interactions, paragraph styles) is `b`'s.
struct StyleInterpolation {
    ResolvedDocument resolved;
    // (font in `a`, font in `b`), kDefaultFont included.
    std::vector<std::pair<int32_t, int32_t>> fonts;
    // (color in `a`, color in `b`) for new color `colorBase + index`.
    std::vector<std::pair<int32_t, int32_t>> colors;
};

// Nullopt when the documents differ in paragraphs, text, or where
// attachments are.
std::optional<StyleInterpolation> interpolateStyles(
    const ResolvedDocument &a,
    const ResolvedDocument &b,
    double t,
    int32_t colorBase
);

} // namespace atr
