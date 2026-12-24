// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#pragma once

#include "atr/document/Document.hpp"

namespace atr {

// The default font spec is supplied by the facade, outside the font table.
constexpr int32_t kDefaultFont = -1;

// A font spec with the per-axis refinements that apply to a run. The facade
// realizes each one as a CTFont for an environment.
struct ResolvedFont {
    int32_t spec = kDefaultFont;
    std::optional<double> weight;
    std::optional<double> width;
    std::optional<double> size;

    bool hasRefinements() const { return weight || width || size; }
    bool operator==(const ResolvedFont &other) const = default;
};

constexpr uint32_t kNoInteractionSet = UINT32_MAX;

// U+FFFC stands in for an attachment in paragraph text.
constexpr char16_t kAttachmentCharacter = u'\uFFFC';

// A text style with inheritance applied and every field concrete.
struct ResolvedTextStyle {
    // Index into ResolvedDocument::fonts, or kDefaultFont for the default
    // spec without refinements.
    int32_t font = kDefaultFont;
    double tracking = 0;
    Fill foreground;
    std::optional<int32_t> backgroundColor;
    double kern = 0;
    double baselineOffset = 0;
    std::optional<Underline> underline;
    // Set whenever `underline` is: the explicit fill, else the foreground.
    std::optional<Fill> underlineFill;
    // Index into ResolvedDocument::interactionSets.
    uint32_t interactionSet = kNoInteractionSet;

    bool operator==(const ResolvedTextStyle &other) const;
};

struct ResolvedParagraphStyle {
    TextAlignment alignment = TextAlignment::Natural;
    // Never Natural after resolution: natural paragraphs take the direction
    // of their first strong character, defaulting to left-to-right.
    WritingDirection direction = WritingDirection::LeftToRight;
    double lineSpacing = 0;
    double paragraphSpacing = 0;
};

// A maximal range of paragraph text with one resolved style. Attachments
// are always their own one-character run.
struct Run {
    uint32_t location = 0;
    uint32_t length = 0;
    uint32_t style = 0;
    std::optional<uint32_t> attachment;
};

struct ResolvedParagraph {
    ResolvedParagraphStyle style;
    // Style of the paragraph scope itself; sizes an empty paragraph.
    uint32_t paragraphTextStyle = 0;
    // Where the paragraph starts in the document text.
    uint32_t start = 0;
    std::u16string text;
    std::vector<Run> runs;
};

// Document text that copies as `text` instead of itself.
struct CopyRange {
    uint32_t location = 0;
    uint32_t length = 0;
    std::u16string text;

    uint32_t end() const { return location + length; }
};

struct ResolvedDocument {
    std::vector<ResolvedTextStyle> styles;
    // Entries below the number of font specs the document uses are those
    // specs without refinements, at their own index; refined combinations
    // follow. So a document without refinements indexes fonts by spec.
    std::vector<ResolvedFont> fonts;
    // Interaction IDs that apply to a run, innermost first, at most one per
    // gesture key. Equal sets share one index.
    std::vector<std::vector<uint32_t>> interactionSets;
    // Indexed by interaction ID: the UTF-16 location and length of the
    // interaction's span in the document text, where paragraphs are joined
    // by one newline and each attachment is one U+FFFC.
    std::vector<std::pair<uint32_t, uint32_t>> interactionRanges;

    // The outermost overrides of copied text, sorted, disjoint, and never
    // empty.
    std::vector<CopyRange> copyRanges;

    // Length of the document text in the same index space.
    uint32_t length() const;
    // Document text for a range in the same index space.
    std::u16string text(uint32_t location, uint32_t length) const;
    // Index of the last paragraph starting at or before `offset`.
    size_t paragraphContaining(uint32_t offset) const;
    bool hasSameText(const ResolvedDocument &other) const;
    std::vector<ResolvedParagraph> paragraphs;

    // Stable text form for tests.
    std::string dump() const;
};

ResolvedDocument resolve(const Document &document);

} // namespace atr
