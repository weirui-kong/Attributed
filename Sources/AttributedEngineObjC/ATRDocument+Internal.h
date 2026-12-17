// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRDocument.h"
#import "ATRFont.h"

#include <memory>

#include "atr/document/Document.hpp"
#include "atr/layout/Layout.hpp"

@interface ATRDocument ()

- (nonnull instancetype)initWithDocument:(std::shared_ptr<const atr::Document>)document
                               fontSpecs:(nonnull NSArray<ATRFontSpec *> *)fontSpecs
                                  colors:(nonnull NSArray<ATRPlatformColor *> *)colors
                         defaultFontSpec:(nonnull ATRFontSpec *)defaultFontSpec
    NS_DESIGNATED_INITIALIZER;

// A document whose fonts are already realized, used as is for every
// environment: the styles between two documents during an animation.
- (nonnull instancetype)initWithDocument:(std::shared_ptr<const atr::Document>)document
                                resolved:(atr::ResolvedDocument)resolved
                               fontTable:(std::shared_ptr<const atr::FontTable>)fontTable
                               fontSpecs:(nonnull NSArray<ATRFontSpec *> *)fontSpecs
                                  colors:(nonnull NSArray<ATRPlatformColor *> *)colors
                         defaultFontSpec:(nonnull ATRFontSpec *)defaultFontSpec
    NS_DESIGNATED_INITIALIZER;

@property (nonatomic, readonly) std::shared_ptr<const atr::Document> sharedEngineDocument;
@property (nonatomic, readonly, nonnull) NSArray<ATRPlatformColor *> *colors;
@property (nonatomic, readonly, nonnull) NSArray<ATRFontSpec *> *fontSpecs;
@property (nonatomic, readonly, nonnull) ATRFontSpec *defaultFontSpec;
@property (nonatomic, readonly) const atr::Document &engineDocument;
@property (nonatomic, readonly) const atr::ResolvedDocument &resolvedDocument;
// Built on first use per environment and kept; thread-safe.
- (std::shared_ptr<const atr::FontTable>)fontTableForEnvironment:(ATRTextEnvironment)environment;

@end
