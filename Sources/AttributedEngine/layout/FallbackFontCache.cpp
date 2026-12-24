// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#include "atr/layout/Layout.hpp"

#include "atr/font/FontVariations.hpp"

namespace atr {

CTFontRef FallbackFontCache::fallback(
    int32_t font,
    CTFontRef base,
    CTFontDescriptorRef baseDescriptor,
    CFStringRef string,
    CFRange range,
    bool matchesWidth
) {
    // Created outside the lock; only the lookup is serialized.
    auto created = CFRef<CTFontRef>::adopt(CTFontCreateForString(base, string, range));
    auto name = CFRef<CFStringRef>::adopt(CTFontCopyPostScriptName(created.get()));

    {
        std::lock_guard<std::mutex> lock(mutex_);

        for (const Entry &entry : entries_) {
            if (entry.font == font && CFEqual(entry.name.get(), name.get())) {
                return entry.fallback.get();
            }
        }
    }

    if (auto weight = variationValue(base, axis::weight); weight && !axisRange(created.get(), axis::weight)) {
        created = faceOfWeight(created.get(), *weight, string, range);
    }

    auto adapted = followVariations(base, baseDescriptor, created.get(), matchesWidth);
    std::lock_guard<std::mutex> lock(mutex_);

    // Another thread may have added it meanwhile.
    for (const Entry &entry : entries_) {
        if (entry.font == font && CFEqual(entry.name.get(), name.get())) {
            return entry.fallback.get();
        }
    }

    entries_.push_back({font, name, adapted});
    return entries_.back().fallback.get();
}

} // namespace atr
