#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@interface UIView (MaxTubePlayerOverlay)
- (int)playerViewLayout;
- (CGRect)videoRect;
- (BOOL)isPlayerRenderingFrameAdjustedForEngagementPanel;
- (CGRect)playerBarFrameForPlayerBarHeight:(CGFloat)height;
@end

// YouTube 21.47.6 uses layout 2 for the small player on the watch page.
static const int SmallWatchPlayerLayout = 2;
static CGRect (*originalPlayerBarFrame)(UIView *, SEL, CGFloat);

static CGRect portraitPlayerBarFrame(UIView *overlay, SEL selector, CGFloat height) {
    CGRect frame = originalPlayerBarFrame(overlay, selector, height);
    UIWindowScene *scene = overlay.window.windowScene;
    if (scene.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        !UIInterfaceOrientationIsPortrait(scene.interfaceOrientation) ||
        [overlay playerViewLayout] != SmallWatchPlayerLayout ||
        [overlay isPlayerRenderingFrameAdjustedForEngagementPanel] ||
        CGRectIsEmpty(frame)) {
        return frame;
    }

    CGRect bounds = overlay.bounds;
    CGRect video = CGRectIntersection(bounds, [overlay videoRect]);
    if (CGRectIsEmpty(video) || CGRectGetWidth(video) < 0.9 * CGRectGetWidth(bounds)) {
        return frame;
    }

    // Keep normal spacing and only correct a bar visibly inside the video.
    CGFloat gap = CGRectGetMaxY(video) - CGRectGetMaxY(frame);
    if (gap >= 16 && gap < 0.5 * CGRectGetHeight(video)) {
        frame.origin.y += gap;
    }
    return frame;
}

__attribute__((constructor)) static void installPortraitPlayerBarFix(void) {
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (![version isEqualToString:@"21.47.6"]) {
        return;
    }

    Class overlay = NSClassFromString(@"YTMainAppVideoPlayerOverlayView");
    SEL selector = @selector(playerBarFrameForPlayerBarHeight:);
    Method method = class_getInstanceMethod(overlay, selector);
    if (!method ||
        !class_getInstanceMethod(overlay, @selector(playerViewLayout)) ||
        !class_getInstanceMethod(overlay, @selector(videoRect)) ||
        !class_getInstanceMethod(overlay, @selector(isPlayerRenderingFrameAdjustedForEngagementPanel))) {
        return;
    }

    originalPlayerBarFrame = (typeof(originalPlayerBarFrame))method_getImplementation(method);
    method_setImplementation(method, (IMP)portraitPlayerBarFrame);
}
