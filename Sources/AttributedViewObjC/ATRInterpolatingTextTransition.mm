// Copyright 2026 Kong Weirui
// SPDX-License-Identifier: MIT

#import "ATRTextTransition.h"

#import <QuartzCore/QuartzCore.h>

#include <algorithm>
#include <cmath>

#if !__has_feature(objc_arc)
#error "AttributedViewObjC must be compiled with ARC."
#endif

namespace {

// CSS ease-in-out, cubic-bezier(0.42, 0, 0.58, 1).
double easeInOut(double x) {
    const double x1 = 0.42, x2 = 0.58;
    auto bezier = [](double t, double p1, double p2) {
        double u = 1 - t;
        return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t;
    };
    double low = 0, high = 1, t = x;

    for (int step = 0; step < 30; ++step) {
        t = (low + high) / 2;

        if (bezier(t, x1, x2) < x) {
            low = t;
        } else {
            high = t;
        }
    }

    return bezier(t, 0, 1);
}

// The step response of a spring parameterized like SwiftUI's
// `spring(duration:bounce:)`: angular frequency 2π / duration, damping ratio
// 1 − bounce (or 1 / (1 + bounce) below zero).
double spring(double duration, double bounce, double t) {
    double omega = 2 * M_PI / duration;
    double zeta = bounce >= 0 ? 1 - bounce : 1 / (1 + bounce);

    if (zeta < 1) {
        double damped = omega * std::sqrt(1 - zeta * zeta);
        return 1 - std::exp(-zeta * omega * t) * (std::cos(damped * t) + zeta * omega / damped * std::sin(damped * t));
    }

    if (zeta == 1) {
        return 1 - std::exp(-omega * t) * (1 + omega * t);
    }

    double root = std::sqrt(zeta * zeta - 1);
    double r1 = -omega * (zeta - root);
    double r2 = -omega * (zeta + root);
    return 1 + (r2 * std::exp(r1 * t) - r1 * std::exp(r2 * t)) / (r1 - r2);
}

} // namespace

// Calls back on every frame without keeping its owner alive.
@interface ATRFrameTicker : NSObject
- (instancetype)initWithHandler:(void (^)(void))handler;
- (void)invalidate;
@end

@implementation ATRFrameTicker {
    void (^_handler)(void);
#if TARGET_OS_OSX
    NSTimer *_timer;
#else
    CADisplayLink *_link;
#endif
}

- (instancetype)initWithHandler:(void (^)(void))handler {
    self = [super init];

    if (self) {
        _handler = [handler copy];
#if TARGET_OS_OSX
        _timer = [NSTimer timerWithTimeInterval:1.0 / 60 target:self selector:@selector(tick) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
#else
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
#endif
    }

    return self;
}

- (void)tick {
    if (_handler) {
        _handler();
    }
}

- (void)invalidate {
    _handler = nil;
#if TARGET_OS_OSX
    [_timer invalidate];
    _timer = nil;
#else
    [_link invalidate];
    _link = nil;
#endif
}

@end

@implementation ATRInterpolatingTextTransition {
    __weak ATRPlatformView *_host;
    CALayer *_overlay;
    CGFloat _scale;
    void (^_completion)(void);
    ATRTextLayout *_from;
    ATRTextLayout *_shown;
    // The new content as the host draws it; frames reuse its appearance.
    ATRRenderSnapshot *_target;
    CFTimeInterval _start;
    ATRFrameTicker *_ticker;
}

- (instancetype)init {
    self = [super init];

    if (self) {
        _curve = ATRTextAnimationCurveSpring;
        _duration = 0.35;
    }

    return self;
}

+ (double)progressForCurve:(ATRTextAnimationCurve)curve
                  duration:(NSTimeInterval)duration
                    bounce:(double)bounce
                   elapsed:(NSTimeInterval)elapsed
                  finished:(BOOL *)finished {
    duration = std::max(duration, 0.001);
    double progress = 1;
    BOOL done = elapsed >= duration;

    switch (curve) {
    case ATRTextAnimationCurveLinear:
        progress = std::clamp(elapsed / duration, 0.0, 1.0);
        break;
    case ATRTextAnimationCurveEaseInOut:
        progress = easeInOut(std::clamp(elapsed / duration, 0.0, 1.0));
        break;
    case ATRTextAnimationCurveSpring:
        progress = spring(duration, std::clamp(bounce, -0.99, 0.99), std::max(elapsed, 0.0));
        // Settled once close and past the nominal duration, or after four.
        done = (elapsed >= duration && std::abs(1 - progress) < 0.002) || elapsed >= duration * 4;
        break;
    }

    if (finished) {
        *finished = done;
    }

    return done ? 1 : progress;
}

- (BOOL)acceptsDocument:(ATRDocument *)to fromDocument:(ATRDocument *)from environment:(ATRTextEnvironment)environment {
    return to && from && [ATRTextLayout canInterpolateFromDocument:from toDocument:to environment:environment];
}

- (BOOL)beginOnHost:(ATRPlatformView *)host snapshot:(ATRGlyphSnapshot *)snapshot completion:(void (^)(void))completion {
    ATRRenderSnapshot *render = snapshot.renderSnapshot;
    CALayer *hostLayer = host.layer;

    if (!render || !hostLayer) {
        return NO;
    }

    _host = host;
    _scale = snapshot.scale;
    _completion = [completion copy];
    _from = render.layout;
    _target = render;
    _overlay = [CALayer layer];
    _overlay.contentsScale = _scale;
    _overlay.actions = @{@"contents": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null};
    [hostLayer addSublayer:_overlay];
    [self draw:_from];
    return YES;
}

- (void)transitionToSnapshot:(ATRGlyphSnapshot *)snapshot {
    ATRRenderSnapshot *render = snapshot.renderSnapshot;

    if (!render) {
        [self finish];
        return;
    }

    // A running animation carries on from what it shows now.
    if (_shown) {
        _from = _shown;
    }

    _target = render;
    _start = CACurrentMediaTime();

    if (!_ticker) {
        __weak ATRInterpolatingTextTransition *weakSelf = self;
        _ticker = [[ATRFrameTicker alloc] initWithHandler:^{
            [weakSelf step];
        }];
    }

    [self step];
}

- (BOOL)relayoutWithSnapshot:(ATRGlyphSnapshot *)snapshot {
    if (!snapshot.renderSnapshot) {
        return NO;
    }

    _target = snapshot.renderSnapshot;

    if (_ticker) {
        [self step];
    }

    return YES;
}

- (void)step {
    BOOL finished = NO;
    double progress = [ATRInterpolatingTextTransition progressForCurve:_curve
                                                              duration:_duration
                                                                bounce:_bounce
                                                               elapsed:CACurrentMediaTime() - _start
                                                              finished:&finished];
    ATRTextLayout *layout = finished ? _target.layout
                                     : [ATRTextLayout layoutInterpolatingFrom:_from to:_target.layout progress:progress];

    if (!layout) {
        layout = _target.layout;
        finished = YES;
    }

    _shown = layout;
    [self draw:layout];

    if (finished) {
        [self finish];
    }
}

- (void)finish {
    [_ticker invalidate];
    _ticker = nil;
    void (^completion)(void) = _completion;
    _completion = nil;

    if (completion) {
        completion();
    }
}

- (void)draw:(ATRTextLayout *)layout {
    ATRPlatformView *host = _host;

    if (!host || !_overlay) {
        return;
    }

    // The host's bounds plus everything the layout draws past them, as the
    // text may be larger or smaller while it changes.
    CGRect extent = host.bounds;

    for (NSUInteger index = 0; index < layout.lineCount; ++index) {
        ATRLineInfo line = [layout lineAtIndex:index];
        CGRect drawn = CGRectMake(
            CGRectGetMinX(line.frame) - 2,
            line.drawnTop,
            CGRectGetWidth(line.frame) + 4,
            line.drawnBottom - line.drawnTop
        );
        extent = CGRectUnion(extent, drawn);
    }

    extent = CGRectIntegral(extent);
    ATRRenderSnapshot *snapshot = layout == _target.layout ? _target : [_target snapshotWithLayout:layout];
    CGImageRef image = [snapshot newImageForRect:extent scale:_scale];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _overlay.frame = extent;
    _overlay.contents = (__bridge id)image;
    [CATransaction commit];

    if (image) {
        CGImageRelease(image);
    }
}

- (void)cancel {
    [_ticker invalidate];
    _ticker = nil;
    _completion = nil;
    [_overlay removeFromSuperlayer];
    _overlay = nil;
    _from = nil;
    _shown = nil;
    _target = nil;
}

@end
