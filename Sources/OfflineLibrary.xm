#import "OfflineUI.h"

@interface DownloadsPagerVC : UIViewController
@property (nonatomic, readonly) UIView *defaultTabButtons, *headerView, *indicatorView;
@property (nonatomic, readonly) UIScrollView *tabContentView;
@property (nonatomic, readonly) NSArray<UILabel *> *tabViews;
@property (nonatomic, readonly) NSArray<NSString *> *tagTitles;
@property (nonatomic, readonly) NSArray<UIViewController *> *viewControllers;
@property (nonatomic, readonly) NSUInteger currentPageIndex;
@end

@interface DownloadedCell : UITableViewCell
@property (nonatomic, readonly) UIButton *mainView, *playButton, *videoPlayButton, *optionsButton;
@property (nonatomic, readonly) UILabel *name, *channel, *durationAndSize, *type, *date;
@property (nonatomic, readonly) UIImageView *albumImage;
@property (nonatomic, readonly) NSDictionary *metadata;
@end

@interface DownloadingInfoButton : UIButton
@property (nonatomic, readonly) UILabel *sizeLabel, *speedAndProgressLabel, *timeLabel, *statusLabel;
@property (nonatomic, readonly) UIProgressView *progressBar;
@property (nonatomic, readonly) UIImageView *downloadIcon;
@end

@interface DownloadingCell : UITableViewCell
@property (nonatomic, readonly) UIButton *optionsButton;
@property (nonatomic, readonly) UILabel *title, *channel, *typeAndQuality;
@property (nonatomic, readonly) UIImageView *albumImageView;
@property (nonatomic, readonly) DownloadingInfoButton *infoButton, *secondaryInfoButton;
@property (nonatomic, readonly) UIView *conversionInfo;
@end

@interface DownloadedVC : UIViewController
@property (nonatomic, readonly) UITableView *tableView;
@property (nonatomic, readonly) NSArray *allDownloaded;
@end
@interface DownloadingVC : UIViewController
@property (nonatomic, readonly) UITableView *tableView;
@end

// Keep the pager's tab views and gestures. Update just their geometry and
// typography, including the final offset after an interactive page change.
static void UYFilterLayout(DownloadsPagerVC *p) {
    UIScrollView *tabs = p.tabContentView;
    NSArray<UILabel *> *labels = p.tabViews;
    CGFloat width = tabs.bounds.size.width;
    if (!width || labels.count != 5 || p.tagTitles.count != 5) return;
    NSArray *names = @[@"Queue", @"All", @"Audio", @"Videos", @"Shorts"];
    UIFont *font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    CGFloat gap = 7, margin = 16 + MAX(p.view.safeAreaInsets.left,p.view.safeAreaInsets.right), natural = 0;
    for (NSString *name in names)
        natural += ceil([UYText(name) sizeWithAttributes:@{NSFontAttributeName:font}].width);
    CGFloat pad = MIN(30, MAX(16, floor((width-2*margin-4*gap-natural)/5)));
    CGFloat total = MAX(width, natural + 5*pad + 4*gap + 2*margin);
    CGFloat x = margin;
    BOOL rtl = tabs.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    p.indicatorView.hidden = YES;
    for (NSUInteger i = 0; i < labels.count; ++i) {
        UILabel *label = labels[i];
        if (![label isKindOfClass:UILabel.class]) return;
        BOOL active = p.currentPageIndex == i;
        NSString *name = UYText(names[i]);
        CGFloat size = ceil([name sizeWithAttributes:@{NSFontAttributeName:font}].width) + pad;
        label.transform = CGAffineTransformIdentity;
        label.text = name;
        label.font = font;
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = active ? UIColor.systemBackgroundColor : UIColor.labelColor;
        label.backgroundColor = active ? UIColor.labelColor : UIColor.tertiarySystemFillColor;
        label.frame = CGRectMake(rtl ? total-x-size : x, 5, size, 33);
        UYRound(label, 10);
        label.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
        x += size + gap;
    }
    tabs.showsHorizontalScrollIndicator = NO;
    tabs.contentSize = CGSizeMake(total, tabs.bounds.size.height);
    if (!tabs.tracking && !tabs.decelerating && p.currentPageIndex < labels.count) {
        CGRect active = labels[p.currentPageIndex].frame;
        CGFloat offset = MIN(total-width, MAX(0, CGRectGetMidX(active)-width/2));
        if (fabs(tabs.contentOffset.x-offset) > .5) tabs.contentOffset = CGPointMake(offset, 0);
    }
}

static UIButton *UYHeaderButton(UIView *container, NSString *action) {
    for (UIButton *button in container.subviews) {
        if (![button isKindOfClass:UIButton.class]) continue;
        for (id target in button.allTargets)
            if ([[button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside] containsObject:action])
                return button;
    }
    return nil;
}

static UIAction *UYHeaderAction(UIButton *button, NSString *name, NSString *icon) {
    __weak UIButton *weakButton = button;
    return [UIAction actionWithTitle:UYText(name) image:UYIcon(icon, 17) identifier:nil handler:^(UIAction *action) {
        [weakButton sendActionsForControlEvents:UIControlEventTouchUpInside];
    }];
}

@interface UYHeader : NSObject
@property (nonatomic) UILabel *title, *count;
@property (nonatomic) NSArray<UIButton *> *buttons;
@end

@implementation UYHeader
- (instancetype)initWithPager:(DownloadsPagerVC *)p {
    if (!(self = [super init])) return nil;
    UIView *bar = p.defaultTabButtons;
    UIButton *sort = UYHeaderButton(bar, @"sorting:");
    UIButton *search = UYHeaderButton(bar, @"showSearch");
    UIButton *settings = UYHeaderButton(bar, @"settingsVC");
    UIButton *share = UYHeaderButton(bar, @"tweet");
    UIButton *support = UYHeaderButton(bar, @"didTapDonation");
    if (!sort || !search || !settings || !share || !support) return nil;
    UYManualLayout(bar, @[sort,search,settings,share,support]);
    // Keep donation and sharing available in the overflow menu.
    UIButton *more = [UIButton buttonWithType:UIButtonTypeSystem];
    more.menu = [UIMenu menuWithChildren:@[UYHeaderAction(share, @"Share uYou", @"square.and.arrow.up"),
                                         UYHeaderAction(support, @"Support uYou", @"heart")]];
    more.showsMenuAsPrimaryAction = YES;
    [bar addSubview:more];
    share.hidden = support.hidden = YES;
    for (UIView *view in p.headerView.subviews)
        if ([view isKindOfClass:UIImageView.class]) view.hidden = YES;
    _title = UYLabel(26, UIFontWeightBold, UIColor.labelColor);
    _title.text = [uYouPlusBundle() localizedStringForKey:@"FAKE_DOWNLOADS" value:@"Downloads" table:nil];
    _title.adjustsFontSizeToFitWidth = YES;
    _title.minimumScaleFactor = .63;
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    [bar addSubview:_title];
    _count = UYLabel(14, UIFontWeightSemibold, UIColor.secondaryLabelColor);
    _count.textAlignment = NSTextAlignmentCenter;
    _count.backgroundColor = UIColor.tertiarySystemFillColor;
    UYRound(_count, 11);
    [bar addSubview:_count];
    _buttons = @[sort,search,settings,more];
    UYButton(sort, @"arrow.up.arrow.down", 17, UIColor.labelColor, @"Sort");
    UYButton(search, @"magnifyingglass", 19, UIColor.labelColor, @"Search");
    UYButton(settings, @"gearshape", 19, UIColor.labelColor, @"Settings");
    UYButton(more, @"ellipsis", 18, UIColor.labelColor, @"More");
    return self;
}
- (void)layoutInPager:(DownloadsPagerVC *)pager {
    UIView *bar = pager.defaultTabButtons;
    CGFloat w = bar.bounds.size.width, h = bar.bounds.size.height;
    CGFloat inset = MAX(bar.safeAreaInsets.left,bar.safeAreaInsets.right);
    CGFloat x = w-6-inset-4*44;
    _title.frame = UYFrame(bar, inset+16, 0, x-inset-18, h);
    NSInteger count = 0;
    if (pager.currentPageIndex < pager.viewControllers.count) {
        UIViewController *page = pager.viewControllers[pager.currentPageIndex];
        if (page.isViewLoaded && [page respondsToSelector:@selector(tableView)]) {
            UITableView *table = [(DownloadedVC *)page tableView];
            for (NSInteger i = 0; i < table.numberOfSections; ++i) count += [table numberOfRowsInSection:i];
        }
    }
    _count.text = @(count).stringValue;
    CGFloat start = inset+24+ceil(_title.intrinsicContentSize.width);
    CGFloat length = MAX(23,ceil(_count.intrinsicContentSize.width)+12);
    _count.hidden = !count || start+length > x;
    _count.frame = UYFrame(bar,start,(h-23)/2+1,length,23);
    for (UIButton *button in _buttons) {
        button.frame = UYFrame(bar,x,(h-44)/2,44,44);
        button.tintColor = UIColor.labelColor;
        x += 44;
    }
}
@end

%hook DownloadsPagerVC
- (void)viewDidLayoutSubviews {
    %orig;
    UYHeader *header = objc_getAssociatedObject(self, @selector(defaultTabButtons));
    if (!header && self.defaultTabButtons) {
        header = [[UYHeader alloc] initWithPager:self];
        objc_setAssociatedObject(self, @selector(defaultTabButtons), header, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [header layoutInPager:self];
    UYFilterLayout(self);
}
- (void)viewPager:(id)pager didChangeTabToIndex:(NSUInteger)index fromTabIndex:(NSUInteger)old {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
}
- (void)updatePageStyles {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
}
%end

// The thumbnail and text are passive. The original options and playback
// buttons remain in the cell with their original targets, tags and menus.
@interface UYMediaSummary : UIView
@property (nonatomic) UIImageView *art;
@property (nonatomic) UILabel *title, *byline, *detail, *date, *duration;
@property (nonatomic) UIView *separator;
@property (nonatomic) UIImageView *play;
@end

@implementation UYMediaSummary
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.userInteractionEnabled = NO;
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.backgroundColor = UIColor.tertiarySystemFillColor;
    UYRound(_art, 10);
    _title = UYLabel(15, UIFontWeightSemibold, UIColor.labelColor);
    _title.numberOfLines = 2;
    _byline = UYLabel(13, UIFontWeightRegular, UIColor.secondaryLabelColor);
    _detail = UYLabel(12, UIFontWeightRegular, UIColor.secondaryLabelColor);
    _detail.adjustsFontSizeToFitWidth = YES;
    _detail.minimumScaleFactor = .8;
    _date = UYLabel(11, UIFontWeightRegular, UIColor.secondaryLabelColor);
    _duration = UYLabel(11, UIFontWeightSemibold, UIColor.whiteColor);
    _duration.textAlignment = NSTextAlignmentCenter;
    _duration.backgroundColor = [UIColor colorWithWhite:0 alpha:.82];
    UYRound(_duration, 4);
    _play = [[UIImageView alloc] initWithImage:UYIcon(@"play.fill", 13)];
    _play.tintColor = UIColor.whiteColor;
    _play.backgroundColor = [UIColor colorWithWhite:0 alpha:.58];
    _play.contentMode = UIViewContentModeCenter;
    _play.layer.cornerRadius = 15;
    _separator = [UIView new];
    _separator.backgroundColor = UIColor.separatorColor;
    for (UIView *v in @[_art,_title,_byline,_detail,_date,_duration,_play,_separator]) [self addSubview:v];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL queue = !_duration.text.length && !_date.text.length;
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    CGFloat photo = MIN(171, round(w*.38));
    CGFloat top = queue ? 6 : 12;
    CGFloat x = photo+12;
    CGFloat mediaHeight = MIN(h-top*2, MAX(76, round(photo*9/16)));
    CGFloat artTop = queue ? top : (h-mediaHeight)/2;
    _art.frame = UYFrame(self, 0, artTop, photo, mediaHeight);
    CGFloat cap = MIN(photo-10, ceil(_duration.intrinsicContentSize.width)+8);
    _duration.hidden = !_duration.text.length;
    _duration.frame = UYFrame(self, photo-5-cap, artTop+mediaHeight-23, cap, 18);
    _play.frame = UYFrame(self, (photo-30)/2, artTop+(mediaHeight-30)/2, 30, 30);
    CGFloat textWidth = w-x-33;
    CGFloat titleHeight = MIN(37, ceil([_title sizeThatFits:CGSizeMake(textWidth, 100)].height));
    if (!queue) top = (h-titleHeight-56)/2;
    _title.frame = UYFrame(self, x, top-1, textWidth, titleHeight);
    _byline.frame = UYFrame(self, x, top+titleHeight+3, textWidth, 17);
    _detail.frame = UYFrame(self, x, top+titleHeight+23, textWidth, 16);
    _date.frame = UYFrame(self, x, top+titleHeight+41, textWidth, 15);
    _separator.frame = CGRectMake(0,h-1/UIScreen.mainScreen.scale,w,1/UIScreen.mainScreen.scale);
    _separator.hidden = queue;
}
@end

static UYMediaSummary *UYSummary(UITableViewCell *cell, UIView *base, NSArray *controls) {
    UYMediaSummary *summary = objc_getAssociatedObject(cell, @selector(prepareForReuse));
    if (!summary) {
        UYManualLayout(cell, [controls arrayByAddingObject:base]);
        UYManualLayout(base, controls);
        for (UIView *v in base.subviews)
            if (![controls containsObject:v]) v.hidden = YES;
        base.layer.cornerRadius = 0;
        base.clipsToBounds = NO;
        summary = [UYMediaSummary new];
        [base insertSubview:summary atIndex:0];
        objc_setAssociatedObject(cell, @selector(prepareForReuse), summary, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // uYou assigns a new random color on each dequeue, including after a
    // pause, selection change or sort.
    base.backgroundColor = UIColor.clearColor;
    cell.backgroundColor = UIColor.clearColor;
    base.frame = cell.contentView.bounds;
    return summary;
}

static NSString *UYDate(NSString *timestamp, NSString *fallback) {
    static NSDateFormatter *parser;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        parser = [NSDateFormatter new];
        parser.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        parser.dateFormat = @"yyyy-MM-dd HH:mm";
    });
    NSDate *date = [timestamp isKindOfClass:NSString.class] ? [parser dateFromString:timestamp] : nil;
    return date ? [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterNoStyle] : fallback;
}

%hook DownloadedCell
- (void)updatePageStyles {
    %orig;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    %orig;
    if (!self.mainView || !self.optionsButton || !self.playButton || !self.videoPlayButton) return;
    UYMediaSummary *summary = UYSummary(self,self.mainView,@[self.optionsButton,self.playButton,self.videoPlayButton]);
    summary.frame = self.mainView.bounds;
    summary.title.text = self.name.text;
    summary.byline.text = self.channel.text;
    summary.art.image = self.albumImage.image;
    NSArray *parts = [self.durationAndSize.text componentsSeparatedByString:@" • "];
    summary.duration.text = parts.firstObject;
    NSString *quality = self.metadata[@"qualityLabel"];
    if (![quality isKindOfClass:NSString.class] || !quality.length || self.videoPlayButton.hidden) quality = self.type.text;
    summary.detail.text = parts.count > 1 ? [NSString stringWithFormat:@"%@ · %@",quality,parts.lastObject] : quality;
    summary.date.text = UYDate(self.metadata[@"timestamp"], self.date.text);
    summary.play.hidden = self.videoPlayButton.hidden;
    [summary setNeedsLayout];
    [summary layoutIfNeeded];
    self.mainView.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %@, %@, %@",self.name.text,self.channel.text,
                                        self.type.text,self.durationAndSize.text,self.date.text];
    CGFloat w = summary.bounds.size.width;
    self.optionsButton.frame = UYFrame(summary,w-39,0,44,44);
    UYButton(self.optionsButton, @"ellipsis", 17, UIColor.secondaryLabelColor, @"More");
    self.playButton.frame = UYFrame(summary,w-41,57,44,44);
    PlayerManager *manager = [%c(PlayerManager) sharedInstance];
    NSString *path = self.metadata[@"path"];
    BOOL active = manager.isPlaying && [path isKindOfClass:NSString.class] &&
                  [path.lastPathComponent isEqualToString:manager.currentPlayingPath.lastPathComponent];
    UYButton(self.playButton,active ? @"pause.fill" : (!self.videoPlayButton.hidden ? @"headphones" : @"play.fill"),18,
             active ? UYAccent() : UIColor.labelColor, active ? @"Pause" : @"Play audio");
    self.videoPlayButton.frame = summary.art.frame;
    // A real button covers the thumbnail. Its original camera glyph would
    // fill the thumbnail when UIKit restores imageView.alpha on highlight.
    if (self.videoPlayButton.currentImage) [self.videoPlayButton setImage:nil forState:UIControlStateNormal];
    self.videoPlayButton.accessibilityLabel = UYText(@"Play video");
}
%end

// Keep the two transfer buttons independently tappable, with a full-width
// progress track for each. Read uYou's localized counters after it updates.
@interface UYTransfer : UIView
@property (nonatomic) UIImageView *icon, *action;
@property (nonatomic) UILabel *size, *state;
@property (nonatomic) UIProgressView *progress;
@end

@implementation UYTransfer
- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.userInteractionEnabled = NO;
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = UIColor.labelColor;
    _size = UYLabel(13,UIFontWeightMedium,UIColor.labelColor);
    _state = UYLabel(12,UIFontWeightRegular,UIColor.secondaryLabelColor);
    _state.adjustsFontSizeToFitWidth = YES;
    _state.minimumScaleFactor = .85;
    _action = [UIImageView new];
    _action.contentMode = UIViewContentModeCenter;
    _action.tintColor = UIColor.labelColor;
    _progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    _progress.progressTintColor = UYAccent();
    _progress.trackTintColor = UIColor.tertiarySystemFillColor;
    for (UIView *v in @[_icon,_size,_state,_progress,_action]) [self addSubview:v];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _icon.frame = UYFrame(self,0,6,26,38);
    _size.frame = UYFrame(self,35,3,w-77,16);
    _state.frame = UYFrame(self,35,20,w-77,15);
    _progress.frame = UYFrame(self,35,40,w-77,4);
    _action.frame = UYFrame(self,w-35,3,35,44);
}
- (void)refresh:(DownloadingInfoButton *)button {
    CGFloat progress = button.progressBar.progress;
    NSString *status = button.statusLabel.text ?: @"";
    NSString *bytes = [button.sizeLabel.text stringByReplacingOccurrencesOfString:@" | " withString:@" / "];
    _size.text = bytes;
    _progress.progress = progress;
    UIImage *icon = button.downloadIcon.image;
    if (icon && ![_action.image isEqual:icon]) _action.image = [icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    NSString *speed = [[button.speedAndProgressLabel.text componentsSeparatedByString:@" | "] firstObject];
    NSString *extra = [status hasPrefix:@"Downloading"] && speed.length && button.timeLabel.text.length ?
        [NSString stringWithFormat:@"%@/s · %@",speed,button.timeLabel.text] : UYText(status);
    _state.text = [NSString stringWithFormat:@"%.0f%% · %@", progress*100, extra];
    button.accessibilityValue = [NSString stringWithFormat:@"%@, %@",bytes,_state.text];
}
@end

static void UYStyleTransfer(DownloadingInfoButton *button, BOOL audio) {
    UYTransfer *view = objc_getAssociatedObject(button, @selector(progressBar));
    if (!view) {
        view = [UYTransfer new];
        for (UIView *part in button.subviews) part.hidden = YES;
        [button addSubview:view];
        objc_setAssociatedObject(button, @selector(progressBar), view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    view.frame = button.bounds;
    view.icon.image = UYIcon(audio ? @"speaker.wave.2.fill" : @"video.fill", 15);
    // uYou compares accessibilityLabel to pauseChar/resumeChar on tap.
    button.accessibilityHint = UYText(audio ? @"Audio" : @"Video");
    [view refresh:button];
}

%hook DownloadingCell
- (void)updatePageStyles {
    %orig;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    %orig;
    UIView *base = self.infoButton.superview;
    if (!base || !self.optionsButton || !self.secondaryInfoButton || !self.conversionInfo) return;
    UYMediaSummary *summary = UYSummary(self, base, @[self.optionsButton,self.infoButton,self.secondaryInfoButton,self.conversionInfo]);
    CGFloat w = base.bounds.size.width;
    summary.frame = CGRectMake(0,0,w,92);
    summary.art.image = self.albumImageView.image;
    summary.title.text = self.title.text;
    summary.byline.text = self.channel.text;
    summary.detail.text = self.typeAndQuality.text;
    summary.play.hidden = YES;
    [summary setNeedsLayout];
    self.optionsButton.frame = UYFrame(summary,w-39,0,44,44);
    UYButton(self.optionsButton, @"ellipsis", 17, UIColor.secondaryLabelColor, @"More");
    self.infoButton.frame = CGRectMake(0,92,w,50);
    self.secondaryInfoButton.frame = CGRectMake(0,143,w,50);
    self.conversionInfo.frame = CGRectMake(0,94,w,45);
    UYStyleTransfer(self.infoButton, YES);
    UYStyleTransfer(self.secondaryInfoButton, NO);
}
- (void)updateProgressForInfoButton:(DownloadingInfoButton *)button downloadItem:(id)item {
    %orig;
    UYTransfer *view = objc_getAssociatedObject(button, @selector(progressBar));
    [view refresh:button];
}
%end

static void UYLibraryPage(UITableView *table, BOOL downloading) {
    UIView *root = table.superview;
    if (!root) return;
    if (table.separatorStyle != UITableViewCellSeparatorStyleNone)
        table.separatorStyle = UITableViewCellSeparatorStyleNone;
    // Remove the grouped table's default 35-point top spacer.
    if (!table.tableHeaderView)
        table.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0,0,1,6)];
    // The popup library accumulates another 64 points of safe area on
    // each rotation. Measure the actual occlusion in this table instead.
    UIViewController *page = (UIViewController *)table.delegate;
    UIView *host = page.navigationController.viewIfLoaded;
    CGFloat bottom = 0;
    if (host.window && table.window) {
        CGFloat edge = UYBottomEdge(host);
        for (UIView *view in host.subviews) {
            if (![view isKindOfClass:NSClassFromString(@"LNPopupBar")] || view.hidden) continue;
            // bounds.height goes to zero during expansion. sizeThatFits:
            // still reports the actual docked height.
            edge -= [view sizeThatFits:host.bounds.size].height;
        }
        CGFloat end = CGRectGetMaxY([root convertRect:root.bounds toView:host]);
        bottom = MAX(0,end-edge+6);
        if (table.contentInsetAdjustmentBehavior != UIScrollViewContentInsetAdjustmentNever)
            table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        for (NSLayoutConstraint *c in root.constraints) {
            if (c.firstItem != table || c.firstAttribute != NSLayoutAttributeBottom ||
                c.secondItem != root || c.secondAttribute != NSLayoutAttributeBottom) continue;
            if (fabs(c.constant+bottom) > .5) c.constant = -bottom;
            break;
        }
    }
    BOOL empty = table.hidden || !table.numberOfSections ||
        (table.numberOfSections == 1 && [table numberOfRowsInSection:0] == 0);
    for (UIView *view in root.subviews) {
        if ([view isKindOfClass:NSClassFromString(@"LottieHolder")]) view.hidden = YES;
    }
    UIView *placeholder = objc_getAssociatedObject(table, @selector(backgroundView));
    if (!placeholder && empty) {
        placeholder = [[UIView alloc] initWithFrame:CGRectMake(0,0,root.bounds.size.width,86)];
        placeholder.userInteractionEnabled = NO;
        UIImageView *symbol = [[UIImageView alloc] initWithImage:UYIcon(downloading ? @"arrow.down.circle" : @"tray", 37)];
        symbol.tintColor = UIColor.secondaryLabelColor;
        symbol.frame = CGRectMake(0,0,placeholder.bounds.size.width,48);
        symbol.contentMode = UIViewContentModeCenter;
        symbol.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        UILabel *title = UYLabel(16,UIFontWeightMedium,UIColor.secondaryLabelColor);
        title.textAlignment = NSTextAlignmentCenter;
        title.frame = CGRectMake(0,56,placeholder.bounds.size.width,24);
        title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        [placeholder addSubview:symbol];
        [placeholder addSubview:title];
        [root addSubview:placeholder];
        objc_setAssociatedObject(table, @selector(backgroundView), placeholder, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (empty) {
        UILabel *title = (UILabel *)placeholder.subviews.lastObject;
        BOOL filtered = !downloading && [(DownloadedVC *)page allDownloaded].count > 0;
        title.text = UYText(downloading ? @"No active downloads" : (filtered ? @"No results" : @"No downloads yet"));
    }
    placeholder.hidden = !empty;
    placeholder.frame = CGRectMake(0,MAX(0,(root.bounds.size.height-bottom-86)/2),
                                   root.bounds.size.width,86);
}

%hook DownloadedVC
- (void)viewDidLayoutSubviews {
    %orig;
    UYLibraryPage(self.tableView, NO);
}
- (void)reloadDownloadedVC {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
    [self.parentViewController.parentViewController.viewIfLoaded setNeedsLayout];
}
- (void)reloadTable {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
}
- (void)prepareMusicCell:(DownloadedCell *)cell atIndexPath:(NSIndexPath *)path {
    %orig;
    [cell setNeedsLayout];
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (table.numberOfSections > 1) return %orig;
    return nil;
}
%new
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)index {
    return 118;
}
%end

%hook DownloadingVC
- (void)viewDidLayoutSubviews {
    %orig;
    UYLibraryPage(self.tableView, YES);
}
- (void)reloadVC {
    %orig;
    [self.viewIfLoaded setNeedsLayout];
    [self.parentViewController.parentViewController.viewIfLoaded setNeedsLayout];
}
- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    if (table.numberOfSections > 1) return %orig;
    return nil;
}
%end
