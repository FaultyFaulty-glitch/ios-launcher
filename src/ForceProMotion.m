// Adapted from FaultyFaulty-glitch/ForceProMotion @ 69479d7 for opt-in game launch.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <MetalKit/MTKView.h>
#import <objc/runtime.h>

static const NSInteger targetFPS = 120;
static void (*originalFPS)(CADisplayLink *, SEL, NSInteger);
API_AVAILABLE(ios(15.0))
static void (*originalRange)(CADisplayLink *, SEL, CAFrameRateRange);
static void (*originalInterval)(CADisplayLink *, SEL, NSInteger);
static void (*originalAdd)(CADisplayLink *, SEL, NSRunLoop *, NSRunLoopMode);

static void (*originalMetalFPS)(MTKView *, SEL, NSInteger);
static void (*originalMetalDidMove)(MTKView *, SEL);

// UIKit can implement one setter in terms of another. Let nested calls through.
static _Thread_local BOOL applyingRate;

API_AVAILABLE(ios(15.0))
static CAFrameRateRange targetRange(void) {
    return CAFrameRateRangeMake(targetFPS, targetFPS, targetFPS);
}

static void forceFPS(CADisplayLink *link, SEL cmd, NSInteger fps) {
    if (applyingRate) return originalFPS(link, cmd, fps);
    applyingRate = YES;
    originalFPS(link, cmd, targetFPS);
    applyingRate = NO;
}

API_AVAILABLE(ios(15.0))
static void forceRange(CADisplayLink *link, SEL cmd, CAFrameRateRange range) {
    if (applyingRate) return originalRange(link, cmd, range);
    applyingRate = YES;
    originalRange(link, cmd, targetRange());
    applyingRate = NO;
}

API_AVAILABLE(ios(15.0))
static void requestRate(CADisplayLink *link) {
    if (originalRange) {
        link.preferredFrameRateRange = targetRange();
    } else if (originalFPS) {
        link.preferredFramesPerSecond = targetFPS;
    }
}

API_AVAILABLE(ios(15.0))
static void forceInterval(CADisplayLink *link, SEL cmd, NSInteger interval) {
    if (applyingRate) return originalInterval(link, cmd, interval);
    // This legacy API takes a frame divisor. One requests every refresh.
    applyingRate = YES;
    originalInterval(link, cmd, 1);
    applyingRate = NO;
    requestRate(link);
}

API_AVAILABLE(ios(15.0))
static void addToLoop(CADisplayLink *link, SEL cmd, NSRunLoop *loop, NSRunLoopMode mode) {
    originalAdd(link, cmd, loop, mode);
    requestRate(link);
}

// MTKView shares the setter's name with CADisplayLink, but has its own IMP.
// Keep the display-link hooks active if MetalKit updates its internal link.
static void forceMetalFPS(MTKView *view, SEL cmd, NSInteger fps) {
    originalMetalFPS(view, cmd, targetFPS);
}

// Some apps never call the setter. Apply the preference once on attachment
// without starting a paused view or changing how the app triggers drawing.
static void metalDidMove(MTKView *view, SEL cmd) {
    originalMetalDidMove(view, cmd);
    if (view.window && view.preferredFramesPerSecond != targetFPS) {
        view.preferredFramesPerSecond = targetFPS;
    }
}

#define FPM_HOOK(method, saved, replacement) do { \
    Method m = (method); \
    if (m) { \
        saved = (__typeof__(saved))method_getImplementation(m); \
        method_setImplementation(m, (IMP)replacement); \
    } \
} while (0)

API_AVAILABLE(ios(15.0))
void InstallForceProMotion(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    @autoreleasepool {
        Class cls = [CADisplayLink class];
        FPM_HOOK(class_getInstanceMethod(cls, @selector(setPreferredFrameRateRange:)),
                 originalRange, forceRange);
        FPM_HOOK(class_getInstanceMethod(cls, @selector(setPreferredFramesPerSecond:)),
                 originalFPS, forceFPS);
        FPM_HOOK(class_getInstanceMethod(cls, sel_registerName("setFrameInterval:")),
                 originalInterval, forceInterval);
        FPM_HOOK(class_getInstanceMethod(cls, @selector(addToRunLoop:forMode:)),
                 originalAdd, addToLoop);

        Class metal = [MTKView class];
        FPM_HOOK(class_getInstanceMethod(metal, @selector(setPreferredFramesPerSecond:)),
                 originalMetalFPS, forceMetalFPS);

        // If didMoveToWindow is inherited, install a local override. Never
        // replace UIView's implementation for unrelated views.
        SEL moved = @selector(didMoveToWindow);
        Method method = class_getInstanceMethod(metal, moved);
        if (method) {
            originalMetalDidMove = (__typeof__(originalMetalDidMove))method_getImplementation(method);
            if (!class_addMethod(metal, moved, (IMP)metalDidMove, method_getTypeEncoding(method))) {
                method_setImplementation(method, (IMP)metalDidMove);
            }
        }
    }
    });
}
