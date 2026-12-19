#import "uYouPlus.h"
#import "UYTLog.h"
#import <YouTubeHeader/YTPlayerView.h>
#import <YouTubeHeader/YTWatchLayerViewController.h>
#import <dlfcn.h>
#import <objc/runtime.h>

// One tap on the floating miniplayer should open the video (YouTube 21.x).
//
// YouTube turns off user interaction on YTPlayerView while it sits in the miniplayer
// (-[YTPlayerView setPlayerViewLayout:]), so touches there reach only the miniplayer: one tap
// expands it, two taps resize it. The expand tap waits up to 0.3 s for a possible second tap.
//
// iSponsorBlock replaces -[YTPlayerView hitTest:withEvent:] to reach its own views outside the
// player and doesn't check userInteractionEnabled. With it, a tap on the miniplayer can land in the
// player overlay. Normally the seek preview (YTBigBoardOverlayView) is the view hit there, which the
// overlay ignores. When the touch lands on YTMainAppVideoPlayerOverlayView itself, its own tap
// ("show controls") fires at once and cancels the expand tap, so the miniplayer only shows its
// controls. Double taps still work, because a single-tap recognizer can't cancel a double-tap one.
//
// The hook below applies UIKit's rule again (no touches for hidden, transparent or disabled views).
// It has to wrap iSponsorBlock's hook, which never calls the original and is installed at the end of
// -[YTAppDelegate application:didFinishLaunchingWithOptions:], so it's installed after that.

@interface YTWatchLayerViewController (UYTMiniplayerTap)
- (BOOL)canExpandWatchFlow;
- (NSInteger)watchViewLayout;
- (id)currentWatchController;
@end

static NSString *UYTImageOf(IMP imp) {
    Dl_info info;
    if (imp && dladdr((const void *)imp, &info) && info.dli_fname) {
        return [@(info.dli_fname) lastPathComponent];
    }
    return @"?";
}

static NSString *UYTHitTestOwner(void) {
    Method method = class_getInstanceMethod(objc_getClass("YTPlayerView"), @selector(hitTest:withEvent:));
    return method ? UYTImageOf(method_getImplementation(method)) : @"none";
}

static BOOL UYTInFloatingMiniplayer(UIView *view) {
    Class videoView = objc_getClass("YTWatchFloatingMiniplayerVideoView");
    for (UIView *v = view; v && videoView; v = v.superview) {
        if ([v isKindOfClass:videoView]) return YES;
    }
    return NO;
}

static NSString *UYTDescribeView(UIView *view) {
    if (!view) return @"nil";
    return [NSString stringWithFormat:@"%@%@%@", NSStringFromClass(view.class),
        view.hidden ? @" hidden" : @"", view.alpha < 0.01 ? @" transparent" : @""];
}

%group UYTMiniplayerHitTest
%hook YTPlayerView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.userInteractionEnabled || self.hidden || self.alpha < 0.01) return nil;
    return %orig;
}
%end
%end

// What the debug report (Settings → uYouEnhanced → Debug Logs) shows if a tap still doesn't open the video.
%group UYTMiniplayerTapLog
%hook YTMainAppVideoPlayerOverlayViewController
- (void)didTapBackground:(UIGestureRecognizer *)recognizer {
    @try {
        UIView *overlay = [recognizer isKindOfClass:UIGestureRecognizer.class] ? recognizer.view : nil;
        if (overlay && UYTInFloatingMiniplayer(overlay)) {
            CGPoint point = [recognizer locationInView:overlay];
            UIView *hit = [overlay hitTest:point withEvent:nil];
            UIView *preview = nil;
            Class previewClass = objc_getClass("YTBigBoardOverlayView");
            for (UIView *subview in overlay.subviews) {
                if (previewClass && [subview isKindOfClass:previewClass]) preview = subview;
            }
            CGRect frame = preview ? preview.frame : CGRectZero;
            UYTDebugWarn(@"[Miniplayer] tap went to the player controls instead of opening the video: at %.0f,%.0f of %.0fx%.0f, view there %@, seek preview %@ at %.0f,%.0f %.0fx%.0f, player view %@, player hit test from %@",
                point.x, point.y, overlay.bounds.size.width, overlay.bounds.size.height, UYTDescribeView(hit),
                UYTDescribeView(preview), frame.origin.x, frame.origin.y, frame.size.width, frame.size.height,
                overlay.superview.userInteractionEnabled ? @"takes touches" : @"ignores touches", UYTHitTestOwner());
        }
    } @catch (NSException *e) {}
    %orig;
}
%end

%hook YTWatchLayerViewController
- (void)minibarViewControllerDidRequestWatchExpansion {
    @try {
        BOOL canExpand = ![self respondsToSelector:@selector(canExpandWatchFlow)] || [self canExpandWatchFlow];
        BOOL hasWatch = ![self respondsToSelector:@selector(currentWatchController)] || [self currentWatchController] != nil;
        if (!canExpand || !hasWatch) {
            UYTDebugWarn(@"[Miniplayer] YouTube ignored a request to open the video: watch layout %ld, watch controller %@",
                [self respondsToSelector:@selector(watchViewLayout)] ? (long)[self watchViewLayout] : -1L, hasWatch ? @"yes" : @"none");
        }
    } @catch (NSException *e) {}
    %orig;
}
%end
%end

%ctor {
    %init(UYTMiniplayerTapLog);
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            if (!objc_getClass("YTPlayerView")) return;
            NSString *before = UYTHitTestOwner();
            %init(UYTMiniplayerHitTest);
            UYTDebugInfo(@"[Miniplayer] player hit test respects disabled interaction again (wrapped %@'s)", before);
        });
    }];
}
