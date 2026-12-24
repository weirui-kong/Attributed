// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#include "atr/resolve/Interpolate.hpp"

#include <algorithm>
#include <map>

namespace atr {

namespace {

double lerp(double a, double b, double t) {
    return a + (b - a) * t;
}

const Run &runAt(const ResolvedParagraph &paragraph, uint32_t location) {
    auto found = std::upper_bound(
        paragraph.runs.begin(),
        paragraph.runs.end(),
        location,
        [](uint32_t value, const Run &run) { return value < run.location; }
    );
    return *(found - 1);
}

bool sameShape(const ResolvedDocument &a, const ResolvedDocument &b) {
    if (a.paragraphs.size() != b.paragraphs.size()) {
        return false;
    }

    for (size_t index = 0; index < a.paragraphs.size(); ++index) {
        const ResolvedParagraph &first = a.paragraphs[index];
        const ResolvedParagraph &second = b.paragraphs[index];

        if (first.text != second.text) {
            return false;
        }

        for (const Run &run : second.runs) {
            if (run.attachment && !runAt(first, run.location).attachment) {
                return false;
            }
        }
    }

    return true;
}

class Interpolator {
public:
    Interpolator(const ResolvedDocument &a, const ResolvedDocument &b, double t, int32_t colorBase)
        : a_(a), b_(b), t_(t), colorBase_(colorBase) {}

    StyleInterpolation run() {
        result_.resolved.interactionSets = b_.interactionSets;
        result_.resolved.interactionRanges = b_.interactionRanges;
        result_.resolved.copyRanges = b_.copyRanges;

        for (size_t index = 0; index < b_.paragraphs.size(); ++index) {
            const ResolvedParagraph &first = a_.paragraphs[index];
            const ResolvedParagraph &second = b_.paragraphs[index];
            ResolvedParagraph paragraph;
            paragraph.style = second.style;
            paragraph.start = second.start;
            paragraph.text = second.text;
            paragraph.paragraphTextStyle = style(first.paragraphTextStyle, second.paragraphTextStyle);

            std::vector<uint32_t> cuts;

            for (const Run &run : first.runs) {
                cuts.push_back(run.location);
            }

            for (const Run &run : second.runs) {
                cuts.push_back(run.location);
            }

            cuts.push_back(static_cast<uint32_t>(second.text.size()));
            std::sort(cuts.begin(), cuts.end());
            cuts.erase(std::unique(cuts.begin(), cuts.end()), cuts.end());

            for (size_t cut = 0; cut + 1 < cuts.size(); ++cut) {
                uint32_t location = cuts[cut];
                const Run &secondRun = runAt(second, location);
                uint32_t styleIndex = style(runAt(first, location).style, secondRun.style);
                uint32_t length = cuts[cut + 1] - location;

                if (!secondRun.attachment && !paragraph.runs.empty() && !paragraph.runs.back().attachment
                    && paragraph.runs.back().style == styleIndex) {
                    paragraph.runs.back().length += length;
                    continue;
                }

                paragraph.runs.push_back({location, length, styleIndex, secondRun.attachment});
            }

            result_.resolved.paragraphs.push_back(std::move(paragraph));
        }

        return std::move(result_);
    }

private:
    const ResolvedDocument &a_;
    const ResolvedDocument &b_;
    double t_;
    int32_t colorBase_;
    StyleInterpolation result_;
    std::map<std::pair<uint32_t, uint32_t>, uint32_t> styles_;
    std::map<std::pair<int32_t, int32_t>, int32_t> fonts_;
    std::map<std::pair<int32_t, int32_t>, int32_t> colors_;

    int32_t font(int32_t first, int32_t second) {
        auto key = std::make_pair(first, second);

        if (auto found = fonts_.find(key); found != fonts_.end()) {
            return found->second;
        }

        auto index = static_cast<int32_t>(result_.fonts.size());
        result_.fonts.push_back(key);
        fonts_.emplace(key, index);
        return index;
    }

    int32_t color(int32_t first, int32_t second) {
        auto key = std::make_pair(first, second);

        if (auto found = colors_.find(key); found != colors_.end()) {
            return found->second;
        }

        auto index = colorBase_ + static_cast<int32_t>(result_.colors.size());
        result_.colors.push_back(key);
        colors_.emplace(key, index);
        return index;
    }

    // Colors blend; a gradient on either side switches to `second` at once.
    Fill fill(const Fill &first, const Fill &second) {
        if (first.kind == FillKind::Color && second.kind == FillKind::Color) {
            return {FillKind::Color, color(first.index, second.index)};
        }

        return second;
    }

    uint32_t style(uint32_t first, uint32_t second) {
        auto key = std::make_pair(first, second);

        if (auto found = styles_.find(key); found != styles_.end()) {
            return found->second;
        }

        const ResolvedTextStyle &from = a_.styles[first];
        const ResolvedTextStyle &to = b_.styles[second];
        ResolvedTextStyle style;
        style.font = font(from.font, to.font);
        style.tracking = lerp(from.tracking, to.tracking, t_);
        style.kern = lerp(from.kern, to.kern, t_);
        style.baselineOffset = lerp(from.baselineOffset, to.baselineOffset, t_);
        style.foreground = fill(from.foreground, to.foreground);

        if (from.backgroundColor && to.backgroundColor) {
            style.backgroundColor = color(*from.backgroundColor, *to.backgroundColor);
        } else {
            style.backgroundColor = to.backgroundColor;
        }

        style.underline = to.underline;

        if (to.underline) {
            style.underlineFill = fill(from.underlineFill.value_or(from.foreground), *to.underlineFill);
        }

        style.interactionSet = to.interactionSet;

        auto index = static_cast<uint32_t>(result_.resolved.styles.size());
        result_.resolved.styles.push_back(style);
        styles_.emplace(key, index);
        return index;
    }
};

} // namespace

std::optional<StyleInterpolation> interpolateStyles(
    const ResolvedDocument &a,
    const ResolvedDocument &b,
    double t,
    int32_t colorBase
) {
    if (!sameShape(a, b)) {
        return std::nullopt;
    }

    return Interpolator(a, b, t, colorBase).run();
}

} // namespace atr
