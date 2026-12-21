
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static void (*originalFPS)(id, SEL, NSInteger);
static void (*originalRange)(id, SEL, CAFrameRateRange);

static void forceFPS(id self, SEL cmd, NSInteger fps) {
    originalFPS(self, cmd, 120);
}

static void forceRange(id self, SEL cmd, CAFrameRateRange range) {
    originalRange(self, cmd, CAFrameRateRangeMake(120, 120, 120));
}

void InstallForceProMotion(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    Class cls = [CADisplayLink class];

    Method fps = class_getInstanceMethod(
        cls, @selector(setPreferredFramesPerSecond:)
    );

    if (fps) {
        originalFPS = (void *)method_setImplementation(
            fps, (IMP)forceFPS
        );
    }

    if (@available(iOS 15.0, *)) {
        Method range = class_getInstanceMethod(
            cls, @selector(setPreferredFrameRateRange:)
        );

        if (range) {
            originalRange = (void *)method_setImplementation(
                range, (IMP)forceRange
            );
        }
    }

    NSLog(@"[ForceProMotion] Hooks installed!");
    });
}
