// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTileController.h"

#include <algorithm>
#include <cmath>
#include <unordered_map>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

namespace {

constexpr CGFloat kDefaultTileHeight = 256;

// Each render request stamps its layer; only the latest request may install
// its bitmap. Content generations alone can't tell apart two requests for
// the same layer with the same content, such as after a height change.
NSString *const kRequestKey = @"ATRRenderRequest";

NSDictionary<NSString *, id<CAAction>> *disabledActions() {
    static NSDictionary<NSString *, id<CAAction>> *actions = @{
        @"contents": NSNull.null,
        @"position": NSNull.null,
        @"bounds": NSNull.null,
        @"transform": NSNull.null,
        @"contentsScale": NSNull.null,
        @"hidden": NSNull.null,
    };
    return actions;
}

// What a tile was last drawn for. The last tile's rect ends with the bounds,
// which can change while the content stays the same.
struct DrawnTile {
    uint64_t generation;
    CGRect rect;
};

} // namespace

@implementation ATRTileController {
    __weak CALayer *_hostLayer;
    uint64_t _generation;
    uint64_t _requestCounter;
    CGFloat _scale;
    CALayer *_surface;
    uint64_t _surfaceGeneration;
    CGRect _surfaceRect;
    NSMutableDictionary<NSNumber *, CALayer *> *_tiles;
    std::unordered_map<NSInteger, DrawnTile> _drawnTiles;
    NSUInteger _rendersInFlight;
    NSMutableArray<void (^)(void)> *_renderedBlocks;
}

- (instancetype)initWithHostLayer:(CALayer *)hostLayer {
    self = [super init];

    if (self) {
        _hostLayer = hostLayer;
        _tileHeight = kDefaultTileHeight;
        _generation = 1;
        _tiles = [NSMutableDictionary dictionary];
        _renderedBlocks = [NSMutableArray array];
    }

    return self;
}

- (void)setTileHeight:(CGFloat)tileHeight {
    CGFloat value = tileHeight > 0 ? tileHeight : kDefaultTileHeight;

    if (_tileHeight != value) {
        _tileHeight = value;
        [self removeTiles];
    }
}

- (void)invalidateContent {
    _generation += 1;
}

- (void)updateScale:(CGFloat)scale {
    if (scale != _scale) {
        _scale = scale;
        _generation += 1;
    }
}

- (CALayer *)makeLayer {
    CALayer *layer = [CALayer layer];
    layer.actions = disabledActions();
    layer.hidden = _hidden;
    // Below every subview, also those there before a tile scrolls into view.
    layer.zPosition = -1;
    [_hostLayer addSublayer:layer];

#if TARGET_OS_OSX
    // In AppKit's flipped layer tree, contents render upside down;
    // counter-flip so bitmaps drawn top-down stay upright. UIKit layers
    // already display them upright.
    if (layer.contentsAreFlipped) {
        layer.affineTransform = CGAffineTransformMakeScale(1, -1);
    }
#endif

    return layer;
}

- (void)renderSurfaceInBounds:(CGRect)bounds scale:(CGFloat)scale snapshot:(ATRSnapshotProvider)snapshot {
    [self updateScale:scale];
    [self removeTiles];

    if (!_surface) {
        _surface = [self makeLayer];
    }

    if (_surfaceGeneration == _generation && CGRectEqualToRect(_surfaceRect, bounds)) {
        return;
    }

    _surfaceGeneration = _generation;
    _surfaceRect = bounds;
    [self renderRect:bounds intoLayer:_surface snapshot:snapshot()];
}

- (void)renderTilesInBounds:(CGRect)bounds
              visibleRegion:(CGRect)visibleRegion
                      scale:(CGFloat)scale
                   snapshot:(ATRSnapshotProvider)snapshot {
    [self updateScale:scale];
    [_surface removeFromSuperlayer];
    _surface = nil;
    _surfaceGeneration = 0;

    CGFloat tileHeight = _tileHeight;
    auto tileCount = static_cast<NSInteger>(std::ceil(CGRectGetHeight(bounds) / tileHeight));
    NSInteger firstNeeded = 0;
    NSInteger lastNeeded = -1;

    if (!CGRectIsNull(visibleRegion) && !CGRectIsEmpty(visibleRegion) && tileCount > 0) {
        firstNeeded = std::max<NSInteger>(0, std::floor(CGRectGetMinY(visibleRegion) / tileHeight) - 1);
        lastNeeded = std::min<NSInteger>(tileCount - 1, std::ceil(CGRectGetMaxY(visibleRegion) / tileHeight));
    }

    // Tiles stay a little longer than they are prefetched, so scrolling back
    // and forth doesn't redraw them.
    for (NSNumber *key in _tiles.allKeys) {
        NSInteger index = key.integerValue;

        if (index < firstNeeded - 1 || index > lastNeeded + 1 || index >= tileCount) {
            [_tiles[key] removeFromSuperlayer];
            [_tiles removeObjectForKey:key];
            _drawnTiles.erase(index);
        }
    }

    ATRRenderSnapshot *resolved = nil;

    for (NSInteger index = firstNeeded; index <= lastNeeded; ++index) {
        CGFloat top = index * tileHeight;
        CGRect rect = CGRectMake(0, top, CGRectGetWidth(bounds), std::min(tileHeight, CGRectGetHeight(bounds) - top));
        CALayer *layer = _tiles[@(index)];

        if (!layer) {
            layer = [self makeLayer];
            _tiles[@(index)] = layer;
        } else if (const DrawnTile &drawn = _drawnTiles[index];
                   drawn.generation == _generation && CGRectEqualToRect(drawn.rect, rect)) {
            continue;
        }

        _drawnTiles[index] = {_generation, rect};
        resolved = resolved ?: snapshot();
        [self renderRect:rect intoLayer:layer snapshot:resolved];
    }
}

- (void)renderRect:(CGRect)rect intoLayer:(CALayer *)layer snapshot:(ATRRenderSnapshot *)snapshot {
    CGFloat scale = _scale;
    layer.bounds = CGRectMake(0, 0, CGRectGetWidth(rect), CGRectGetHeight(rect));
    layer.position = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    layer.contentsScale = scale;

    if (!_rendersAsynchronously) {
        // Supersedes any asynchronous request still in flight for the layer.
        [layer setValue:nil forKey:kRequestKey];
        layer.contents = (__bridge_transfer id)[snapshot newImageForRect:rect scale:scale];
        return;
    }

    _requestCounter += 1;
    _rendersInFlight += 1;
    NSNumber *request = @(_requestCounter);
    [layer setValue:request forKey:kRequestKey];
    __weak CALayer *weakLayer = layer;
    __weak ATRTileController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageRef image = [snapshot newImageForRect:rect scale:scale];

        dispatch_async(dispatch_get_main_queue(), ^{
            CALayer *target = weakLayer;

            if ([[target valueForKey:kRequestKey] isEqual:request]) {
                target.contents = (__bridge id)image;
            }

            if (image) {
                CGImageRelease(image);
            }

            [weakSelf renderDidFinish];
        });
    });
}

- (void)setHidden:(BOOL)hidden {
    _hidden = hidden;
    _surface.hidden = hidden;

    for (CALayer *layer in _tiles.allValues) {
        layer.hidden = hidden;
    }
}

- (void)performWhenRendered:(void (^)(void))block {
    if (_rendersInFlight == 0) {
        block();
    } else {
        [_renderedBlocks addObject:[block copy]];
    }
}

- (void)renderDidFinish {
    _rendersInFlight -= 1;

    if (_rendersInFlight > 0) {
        return;
    }

    NSArray<void (^)(void)> *blocks = [_renderedBlocks copy];
    [_renderedBlocks removeAllObjects];

    for (void (^block)(void) in blocks) {
        block();
    }
}

- (void)removeTiles {
    for (CALayer *layer in _tiles.allValues) {
        [layer removeFromSuperlayer];
    }

    [_tiles removeAllObjects];
    _drawnTiles.clear();
}

- (void)removeAllLayers {
    [self removeTiles];
    [_surface removeFromSuperlayer];
    _surface = nil;
    _surfaceGeneration = 0;
}

- (NSIndexSet *)renderedTileIndexes {
    NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];

    for (NSNumber *key in _tiles) {
        [indexes addIndex:key.unsignedIntegerValue];
    }

    return indexes;
}

@end
