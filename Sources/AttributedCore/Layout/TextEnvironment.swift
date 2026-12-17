// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

package import AttributedEngineObjC

#if canImport(UIKit)
import UIKit
#endif

public extension Attributed {
enum ContentSizeCategory: UInt8, Hashable, Sendable, CaseIterable {
    case extraSmall
    case small
    case medium
    case large
    case extraLarge
    case extraExtraLarge
    case extraExtraExtraLarge
    case accessibilityMedium
    case accessibilityLarge
    case accessibilityExtraLarge
    case accessibilityExtraExtraLarge
    case accessibilityExtraExtraExtraLarge
}

enum LegibilityWeight: UInt8, Hashable, Sendable {
    case regular
    // The Bold Text accessibility setting.
    case bold
}

// The settings besides the container that decide how fonts are realized: a
// layout input, like the container width. Fonts tied to a text style follow
// it; fixed fonts do not. macOS has neither setting.
struct TextEnvironment: Hashable, Sendable {
    public var contentSizeCategory: ContentSizeCategory
    public var legibilityWeight: LegibilityWeight

    public init(
        contentSizeCategory: ContentSizeCategory = .large,
        legibilityWeight: LegibilityWeight = .regular
    ) {
        self.contentSizeCategory = contentSizeCategory
        self.legibilityWeight = legibilityWeight
    }

    public static let `default` = Self()

#if canImport(UIKit)
    public init(traitCollection: UITraitCollection) {
        self.init(engineValue: ATRTextEnvironmentMake(traitCollection))
    }
#endif
}
}

extension Attributed.TextEnvironment {
    package init(engineValue: ATRTextEnvironment) {
        self.init(
            contentSizeCategory: Attributed.ContentSizeCategory(rawValue: engineValue.contentSizeCategory.rawValue)!,
            legibilityWeight: Attributed.LegibilityWeight(rawValue: engineValue.legibilityWeight.rawValue)!
        )
    }

    package var engineValue: ATRTextEnvironment {
        ATRTextEnvironment(
            contentSizeCategory: ATRContentSizeCategory(rawValue: contentSizeCategory.rawValue)!,
            legibilityWeight: ATRLegibilityWeight(rawValue: legibilityWeight.rawValue)!
        )
    }
}
