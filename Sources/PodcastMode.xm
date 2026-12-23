#import "uYouPlus.h"
#import "UYTLog.h"
#import "UYTVoiceFilter.h"
#import <YouTubeHeader/YTPlaybackData.h>
#import <objc/runtime.h>
#import <atomic>

// Podcast mode: calms boomy, vibrating voices (the filter itself is in UYTVoiceFilter.h).
//
// YouTube normally hands compressed audio straight to iOS, where nothing can change it. Three of its own switches
// lead through a newer path that decodes first and runs a list of audio processors, with one that multiplies by 1.
// Podcast mode turns them on and filters in that processor. YouTube reads the switches whenever it loads a player,
// so turning the mode on counts from the next video; its strength changes right away. When a format can't be decoded
// (surround, protected videos), YouTube plays it the usual way, without the filter. While the mode is off, the
// switches keep YouTube's own values.

// Matches the struct in -[HAMAudioProcessor configureWithFormat:]
typedef struct {
    double sampleRate;
    unsigned int channelCount;
} UYTAudioFormat;

@interface UYTVoiceFilterBox : NSObject {
@public
    UYTVoiceFilter filter;
}
@end

@implementation UYTVoiceFilterBox
@end

@interface YTIVideoDetails (UYTPodcastMode)
@property (nonatomic, assign, readwrite) int musicVideoType;
@property (nonatomic, copy, readwrite) NSString *author;
@end

static std::atomic<bool> gPlayingMusic(false);

static int UYTPodcastLevel(void) {
    NSInteger level = [[NSUserDefaults standardUserDefaults] integerForKey:kPodcastMode];
    return level < 0 || level > 3 ? 0 : (int)level;
}

static BOOL UYTIsMusic(YTPlaybackData *data) {
    @try {
        YTIVideoDetails *details = data.playerResponse.playerData.videoDetails;
        if (!details) return NO;
        // YouTube's automatic channels for songs
        if ([details respondsToSelector:@selector(author)] && [details.author hasSuffix:@" - Topic"]) return YES;
        if (![details respondsToSelector:@selector(musicVideoType)]) return NO;
        switch (details.musicVideoType) {
            case 1: // song (ATV)
            case 2: // official music video
            case 3: // user upload of a song
            case 5: // other official music
            case 6: // the user's own upload
            case 7: // music live stream
            case 9:
                return YES;
            default: // 0 not music, 4 interviews and other extras, 8 podcast episode
                return NO;
        }
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static char kVoiceFilterBox;

%hook YTHotConfigIosClientGlobalConfigImpl
- (BOOL)hamplayerEnableSampleBufferAudioTrackRenderer { return UYTPodcastLevel() > 0 ? YES : %orig; }
- (BOOL)hamplayerPreferSampleBufferAudioTrackRendererDecoding { return UYTPodcastLevel() > 0 ? YES : %orig; }
- (BOOL)hamplayerEnableUnityGainAudioProcessor { return UYTPodcastLevel() > 0 ? YES : %orig; }
%end

%hook HAMGainAudioProcessor
- (BOOL)configureWithFormat:(UYTAudioFormat)format {
    BOOL ready = %orig;
    UYTVoiceFilterBox *box = [UYTVoiceFilterBox new];
    BOOL supported = UYTVoiceConfigure(&box->filter, format.sampleRate, format.channelCount);
    int level = gPlayingMusic ? 0 : UYTPodcastLevel();
    if (supported) UYTVoiceStart(&box->filter, level);
    objc_setAssociatedObject(self, &kVoiceFilterBox, box, OBJC_ASSOCIATION_RETAIN);
    UYTDebugInfo(@"[Podcast] %@ at %.0f Hz, %u channels, strength %d%@", supported ? @"filter ready" : @"format not supported",
                 format.sampleRate, format.channelCount, level, gPlayingMusic ? @" (music)" : @"");
    return ready;
}

- (long long)processInput:(const float *)input frameCount:(long long)count output:(float *)output forSampleBuffer:(id)buffer {
    long long frames = %orig;
    UYTVoiceFilterBox *box = objc_getAssociatedObject(self, &kVoiceFilterBox);
    if (box && output && frames > 0) {
        UYTVoiceProcess(&box->filter, output, (long)frames, gPlayingMusic ? 0 : UYTPodcastLevel());
    }
    return frames;
}

- (void)reset {
    %orig;
    UYTVoiceFilterBox *box = objc_getAssociatedObject(self, &kVoiceFilterBox);
    if (box) UYTVoiceReset(&box->filter);
}
%end

%hook YTPlayerViewController
- (void)playbackController:(id)controller didActivateVideo:(id)video withPlaybackData:(YTPlaybackData *)data {
    gPlayingMusic = UYTIsMusic(data);
    %orig;
}
%end

%ctor {
    %init;
}
