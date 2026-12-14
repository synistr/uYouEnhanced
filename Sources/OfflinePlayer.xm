#import "OfflineUI.h"
#import <AVKit/AVKit.h>

@interface PlayerVC : UIViewController
@property (nonatomic, readonly) UIView *artworkImageView;
@property (nonatomic, readonly) UIImageView *backgroundImageView;
@property (nonatomic, readonly) UIButton *playPlayerButton, *nextPlayerButton, *previousPlayerButton;
@property (nonatomic, readonly) UIButton *repeatPlayerButton, *shufflePlayerButton, *lyricsButton, *optionsButton;
@property (nonatomic, readonly) UILabel *currentTime, *totalTime, *songTitle, *channel, *totalSongs;
@property (nonatomic, readonly) UISlider *slider;
@property (nonatomic, readonly) UITextView *lyricsView;
@property (nonatomic, readonly) BOOL isShowingLyricsView;
@property (nonatomic, readonly) UIBarButtonItem *playButton, *nextButton, *previousButton, *closeButton;
@end

@interface LNPopupController : NSObject
@property (nonatomic, readonly) UIViewController *containerController, *currentContentController;
@end
@interface LNPopupBar : UIView
@property (nonatomic, readonly) LNPopupController *_barDelegate;
@property (nonatomic, readonly) UIProgressView *progressView;
@property (nonatomic, readonly) UIImageView *imageView;
@property (nonatomic) NSInteger progressViewStyle;
@property (nonatomic, copy) NSDictionary *titleTextAttributes, *subtitleTextAttributes;
@end

// Update the dock itself so the interactive popup also ends at this
// edge and no sliver of the expanded player remains below the mini player.
@interface YTScrollableNavigationController : UINavigationController
@property (nonatomic, readonly) UIViewController *popupContentViewController;
@end

@interface YTAppView : UIView
@property (nonatomic, readonly) UIView *pivotBarView;
@end

// Scrolling can restore the player while the floating tabs are still off
// screen. Bringing the tabs back doesn't resize their sibling, so LNPopup
// otherwise keeps the closed frame it calculated without the tabs.
%hook YTAppView
- (void)showPivotBar {
    %orig;
    for (UIView *host in self.subviews) {
        YTScrollableNavigationController *nav = (id)host.nextResponder;
        if ([nav isKindOfClass:%c(YTScrollableNavigationController)] &&
            [nav respondsToSelector:@selector(popupContentViewController)] &&
            [nav.popupContentViewController isKindOfClass:%c(PlayerVC)]) {
            [host setNeedsLayout];
        }
    }
}
%end

%hook YTScrollableNavigationController
// LNPopup normally fills the home-indicator area with another material.
// Our bar floats above the pivot, so let the page show through underneath.
- (BOOL)shouldExtendPopupBarUnderSafeArea {
    if ([self.popupContentViewController isKindOfClass:%c(PlayerVC)]) return NO;
    return %orig;
}
- (UIEdgeInsets)insetsForBottomDockingView {
    UIEdgeInsets insets = %orig;
    UIView *host = self.viewIfLoaded;
    if (host && [self.popupContentViewController isKindOfClass:%c(PlayerVC)]) {
        insets.bottom = MAX(insets.bottom, UYOfflineInsets(host).bottom);
    }
    return insets;
}
%end

%hook LNPopupController
- (CGRect)_frameForClosedPopupBar {
    CGRect frame = %orig;
    UIView *container = self.containerController.viewIfLoaded;
    if (container && [self.currentContentController isKindOfClass:%c(PlayerVC)]) {
        UIEdgeInsets safe = UYOfflineInsets(container);
        CGRect bounds = container.bounds;
        CGFloat left = MAX(CGRectGetMinX(frame), CGRectGetMinX(bounds) + safe.left);
        CGFloat right = MIN(CGRectGetMaxX(frame), CGRectGetMaxX(bounds) - safe.right);
        if (right - left > 20) {
            frame.origin.x = left;
            frame.size.width = right - left;
        }
        frame.origin.y = MIN(frame.origin.y, CGRectGetMaxY(bounds) - safe.bottom - frame.size.height);
        frame = CGRectInset(frame, MAX(10, (frame.size.width - 690)/2), 0);
    }
    return frame;
}
%end

// YouTube supplies the glass or blur and any page/theme tint. The
// floating bar keeps its effect view private, directly behind its items.
static void UYMatchPivotMaterial(UIVisualEffectView *material, UIView *host) {
    YTAppView *app = (id)host.superview;
    UIView *pivot = [app respondsToSelector:@selector(pivotBarView)] ? app.pivotBarView : nil;
    UIVisualEffectView *source = nil;
    for (UIView *view in pivot.subviews) {
        if ([view isKindOfClass:UIVisualEffectView.class] && !view.hidden) {
            source = (UIVisualEffectView *)view;
            break;
        }
    }
    UIVisualEffect *effect = source.effect, *current = material.effect;
    if (effect != current && ![effect isEqual:current]) material.effect = effect;
    material.overrideUserInterfaceStyle = source.overrideUserInterfaceStyle;
    material.contentView.backgroundColor = source.contentView.backgroundColor;
    UIColor *fill = source.backgroundColor ?: pivot.backgroundColor;
    material.backgroundColor = fill ?: (effect ? nil : UIColor.secondarySystemBackgroundColor);
}

%hook LNPopupBar
// UIKit can temporarily remove the toolbar's button views on a theme
// change. Keep the last measured space until the buttons are laid out.
- (void)_updateTitleInsetsForProminentBar:(UIEdgeInsets *)insets {
    %orig;
    if (!insets || ![self._barDelegate.currentContentController isKindOfClass:%c(PlayerVC)]) return;
    BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    CGFloat *trailing = rtl ? &insets->left : &insets->right;
    NSNumber *last = objc_getAssociatedObject(self, _cmd);
    if (*trailing <= 0) *trailing = last.doubleValue;
    else if (*trailing != last.doubleValue)
        objc_setAssociatedObject(self, _cmd, @(*trailing), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)layoutSubviews {
    %orig;
    if (![self._barDelegate.currentContentController isKindOfClass:%c(PlayerVC)]) return;
    if (![self.tintColor isEqual:UIColor.labelColor]) self.tintColor = UIColor.labelColor;
    UIVisualEffectView *material = objc_getAssociatedObject(self, @selector(progressViewStyle));
    if (!material) {
        material = [[UIVisualEffectView alloc] initWithEffect:nil];
        objc_setAssociatedObject(self, @selector(progressViewStyle), material, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        self.progressViewStyle = 2;
        self.titleTextAttributes = @{NSFontAttributeName: [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold],
                                     NSForegroundColorAttributeName: UIColor.labelColor};
        self.subtitleTextAttributes = @{NSFontAttributeName: [UIFont systemFontOfSize:13],
                                        NSForegroundColorAttributeName: UIColor.secondaryLabelColor};
        self.progressView.progressTintColor = UYAccent();
        self.progressView.trackTintColor = UIColor.tertiarySystemFillColor;
        material.userInteractionEnabled = NO;
        [self insertSubview:material atIndex:0];
        self.imageView.contentMode = UIViewContentModeScaleAspectFill;
        UYRound(self.imageView, 20);
    }
    material.frame = self.bounds;
    CGFloat radius = CGRectGetHeight(self.bounds) / 2;
    UYRound(self, radius);
    UYRound(material, radius);
    UYMatchPivotMaterial(material, self.superview);
}
%end

@interface UYPlayerLayout : NSObject
@property (nonatomic) CGSize size;
@property (nonatomic) UIEdgeInsets insets;
@property (nonatomic) BOOL dirty;
@property (nonatomic) UIImageView *cover;
@property (nonatomic) UILabel *title, *artist, *position;
@property (nonatomic) CAGradientLayer *wash;
@property (nonatomic, weak) AVRoutePickerView *route;
@property (nonatomic, weak) UIImage *lastImage;
@end

@implementation UYPlayerLayout
- (instancetype)initWithPlayer:(PlayerVC *)p {
    if (!(self = [super init])) return nil;
    UIView *root = p.view;
    for (UIView *v in root.subviews) {
        if ([v isKindOfClass:AVRoutePickerView.class]) _route = (AVRoutePickerView *)v;
    }
    NSArray *controls = @[p.playPlayerButton, p.previousPlayerButton, p.nextPlayerButton, p.repeatPlayerButton,
                          p.shufflePlayerButton, p.optionsButton, p.lyricsButton, p.currentTime, p.totalTime,
                          p.slider, p.lyricsView];
    UYManualLayout(root, _route ? [controls arrayByAddingObject:_route] : controls);
    // The original square artwork rebuilds its width constraint on every
    // layout pass. Keep it as uYou’s image source outside the layout tree.
    [p.artworkImageView removeFromSuperview];
    _wash = [CAGradientLayer layer];
    [root.layer insertSublayer:_wash atIndex:0];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFit;
    UYRound(_cover, 18);
    [root insertSubview:_cover belowSubview:p.lyricsView];
    _title = UYLabel(23, UIFontWeightBold, UIColor.labelColor);
    _artist = UYLabel(16, UIFontWeightRegular, UIColor.secondaryLabelColor);
    _position = UYLabel(13, UIFontWeightSemibold, UIColor.secondaryLabelColor);
    _position.textAlignment = NSTextAlignmentCenter;
    for (UILabel *label in @[_title, _artist, _position]) [root addSubview:label];
    for (UILabel *label in @[p.currentTime, p.totalTime]) {
        label.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightMedium];
        label.textColor = UIColor.secondaryLabelColor;
    }
    p.totalTime.textAlignment = NSTextAlignmentRight;
    UIImage *thumb = [UYIcon(@"circle.fill", 15) imageWithTintColor:UYAccent() renderingMode:UIImageRenderingModeAlwaysOriginal];
    [p.slider setThumbImage:thumb forState:UIControlStateNormal];
    [p.slider setThumbImage:[UYIcon(@"circle.fill", 21) imageWithTintColor:UYAccent()
        renderingMode:UIImageRenderingModeAlwaysOriginal] forState:UIControlStateHighlighted];
    return self;
}

// Sample artwork only when the track changes. The gradient fades out before
// the text, keeping the controls legible even with very bright album covers.
- (void)updateCover:(UIImage *)image {
    if (_lastImage == image && _wash.colors) return;
    if (_lastImage && image) {
        UYFade(_cover);
        UYFade(_title);
        UYFade(_artist);
    }
    _lastImage = _cover.image = image;
    unsigned char pixel[4] = {68, 80, 104, 255};
    if (image.CGImage) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
        if (context) {
            CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
            CGContextDrawImage(context, CGRectMake(0,0,1,1), image.CGImage);
            CGContextRelease(context);
        }
        CGColorSpaceRelease(space);
    }
    UIColor *tone = [UIColor colorWithRed:pixel[0]/255. green:pixel[1]/255. blue:pixel[2]/255. alpha:.48];
    _wash.colors = @[(id)tone.CGColor, (id)[tone colorWithAlphaComponent:0].CGColor];
    _wash.endPoint = CGPointMake(.5,.76);
}

- (void)layoutPlayer:(PlayerVC *)p {
    UIView *root = p.view;
    UIViewController *host = [p valueForKey:@"popupPresentationContainerViewController"];
    UIView *container = host.viewIfLoaded;
    UIEdgeInsets safe = container ? UYOfflineInsets(container) : root.window.safeAreaInsets;
    CGFloat w = root.bounds.size.width, h = root.bounds.size.height;
    CGFloat bottom = h - safe.bottom;
    CGFloat top = safe.top + 44;
    CGFloat height = bottom - top;
    if (w < 240 || height < 180) return;
    UIImageView *art = [p.artworkImageView valueForKey:@"imageView"];
    if (!_dirty && CGSizeEqualToSize(_size, root.bounds.size) && UIEdgeInsetsEqualToEdgeInsets(_insets, safe) &&
        art.image == _lastImage && _cover.hidden == p.isShowingLyricsView) return;
    _dirty = NO;
    _size = root.bounds.size;
    _insets = safe;
    BOOL landscape = w > h && w > 530;
    BOOL tight = height < 490;
    CGFloat margin = w < 360 ? 16 : 22;
    CGFloat left = safe.left + margin, right = w - safe.right - margin;
    CGFloat span = right - left;
    CGFloat panel = landscape ? MIN(470, floor(span * .52)) : MIN(590, span);
    CGFloat x = landscape ? right - panel : left + (span-panel)/2;
    CGFloat mid = x + panel/2;
    BOOL lyrics = p.isShowingLyricsView;
    p.backgroundImageView.hidden = p.artworkImageView.hidden = YES;
    p.songTitle.hidden = p.channel.hidden = p.totalSongs.hidden = YES;
    root.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) {
        return t.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:.065 alpha:1] : UIColor.systemBackgroundColor;
    }];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.frame = root.bounds;
    [self updateCover:art.image];
    [CATransaction commit];

    _title.text = p.songTitle.text;
    _title.numberOfLines = tight ? 1 : (landscape ? 2 : 3);
    _title.adjustsFontSizeToFitWidth = !tight;
    _title.minimumScaleFactor = .85;
    _title.font = [UIFont systemFontOfSize:tight ? 19 : 23 weight:UIFontWeightBold];
    CGFloat titleH = ceil([_title sizeThatFits:CGSizeMake(panel-44, CGFLOAT_MAX)].height);
    // Let long titles borrow space from the artwork, keeping the scrubber
    // and transport controls fixed when advancing to the next track.
    CGFloat extra = tight || landscape ? 0 : MAX(0, titleH-56);
    CGFloat controls = MIN(height, tight ? 221 : 290 + extra);
    CGFloat detailsY = bottom - controls;
    CGFloat artW = landscape ? span - panel - margin : panel;
    CGFloat artH = landscape ? height - 12 : MAX(0, detailsY - top - 24);
    CGFloat aspect = _cover.image.size.width / MAX(1, _cover.image.size.height);
    if (!isfinite(aspect) || aspect < .5 || aspect > 2.5) aspect = 1;
    CGFloat width = MIN(artW, floor(artH * aspect));
    CGFloat y = top + (artH - width/aspect) / 2;
    CGFloat artX = landscape ? left : x;
    _cover.frame = CGRectMake(artX+(artW-width)/2, y, width, width/aspect);
    _cover.hidden = lyrics;
    p.lyricsView.frame = CGRectMake(artX, top, artW, artH);
    p.lyricsView.textColor = UIColor.labelColor;
    if (landscape) detailsY = top + (height-controls)/2;

    _title.frame = UYFrame(root, x, detailsY, panel-44, titleH);
    _artist.text = p.channel.text;
    _artist.frame = UYFrame(root, x, detailsY + titleH + 3, panel-44, 21);
    p.optionsButton.frame = UYFrame(root, x+panel-40, detailsY, 44, 44);
    p.optionsButton.backgroundColor = UIColor.tertiarySystemFillColor;
    p.optionsButton.layer.cornerRadius = 22;
    UYInstallMenu(p.optionsButton, @selector(optionButton:));
    UYButton(p.optionsButton, @"ellipsis", 19, UIColor.labelColor, @"More");

    CGFloat bottomY = detailsY + controls;
    CGFloat scrub = detailsY + (tight ? 63 : 99 + extra);
    p.slider.frame = CGRectMake(x-2, scrub-16, panel+4, 32);
    p.slider.minimumTrackTintColor = UYAccent();
    p.slider.maximumTrackTintColor = UIColor.tertiaryLabelColor;
    p.currentTime.frame = CGRectMake(x, scrub+10, panel/2, 17);
    p.totalTime.frame = CGRectMake(mid, scrub+10, panel/2, 17);

    CGFloat playY = bottomY - (tight ? 84 : 103);
    CGFloat diameter = tight ? MIN(56, MAX(44,controls-158)) : 70;
    CGFloat step = (panel - 44)/4;
    PlayerManager *manager = [NSClassFromString(@"PlayerManager") sharedInstance];
    BOOL playing = manager.isPlaying;
    UIButton *play = p.playPlayerButton;
    play.frame = CGRectMake(mid-diameter/2, playY-diameter/2, diameter, diameter);
    play.backgroundColor = UIColor.labelColor;
    play.layer.cornerRadius = diameter/2;
    NSString *state = UYText(playing ? @"Pause" : @"Play");
    if (![play.accessibilityLabel isEqual:state]) UYFade(play.imageView);
    UYButton(play, playing ? @"pause.fill" : @"play.fill", tight ? 22 : 27, UIColor.systemBackgroundColor,
             playing ? @"Pause" : @"Play");
    for (UIButton *button in @[p.previousPlayerButton,p.nextPlayerButton]) {
        BOOL next = button == p.nextPlayerButton;
        button.frame = CGRectMake(mid+(next ? step : -step)-23, playY-23, 46, 46);
        UYButton(button, next ? @"forward.end.fill" : @"backward.end.fill", tight ? 21 : 25,
                 UIColor.labelColor, next ? @"Next" : @"Previous");
    }
    for (UIButton *button in @[p.repeatPlayerButton,p.shufflePlayerButton]) {
        BOOL repeat = button == p.repeatPlayerButton;
        button.frame = UYFrame(root, repeat ? x+panel-44 : x, playY-22, 44, 44);
        NSInteger state = [[manager valueForKey:repeat ? @"repeatStatus" : @"shuffleStatus"] integerValue];
        NSString *symbol = repeat ? (state == 1 ? @"repeat.1" : @"repeat") : @"shuffle";
        UYButton(button, symbol, 18, state ? UYAccent() : UIColor.secondaryLabelColor, repeat ? @"Repeat" : @"Shuffle");
    }
    _position.text = [[p.totalSongs.text stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"()"]]
        stringByReplacingOccurrencesOfString:@"/" withString:@" / "];
    _position.frame = CGRectMake(mid-57, bottomY-47, 114, 44);
    p.lyricsButton.frame = UYFrame(root, x, bottomY-47, 44, 44);
    UYButton(p.lyricsButton, @"quote.bubble", 19, lyrics ? UYAccent() : UIColor.secondaryLabelColor, @"Lyrics");
    _route.frame = UYFrame(root, x+panel-44, bottomY-47, 44, 44);
    _route.tintColor = UIColor.secondaryLabelColor;
}
@end

static void UYTransportItem(UIBarButtonItem *item, NSString *symbol, CGFloat points) {
    item.image = UYIcon(symbol, points);
    item.tintColor = UIColor.labelColor;
    item.width = 37;
    if (@available(iOS 26.0, *)) item.hidesSharedBackground = YES;
}

static void UYStyleTransport(PlayerVC *p) {
    BOOL playing = [[NSClassFromString(@"PlayerManager") sharedInstance] isPlaying];
    UYTransportItem(p.playButton, playing ? @"pause.fill" : @"play.fill", 18);
    UYTransportItem(p.nextButton, @"forward.end.fill", 16);
    UYTransportItem(p.previousButton, @"backward.end.fill", 16);
    UYTransportItem(p.closeButton, @"xmark", 16);
}

static void UYRefreshPlayer(PlayerVC *player) {
    UYPlayerLayout *layout = objc_getAssociatedObject(player, @selector(viewDidLayoutSubviews));
    layout.dirty = YES;
    [player.viewIfLoaded setNeedsLayout];
}

%hook PlayerVC
// LNPopup retains the collapsed player. Opening it on another display
// can change the available sides without changing the view's size.
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
}
- (void)viewSafeAreaInsetsDidChange {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
}
- (void)_setPopupItemButtonsWithTraitCollection:(UITraitCollection *)traits {
    %orig;
    UYStyleTransport(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (!self.artworkImageView || !self.slider || !self.playPlayerButton || !self.lyricsView ||
        !self.previousPlayerButton || !self.nextPlayerButton || !self.repeatPlayerButton || !self.shufflePlayerButton ||
        !self.lyricsButton || !self.optionsButton || !self.currentTime || !self.totalTime) return;
    UYPlayerLayout *layout = objc_getAssociatedObject(self, @selector(viewDidLayoutSubviews));
    if (!layout) {
        layout = [[UYPlayerLayout alloc] initWithPlayer:self];
        objc_setAssociatedObject(self, @selector(viewDidLayoutSubviews), layout, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [layout layoutPlayer:self];
}
- (void)updatePlayer {
    %orig;
    UYStyleTransport(self);
    UYRefreshPlayer(self);
}
- (void)updatePageStyles {
    %orig;
    UYRefreshPlayer(self);
}
- (void)repeat {
    %orig;
    UYRefreshPlayer(self);
}
- (void)shuffle {
    %orig;
    UYRefreshPlayer(self);
}
%end
