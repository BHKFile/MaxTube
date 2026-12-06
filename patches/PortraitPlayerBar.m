#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <os/log.h>

@interface UIView (MaxTubePlayerLayout)
- (int)playerViewLayout;
- (UIView *)playerBar;
- (UIView *)renderingView;
@end

// YouTube 21.47.6 uses layout 2 for the small player on the watch page.
static const int SmallWatchPlayerLayout = 2;
static Class playerOverlayClass;
static Class playerViewClass;
static void (*originalSetFrame)(UIView *, SEL, CGRect);

static UIView *ancestorView(UIView *view, Class viewClass) {
    for (; view && ![view isKindOfClass:viewClass]; view = view.superview) {}
    return view;
}

static CGRect visibleVideoBounds(UIView *overlay) {
    CGRect bounds = overlay.bounds;
    UIView *player = ancestorView(overlay.superview, playerViewClass);
    UIView *renderer = [player renderingView];
    if (renderer.window && renderer.window == overlay.window && !CGRectIsEmpty(renderer.bounds)) {
        return CGRectIntersection(bounds, [overlay convertRect:renderer.bounds fromView:renderer]);
    }
    // The full-width watch overlay is the viewport before its renderer is attached.
    CGFloat width = CGRectGetWidth(bounds);
    CGFloat height = CGRectGetHeight(bounds);
    return width >= 1.2 * height && width <= 3 * height ? bounds : CGRectNull;
}

static void setPortraitPlayerBarFrame(UIView *bar, SEL selector, CGRect frame) {
    UIView *container = bar.superview;
    UIView *overlay = ancestorView(container, playerOverlayClass);
    UIWindow *window = overlay.window;
    if (!window || [overlay playerBar] != bar ||
        UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        CGRectGetWidth(window.bounds) >= CGRectGetHeight(window.bounds) ||
        [overlay playerViewLayout] != SmallWatchPlayerLayout ||
        CGRectIsEmpty(frame)) {
        originalSetFrame(bar, selector, frame);
        return;
    }

    CGRect video = visibleVideoBounds(overlay);
    if (!CGRectIsEmpty(video)) {
        video = [container convertRect:video fromView:overlay];
    }
    CGFloat gap = CGRectGetMaxY(video) - CGRectGetMaxY(frame);
    BOOL correct = !CGRectIsEmpty(video) && gap >= 28 && gap < 0.5 * CGRectGetHeight(video);
    static BOOL loggedWatchLayout;
    if (!loggedWatchLayout && !CGRectIsEmpty(video)) {
        loggedWatchLayout = YES;
        os_log(OS_LOG_DEFAULT, "[MaxTube PlayerBar v2] portrait watch layout: gap=%{public}.1f pt", gap);
    }
    if (correct) {
        frame.origin.y += gap;
        static BOOL loggedCorrection;
        if (!loggedCorrection) {
            loggedCorrection = YES;
            os_log(OS_LOG_DEFAULT, "[MaxTube PlayerBar v2] corrected by %{public}.1f pt", gap);
        }
    }
    originalSetFrame(bar, selector, frame);
}

__attribute__((constructor)) static void installPortraitPlayerBarFix(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        playerOverlayClass = objc_getClass("YTMainAppVideoPlayerOverlayView");
        playerViewClass = objc_getClass("YTPlayerView");
        Class barClass = objc_getClass("YTInlinePlayerBarContainerView");
        SEL selector = @selector(setFrame:);
        Method method = class_getInstanceMethod(barClass, selector);
        if (!method || !class_getInstanceMethod(playerOverlayClass, @selector(playerViewLayout)) ||
            !class_getInstanceMethod(playerOverlayClass, @selector(playerBar)) ||
            !class_getInstanceMethod(playerViewClass, @selector(renderingView))) {
            os_log_error(OS_LOG_DEFAULT, "[MaxTube PlayerBar v2] expected YouTube view classes are unavailable");
            return;
        }

        originalSetFrame = (typeof(originalSetFrame))method_getImplementation(method);
        IMP replacement = (IMP)setPortraitPlayerBarFrame;
        if (!class_addMethod(barClass, selector, replacement, method_getTypeEncoding(method))) {
            method_setImplementation(method, replacement);
        }
        os_log(OS_LOG_DEFAULT, "[MaxTube PlayerBar v2] installed frame hook");
    });
}
