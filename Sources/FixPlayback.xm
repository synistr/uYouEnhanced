
#import "uYouPlus.h"
#import "UYTLog.h"

#import <YouTubeHeader/YTIHamplayerConfig.h>
#import <YouTubeHeader/YTIHamplayerHotConfig.h>
#import <YouTubeHeader/YTHotConfig.h>
#import <YouTubeHeader/MLInnerTubePlayerConfig.h>
#import <YouTubeHeader/MLDefaultPlayerViewFactory.h>
#import <YouTubeHeader/MLPlayerPool.h>
#import <YouTubeHeader/MLPlayerPoolImpl.h>
#import <YouTubeHeader/MLVideoDecoderFactory.h>
#import <YouTubeHeader/MLVideo.h>
#import <YouTubeHeader/YTMainAppVideoPlayerOverlayViewController.h>
#import <YouTubeHeader/YTPlayerViewController.h>
#import <YouTubeHeader/YTWatchController.h>

@interface YTWatchController (uYouFixPlayback)
- (void)reload;
@end

@interface YTGLMediaPlayerViewFactory : NSObject
@end

#pragma mark - [1] Render path: force HAM render view to METAL (YTUHD / YouPiP)

%group gFixPlaybackRenderer

static void UYTFixForceRenderTypeBase(YTIHamplayerConfig *hamplayerConfig) {
    if (!hamplayerConfig) return;
    if (hamplayerConfig.renderViewType != HAMPLAYER_RENDER_VIEW_TYPE_METAL) {
        hamplayerConfig.renderViewType = HAMPLAYER_RENDER_VIEW_TYPE_METAL;
    }
}

static void UYTFixForceRenderTypeHot(YTIHamplayerHotConfig *hotConfig) {
    if (!hotConfig) return;
    if (hotConfig.renderViewType != HAMPLAYER_RENDER_VIEW_TYPE_METAL) {
        hotConfig.renderViewType = HAMPLAYER_RENDER_VIEW_TYPE_METAL;
    }
}

static void UYTFixForceRenderType(YTHotConfig *config) {
    if (!config) return;
    UYTFixForceRenderTypeHot(config.hamplayerHotConfig);
}

%hook MLPlayerPoolImpl
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLPlayerPool
- (BOOL)canUsePlayerView:(id)playerView forVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLDefaultPlayerViewFactory
- (id)hamPlayerViewForVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (id)hamPlayerViewForPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (BOOL)canUsePlayerView:(id)playerView forVideo:(MLVideo *)video playerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%hook MLVideoDecoderFactory
- (void)prepareDecoderForFormatDescription:(id)formatDescription delegateQueue:(id)delegateQueue {
    UYTFixForceRenderTypeHot((YTIHamplayerHotConfig *)[self valueForKey:@"_hotConfig"]);
    %orig;
}
- (void)prepareDecoderForFormatDescription:(id)formatDescription setPixelBufferTypeOnlyIfEmpty:(BOOL)setPixelBufferTypeOnlyIfEmpty delegateQueue:(id)delegateQueue {
    UYTFixForceRenderTypeHot((YTIHamplayerHotConfig *)[self valueForKey:@"_hotConfig"]);
    %orig;
}
%end

%hook YTGLMediaPlayerViewFactory
- (BOOL)canUsePlayerView:(id)playerView forPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
- (id)hamPlayerViewForPlayerConfig:(MLInnerTubePlayerConfig *)playerConfig {
    UYTFixForceRenderType((YTHotConfig *)[self valueForKey:@"_hotConfig"]);
    UYTFixForceRenderTypeBase(playerConfig.hamplayerConfig);
    return %orig;
}
%end

%end

#pragma mark - [2] Safety net: reload the watch controller on the classic playback error

%group gFixPlayback

static NSTimeInterval uytLastPlaybackReload = 0;

%hook YTMainAppVideoPlayerOverlayViewController
- (void)handleError:(NSError *)error {
    if (error && [error.domain isEqualToString:@"com.google.ios.youtube.ErrorDomain.playback"] && error.code == 14) {
        YTPlayerViewController *playerViewController = (YTPlayerViewController *)self.parentViewController;
        if (![playerViewController.UIDelegate isKindOfClass:%c(YTWatchController)]) return;
        YTWatchController *watchController = (YTWatchController *)playerViewController.UIDelegate;
        NSTimeInterval now = [[NSProcessInfo processInfo] systemUptime];
        if (now - uytLastPlaybackReload < 10.0) {
            UYTDebugWarn(@"FixPlayback: playback error 14 repeated — suppressing reload loop");
            return;
        }
        uytLastPlaybackReload = now;
        dispatch_async(dispatch_get_main_queue(), ^{
            [watchController reload];
        });
        return;
    }
    %orig;
}
%end

%end

%ctor {
    if (!IS_ENABLED(kFixPlaybackIssues)) return;
    %init(gFixPlaybackRenderer);
    %init(gFixPlayback);
    UYTDebugInfo(@"[uYouPlus] FixPlayback: renderer and error 14 hooks installed");
}