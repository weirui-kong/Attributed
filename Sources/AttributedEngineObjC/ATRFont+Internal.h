// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRFont.h"

#include "atr/layout/Layout.hpp"
#include "atr/resolve/Resolve.hpp"
#include "atr/support/CFRef.hpp"

#include <CoreText/CoreText.h>

struct ATRRealizedFont {
    atr::CFRef<CTFontRef> font;
    // The variation-free descriptor `font` was made from, so the engine can
    // vary it again (atr::varyFont).
    atr::CFRef<CTFontDescriptorRef> base;
    // Fallbacks of `font`, shared by every document that uses it.
    std::shared_ptr<atr::FallbackFontCache> fallbacks;
};

// The CTFont for `spec` with `refinements` in `environment`. Thread-safe;
// platform lookups (text-style sizes and weights) are cached per process.
ATRRealizedFont ATRRealizeFont(
    ATRFontSpec *_Nonnull spec,
    const atr::ResolvedFont &refinements,
    ATRTextEnvironment environment
);

// Text without a font: the body text style on iOS, the system font size on
// macOS.
ATRFontSpec *_Nonnull ATRDefaultFontSpec(void);
