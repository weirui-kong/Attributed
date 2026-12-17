// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextLayout.h"

#include <memory>

#include "atr/layout/Layout.hpp"

@interface ATRTextLayout ()

- (nonnull instancetype)initWithLayout:(std::shared_ptr<const atr::Layout>)layout
                              document:(nonnull ATRDocument *)document
                             container:(ATRTextContainer)container
                           environment:(ATRTextEnvironment)environment
                       truncationToken:(nullable NSString *)truncationToken
                attachmentContentSizes:(nullable NSDictionary<NSNumber *, NSValue *> *)attachmentContentSizes
    NS_DESIGNATED_INITIALIZER;

@property (nonatomic, readonly) const atr::Layout &engineLayout;

@end
