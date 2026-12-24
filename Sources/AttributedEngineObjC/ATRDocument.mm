// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRDocument+Internal.h"

#import "ATRFont+Internal.h"
#import "ATRTextLayout+Internal.h"

#include <algorithm>
#include <map>
#include <mutex>
#include <vector>

#if !__has_feature(objc_arc)
#error "AttributedEngineObjC must be compiled with ARC."
#endif

namespace {

std::u16string makeUTF16(NSString *string) {
    std::u16string result(string.length, u'\0');
    [string getCharacters:reinterpret_cast<unichar *>(result.data())
                    range:NSMakeRange(0, string.length)];
    return result;
}

} // namespace

@implementation ATRDocument {
    std::shared_ptr<const atr::Document> _document;
    // Resolved once so every layout of this document shares it.
    atr::ResolvedDocument _resolved;
    NSArray<ATRFontSpec *> *_fontSpecs;
    ATRFontSpec *_defaultFontSpec;
    // Set for a document whose fonts were realized ahead, for every
    // environment.
    std::shared_ptr<const atr::FontTable> _fixedFontTable;
    std::mutex _fontTableMutex;
    std::map<std::pair<uint8_t, uint8_t>, std::shared_ptr<const atr::FontTable>> _fontTables;
    NSArray<ATRPlatformColor *> *_colors;
}

- (instancetype)initWithDocument:(std::shared_ptr<const atr::Document>)document
                       fontSpecs:(NSArray<ATRFontSpec *> *)fontSpecs
                          colors:(NSArray<ATRPlatformColor *> *)colors
                 defaultFontSpec:(ATRFontSpec *)defaultFontSpec {
    self = [super init];

    if (self) {
        _document = std::move(document);
        _resolved = atr::resolve(*_document);
        _fontSpecs = [fontSpecs copy];
        _colors = [colors copy];
        _defaultFontSpec = defaultFontSpec;
    }

    return self;
}

- (instancetype)initWithDocument:(std::shared_ptr<const atr::Document>)document
                        resolved:(atr::ResolvedDocument)resolved
                       fontTable:(std::shared_ptr<const atr::FontTable>)fontTable
                       fontSpecs:(NSArray<ATRFontSpec *> *)fontSpecs
                          colors:(NSArray<ATRPlatformColor *> *)colors
                 defaultFontSpec:(ATRFontSpec *)defaultFontSpec {
    self = [super init];

    if (self) {
        _document = std::move(document);
        _resolved = std::move(resolved);
        _fixedFontTable = std::move(fontTable);
        _fontSpecs = [fontSpecs copy];
        _colors = [colors copy];
        _defaultFontSpec = defaultFontSpec;
    }

    return self;
}

- (std::shared_ptr<const atr::Document>)sharedEngineDocument {
    return _document;
}

- (NSArray<ATRPlatformColor *> *)colors {
    return _colors;
}

- (NSArray<ATRFontSpec *> *)fontSpecs {
    return _fontSpecs;
}

- (ATRFontSpec *)defaultFontSpec {
    return _defaultFontSpec;
}

- (std::shared_ptr<const atr::FontTable>)fontTableForEnvironment:(ATRTextEnvironment)environment {
    if (_fixedFontTable) {
        return _fixedFontTable;
    }

    auto key = std::make_pair(uint8_t(environment.contentSizeCategory), uint8_t(environment.legibilityWeight));

    {
        std::lock_guard<std::mutex> lock(_fontTableMutex);

        if (auto found = _fontTables.find(key); found != _fontTables.end()) {
            return found->second;
        }
    }

    // Built outside the lock: realizing fonts calls into the platform.
    auto table = std::make_shared<atr::FontTable>();
    ATRRealizedFont defaultFont = ATRRealizeFont(_defaultFontSpec, atr::ResolvedFont{}, environment);
    table->defaultFont = std::move(defaultFont.font);
    table->defaultBase = std::move(defaultFont.base);
    table->defaultFontFallbacks = std::move(defaultFont.fallbacks);
    table->defaultMatchesFallbackWidth = _defaultFontSpec.values.matchesFallbackWidth;

    for (const atr::ResolvedFont &font : _resolved.fonts) {
        ATRFontSpec *spec = font.spec == atr::kDefaultFont ? _defaultFontSpec : _fontSpecs[font.spec];
        ATRRealizedFont realized = ATRRealizeFont(spec, font, environment);
        table->fonts.push_back(std::move(realized.font));
        table->bases.push_back(std::move(realized.base));
        table->fontFallbacks.push_back(std::move(realized.fallbacks));
        table->matchesFallbackWidth.push_back(spec.values.matchesFallbackWidth);
    }

    std::lock_guard<std::mutex> lock(_fontTableMutex);
    // A table another thread finished first wins, so every layout of one
    // environment shares one fallback cache.
    return _fontTables.emplace(key, std::move(table)).first->second;
}

- (const atr::Document &)engineDocument {
    return *_document;
}

- (const atr::ResolvedDocument &)resolvedDocument {
    return _resolved;
}

- (NSUInteger)fontCount {
    return _fontSpecs.count;
}

- (NSUInteger)colorCount {
    return _colors.count;
}

- (NSUInteger)gradientCount {
    return _document->gradients().size();
}

- (NSUInteger)attachmentCount {
    return _document->attachments().size();
}

- (NSUInteger)interactionCount {
    return _document->interactions().size();
}

- (ATRGesture)gestureForInteraction:(uint32_t)interaction {
    const atr::Gesture &gesture = _document->interactions().at(interaction);
    return {
        static_cast<ATRGestureKind>(gesture.kind),
        gesture.tapCount,
        gesture.minimumPressDuration,
    };
}

- (ATRAttachmentDescriptor)attachmentDescriptorAtIndex:(NSUInteger)index {
    const atr::AttachmentDescriptor &descriptor = _document->attachments().at(index);
    ATRAttachmentDescriptor result = {};
    result.sizeKind = static_cast<ATRAttachmentSizeKind>(descriptor.sizeKind);
    result.width = descriptor.width;
    result.height = descriptor.height;

    if (descriptor.maxWidth) {
        result.fields |= ATRAttachmentFieldMaxWidth;
        result.maxWidth = *descriptor.maxWidth;
    }

    if (descriptor.maxHeight) {
        result.fields |= ATRAttachmentFieldMaxHeight;
        result.maxHeight = *descriptor.maxHeight;
    }

    result.alignmentKind = static_cast<ATRAttachmentAlignmentKind>(descriptor.alignmentKind);
    result.alignmentOffset = descriptor.alignmentOffset;
    result.pipeline = static_cast<ATRImagePipeline>(descriptor.pipeline);
    result.kind = static_cast<ATRAttachmentKind>(descriptor.kind);

    if (descriptor.inferredHeight) {
        result.fields |= ATRAttachmentFieldInferredHeight;
    }

    if (descriptor.contentWidth && descriptor.contentHeight) {
        result.fields |= ATRAttachmentFieldContentSize;
        result.contentWidth = *descriptor.contentWidth;
        result.contentHeight = *descriptor.contentHeight;
    }

    return result;
}

- (NSRange)rangeForInteraction:(uint32_t)interaction {
    auto range = _resolved.interactionRanges.at(interaction);
    return NSMakeRange(range.first, range.second);
}

- (NSUInteger)textLength {
    return _resolved.length();
}

- (BOOL)hasSameTextAsDocument:(ATRDocument *)document {
    return _resolved.hasSameText(document.resolvedDocument);
}

- (NSString *)textInRange:(NSRange)range {
    std::u16string text = _resolved.text(
        static_cast<uint32_t>(range.location),
        static_cast<uint32_t>(range.length)
    );
    return [NSString stringWithCharacters:reinterpret_cast<const unichar *>(text.data())
                                   length:text.size()];
}

- (ATRFontSpec *)fontSpecAtIndex:(NSUInteger)index {
    return _fontSpecs[index];
}

- (ATRPlatformColor *)colorAtIndex:(NSUInteger)index {
    return _colors[index];
}

- (ATRTextLayout *)layoutWithContainer:(ATRTextContainer)container
                       truncationToken:(NSString *)truncationToken {
    return [self layoutWithContainer:container truncationToken:truncationToken attachmentContentSizes:nil];
}

- (ATRTextLayout *)layoutWithContainer:(ATRTextContainer)container
                       truncationToken:(NSString *)truncationToken
                attachmentContentSizes:(NSDictionary<NSNumber *, NSValue *> *)attachmentContentSizes {
    return [self layoutWithContainer:container
                     truncationToken:truncationToken
              attachmentContentSizes:attachmentContentSizes
                      previousLayout:nil];
}

- (ATRTextLayout *)layoutWithContainer:(ATRTextContainer)container
                       truncationToken:(NSString *)truncationToken
                attachmentContentSizes:(NSDictionary<NSNumber *, NSValue *> *)attachmentContentSizes
                        previousLayout:(ATRTextLayout *)previousLayout {
    return [self layoutWithContainer:container
                         environment:ATRTextEnvironmentDefault
                     truncationToken:truncationToken
              attachmentContentSizes:attachmentContentSizes
                      previousLayout:previousLayout];
}

- (ATRTextLayout *)layoutWithContainer:(ATRTextContainer)container
                           environment:(ATRTextEnvironment)environment
                       truncationToken:(NSString *)truncationToken
                attachmentContentSizes:(NSDictionary<NSNumber *, NSValue *> *)attachmentContentSizes
                        previousLayout:(ATRTextLayout *)previousLayout {
    atr::Container engineContainer;
    engineContainer.width = container.width;
    engineContainer.maxHeight = container.maxHeight;
    engineContainer.maxLines = container.maximumNumberOfLines;
    engineContainer.lineHeightMode = static_cast<atr::LineHeightMode>(container.lineHeightMode);

    if (truncationToken) {
        engineContainer.truncationToken = makeUTF16(truncationToken);
    }

    for (NSNumber *key in attachmentContentSizes) {
        CGSize size = CGSizeZero;
        [attachmentContentSizes[key] getValue:&size size:sizeof(size)];
        engineContainer.attachmentContentSizes[key.unsignedIntValue] = {size.width, size.height};
    }

    // Lines from another environment were set in other fonts.
    BOOL reusable = previousLayout.document == self && ATRTextEnvironmentEqual(previousLayout.environment, environment);
    const atr::Layout *previous = reusable ? &previousLayout.engineLayout : nullptr;
    auto fonts = [self fontTableForEnvironment:environment];
    auto layout = atr::computeLayout(*_document, _resolved, *fonts, engineContainer, previous);
    return [[ATRTextLayout alloc] initWithLayout:std::move(layout)
                                        document:self
                                       container:container
                                     environment:environment
                                 truncationToken:truncationToken
                          attachmentContentSizes:attachmentContentSizes];
}

- (NSString *)plainText {
    std::u16string text;

    for (size_t index = 0; index < _resolved.paragraphs.size(); ++index) {
        const atr::ResolvedParagraph &paragraph = _resolved.paragraphs[index];

        if (index > 0) {
            text.push_back(u'\n');
        }

        for (const atr::Run &run : paragraph.runs) {
            if (!run.attachment) {
                text.append(paragraph.text, run.location, run.length);
                continue;
            }

            const auto &label = _document->attachments()[*run.attachment].accessibilityLabel;

            if (label) {
                text.append(*label);
            }
        }
    }

    return [NSString stringWithCharacters:reinterpret_cast<const unichar *>(text.data())
                                   length:text.size()];
}

- (NSString *)fontTableDumpForEnvironment:(ATRTextEnvironment)environment {
    auto table = [self fontTableForEnvironment:environment];
    auto describe = [](CTFontRef font) {
        auto name = atr::CFRef<CFStringRef>::adopt(CTFontCopyPostScriptName(font));
        std::string result = [(__bridge NSString *)name.get() UTF8String];
        result += " " + atr::formatNumber(CTFontGetSize(font));
        auto variation = atr::CFRef<CFDictionaryRef>::adopt(CTFontCopyVariation(font));
        std::vector<std::pair<uint32_t, double>> axes;

        if (variation) {
            CFIndex count = CFDictionaryGetCount(variation.get());
            std::vector<const void *> keys(count);
            std::vector<const void *> values(count);
            CFDictionaryGetKeysAndValues(variation.get(), keys.data(), values.data());

            for (CFIndex index = 0; index < count; ++index) {
                int64_t tag = 0;
                double value = 0;
                CFNumberGetValue(static_cast<CFNumberRef>(keys[index]), kCFNumberSInt64Type, &tag);
                CFNumberGetValue(static_cast<CFNumberRef>(values[index]), kCFNumberDoubleType, &value);
                axes.push_back({uint32_t(tag), value});
            }
        }

        std::sort(axes.begin(), axes.end());

        for (const auto &[tag, value] : axes) {
            char code[5] = {char(tag >> 24), char(tag >> 16), char(tag >> 8), char(tag), 0};
            result += std::string(" ") + code + "=" + atr::formatNumber(value);
        }

        return result;
    };

    std::string output = "default = " + describe(table->defaultFont.get());

    for (size_t index = 0; index < table->fonts.size(); ++index) {
        output += "\nf" + std::to_string(index) + " = " + describe(table->fonts[index].get());
    }

    return [[NSString alloc] initWithBytes:output.data() length:output.size() encoding:NSUTF8StringEncoding];
}

- (NSString *)resolvedDump {
    std::string output = _resolved.dump();
    return [[NSString alloc] initWithBytes:output.data()
                                    length:output.size()
                                  encoding:NSUTF8StringEncoding];
}

- (NSString *)dump {
    std::string output = _document->dump();
    output += "\n---";

    for (NSUInteger index = 0; index < _fontSpecs.count; ++index) {
        output += "\nf" + std::to_string(index) + " = " + _fontSpecs[index].dumpDescription.UTF8String;
    }

    for (NSUInteger index = 0; index < _colors.count; ++index) {
        output += "\nc" + std::to_string(index) + " = " + _colors[index].description.UTF8String;
    }

    return [[NSString alloc] initWithBytes:output.data()
                                    length:output.size()
                                  encoding:NSUTF8StringEncoding];
}

@end
