#import "uYouPlus.h"
#import <YouTubeHeader/YTMainAppVideoPlayerOverlayViewController.h>

@interface YTSpeedmasterController : NSObject <YTResponder>
@property (nonatomic, assign) CGPoint uytPressOrigin;
@property (nonatomic, assign) CGFloat uytStartX;
@property (nonatomic, retain) YTPlayerBarController *uytScrubber;
- (void)explicitDeactivateSpeedmaster;
- (void)speedmasterDidLongPressWithRecognizer:(UILongPressGestureRecognizer *)gesture;
@end

@interface YTMainAppVideoPlayerOverlayViewController (UYTSlideToSeek)
- (CGFloat)mediaTime;
@end

@interface YTInlinePlayerBarContainerView (UYTSlideToSeek)
- (CGFloat)scrubXForScrubRange:(CGFloat)range;
@end

@interface YTPlayerBarController (UYTSlideToSeek)
- (BOOL)isScrubbingEnabled;
- (BOOL)isLinearLive;
- (void)startScrubbingWithGestureOriginatingInPlayerBar:(BOOL)inBar;
- (void)didScrubToPoint:(CGPoint)point;
- (void)endScrubbingWithGestureOriginatingInPlayerBar:(BOOL)inBar seekSource:(int)source;
@end

// Newer players no longer read speedMasterArm2FastForwardWithoutSeekBySliding.
// Keep the usual hold for 2x until the user actually slides horizontally.
%hook YTSpeedmasterController
%property (nonatomic, assign) CGPoint uytPressOrigin;
%property (nonatomic, assign) CGFloat uytStartX;
%property (nonatomic, retain) YTPlayerBarController *uytScrubber;

- (void)speedmasterDidLongPressWithRecognizer:(UILongPressGestureRecognizer *)gesture {
    CGPoint point = [gesture locationInView:gesture.view];
    if (gesture.state == UIGestureRecognizerStateBegan) {
        self.uytPressOrigin = point;
        return %orig;
    }

    YTPlayerBarController *bar = self.uytScrubber;
    if (gesture.state == UIGestureRecognizerStateChanged) {
        CGFloat dx = point.x - self.uytPressOrigin.x;
        if (!bar) {
            if (fabs(dx) <= gesture.allowableMovement || fabs(dx) <= fabs(point.y - self.uytPressOrigin.y)) return %orig;

            YTMainAppVideoPlayerOverlayViewController *overlay = (id)[self parentResponder];
            if (![overlay isKindOfClass:%c(YTMainAppVideoPlayerOverlayViewController)]) return %orig;
            bar = overlay.playerBarController;
            if (![bar isScrubbingEnabled] || [bar isLinearLive] || !bar.playerBar) return %orig;
            CGFloat duration = overlay.totalTime;
            if (!isfinite(duration) || duration <= 0 || !isfinite(overlay.mediaTime)) return %orig;

            // Convert progress to the bar's coordinate space, including its
            // insets, so the first movement is relative to the playhead.
            self.uytStartX = [bar.playerBar scrubXForScrubRange:overlay.mediaTime / duration];
            self.uytScrubber = bar;
            [self explicitDeactivateSpeedmaster];
            [bar startScrubbingWithGestureOriginatingInPlayerBar:NO];
        }
        [bar didScrubToPoint:CGPointMake(self.uytStartX + dx, 0)];
        return;
    }

    if (!bar) return %orig;
    self.uytScrubber = nil;
    if (gesture.state != UIGestureRecognizerStateEnded) {
        [bar didScrubToPoint:CGPointMake(self.uytStartX, 0)];
    }
    // Same seek source as a native drag that starts on the playhead.
    [bar endScrubbingWithGestureOriginatingInPlayerBar:NO seekSource:6];
}
%end

%ctor {
    Class speed = %c(YTSpeedmasterController);
    Class overlay = %c(YTMainAppVideoPlayerOverlayViewController);
    Class bar = %c(YTPlayerBarController);
    if (IS_ENABLED(kSlideToSeek) &&
        [speed instancesRespondToSelector:@selector(speedmasterDidLongPressWithRecognizer:)] &&
        [speed instancesRespondToSelector:@selector(explicitDeactivateSpeedmaster)] &&
        [speed instancesRespondToSelector:@selector(parentResponder)] &&
        [overlay instancesRespondToSelector:@selector(mediaTime)] &&
        [overlay instancesRespondToSelector:@selector(totalTime)] &&
        [overlay instancesRespondToSelector:@selector(playerBarController)] &&
        [bar instancesRespondToSelector:@selector(playerBar)] &&
        [%c(YTInlinePlayerBarContainerView) instancesRespondToSelector:@selector(scrubXForScrubRange:)] &&
        [bar instancesRespondToSelector:@selector(isScrubbingEnabled)] &&
        [bar instancesRespondToSelector:@selector(isLinearLive)] &&
        [bar instancesRespondToSelector:@selector(startScrubbingWithGestureOriginatingInPlayerBar:)] &&
        [bar instancesRespondToSelector:@selector(didScrubToPoint:)] &&
        [bar instancesRespondToSelector:@selector(endScrubbingWithGestureOriginatingInPlayerBar:seekSource:)]) {
        %init;
    }
}
