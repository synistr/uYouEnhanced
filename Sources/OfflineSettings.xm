#import "OfflineUI.h"

// These are uYou's own preference objects. Keep the cells, picker values,
// change handlers and notification names, including the original clear dialogs.
@interface FRPSettings : NSObject
@property (nonatomic, readonly) NSString *key;
@end
@interface FRPCell : UITableViewCell
@property (nonatomic, readonly) FRPSettings *setting;
- (void)didSelectFromTable:(UITableViewController *)table;
@end
@interface FRPSection : UITableViewCell
@property (nonatomic, readonly) NSArray<FRPCell *> *cells;
@property (nonatomic, copy) NSString *footerTitle;
+ (instancetype)sectionWithTitle:(NSString *)title;
- (void)addCells:(NSArray *)cells;
@end
@interface FRPreferences : UITableViewController
@property (nonatomic, copy) NSArray<FRPSection *> *sections;
@property (nonatomic) UIColor *tintUIColor;
+ (instancetype)tableWithSections:(NSArray *)sections title:(NSString *)title tintColor:(UIColor *)color;
@end
@interface SettingsVC : UINavigationController
@property (nonatomic, readonly) FRPreferences *preferences;
- (void)dismissVC;
@end
@interface FRPLinkCell : FRPCell
+ (instancetype)cellWithTitle:(NSString *)title selectedBlock:(void (^)(void))block;
@end
@interface FRPListCell : FRPCell
@property (nonatomic, copy) NSArray *items;
@end
@interface FRPSwitchCell : FRPCell
@property (nonatomic, readonly) UISwitch *switchView;
- (void)switchChanged:(id)sender;
@end
@interface FRPSliderCell : FRPCell
@property (nonatomic, readonly) UILabel *cLabel;
@end
@interface FRPSelectListTable : UITableViewController
@property (nonatomic) UIColor *tintUIColor;
@end
@interface settingsReorderTable : UIViewController
@property (nonatomic, readonly) UITableView *tableView;
@end

// Pick cells by key (or by the title of a link without a key). Any rows a
// newer uYou adds stay available at the end of their page.
@interface UYPreferencePool : NSObject
@property (nonatomic) NSMutableArray<FRPCell *> *remaining;
@end

@implementation UYPreferencePool
- (instancetype)initWithSections:(NSArray<FRPSection *> *)sections {
    if (!(self = [super init])) return nil;
    _remaining = [NSMutableArray array];
    for (FRPSection *section in sections) [_remaining addObjectsFromArray:section.cells];
    return self;
}
- (FRPCell *)take:(NSString *)key {
    for (NSUInteger i = 0; i < _remaining.count; ++i) {
        FRPCell *cell = _remaining[i];
        if ([key isEqual:(cell.setting.key ?: cell.textLabel.text)]) {
            [_remaining removeObjectAtIndex:i];
            return cell;
        }
    }
    return nil;
}
- (void)addTo:(NSMutableArray *)sections header:(NSString *)header keys:(NSArray *)keys footer:(NSString *)footer {
    NSMutableArray *cells = [NSMutableArray array];
    for (NSString *key in keys) {
        FRPCell *cell = [self take:key];
        if (cell) [cells addObject:cell];
    }
    if (!cells.count) return;
    FRPSection *section = [NSClassFromString(@"FRPSection") sectionWithTitle:header ? UYText(header) : nil];
    [section addCells:cells];
    if (footer) section.footerTitle = UYText(footer);
    [sections addObject:section];
}
- (void)appendRemainingTo:(NSMutableArray *)sections {
    if (!_remaining.count) return;
    FRPSection *section = [NSClassFromString(@"FRPSection") sectionWithTitle:nil];
    [section addCells:_remaining];
    [sections addObject:section];
}
@end

// Keep uYou in charge of opening profiles and support, including its
// installed-app checks. Only replace the known three-button credits layout.
static FRPSection *UYCredits(FRPSection *original) {
    UIView *content = original.cells.firstObject.contentView;
    if (content.subviews.count != 3 || ![NSClassFromString(@"FRPLinkCell")
        respondsToSelector:@selector(cellWithTitle:selectedBlock:)]) return original;
    NSMutableArray *links = [NSMutableArray array];
    for (NSNumber *number in @[@1, @3, @2]) {
        NSInteger tag = number.integerValue;
        UIButton *button = (UIButton *)[content viewWithTag:tag];
        if (![button isKindOfClass:UIButton.class] || !button.allTargets.count) return original;
        NSString *title = UYText(@"Support uYou development");
        if (tag != 2) {
            NSString *name = nil;
            for (UILabel *label in button.subviews) {
                if ([label isMemberOfClass:UILabel.class] && label.text.length) {
                    name = label.text;
                    break;
                }
            }
            if (!name) return original;
            title = [NSString stringWithFormat:@"%@ · %@", name, UYText(tag == 1 ? @"Developer" : @"Designer")];
        }
        FRPLinkCell *link = [NSClassFromString(@"FRPLinkCell") cellWithTitle:title selectedBlock:^{
            [button sendActionsForControlEvents:UIControlEventTouchUpInside];
        }];
        link.imageView.image = UYIcon(tag == 1 ? @"hammer" : (tag == 3 ? @"paintbrush" : @"heart"), 17);
        link.imageView.tintColor = UIColor.labelColor;
        [links addObject:link];
    }
    FRPSection *credits = [NSClassFromString(@"FRPSection") sectionWithTitle:UYText(@"Credits")];
    [credits addCells:links];
    return credits;
}

@interface UYDestination : NSObject
@property (nonatomic, copy) NSString *title, *symbol, *detail, *keywords;
@property (nonatomic, copy) NSArray<FRPSection *> *sections;
@property (nonatomic) FRPCell *link;
@end
@implementation UYDestination
@end

@interface UYSettingsIndex : UITableViewController <UISearchResultsUpdating>
@property (nonatomic) NSArray<NSArray<UYDestination *> *> *categories, *visible;
@end

@implementation UYSettingsIndex
- (void)add:(NSString *)title icon:(NSString *)symbol detail:(NSString *)detail to:(NSMutableArray *)group
    sections:(NSArray *)sections link:(FRPCell *)link {
    if (!sections.count && !link) return;
    UYDestination *entry = [UYDestination new];
    entry.title = UYText(title);
    entry.symbol = symbol;
    entry.detail = UYText(detail);
    entry.sections = sections;
    entry.link = link;
    NSMutableArray *terms = [NSMutableArray arrayWithObjects:title,entry.title,detail,entry.detail,nil];
    for (FRPSection *section in sections) {
        for (FRPCell *cell in section.cells) {
            NSString *key = cell.textLabel.text;
            if (key.length) [terms addObjectsFromArray:@[key, UYText(key)]];
        }
    }
    // Subpages created by a link only exist after a tap. Index their
    // common labels without opening them or changing any preferences.
    NSDictionary *related = @{
        @"Player controls": @[@"uYou Repeat",@"Disable Double Tap To Seek",@"Two Fingers Tap to Pause/Play",
            @"No Suggested Videos at The Video End",@"Playback Speed Controls",@"uYou Gestures Controls",
            @"Hide Next/Previous Buttons",@"Disable Auto Caption",@"Replace Next with Fast Forward"],
        @"Gestures": @[@"Seek",@"Brightness",@"Volume",@"Speed",@"Activation Sensitivity"],
        @"Tabs & navigation": @[@"Hide uYou Tab",@"Hide Subscriptions Tab",@"Hide Create Tab",@"Hide Shorts Tab"],
        @"Home": @[@"Disable Auto Play Video",@"Hide Shorts Cells",@"Hide Notification Button",@"Hide Cast Button"],
        @"Shorts": @[@"Hide Like Button",@"Hide Comment Button",@"Hide Remix Button",@"Hide uYou Button",
            @"Hide Fullscreen Button",@"Hide Title and Channel Name",@"Hide Share Button",@"Hide Dislike Button"],
        @"General": @[@"Remove YouTube Ads",@"iPad Layout",@"Allow HD On Cellular Data",@"Disable Age Restriction"]
    };
    for (NSString *key in related[title]) [terms addObjectsFromArray:@[key, UYText(key)]];
    entry.keywords = [terms componentsJoinedByString:@" "];
    [group addObject:entry];
}

- (instancetype)initWithSettings:(SettingsVC *)settings {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    NSArray<FRPSection *> *original = settings.preferences.sections;
    if (!original.count || ![NSClassFromString(@"FRPSection") respondsToSelector:@selector(sectionWithTitle:)]) return nil;
    NSMutableArray *options = [NSMutableArray array], *about = [NSMutableArray array];
    for (FRPSection *section in original) {
        if (section.cells.count == 1 && [section.cells.firstObject isKindOfClass:NSClassFromString(@"FRPViewCell")]) continue;
        if (!section.cells.count) {
            if (section.footerTitle.length) [about addObject:section];
        } else if (section.cells.count == 1 && [section.cells.firstObject isKindOfClass:NSClassFromString(@"AccountsCell")]) {
            [about addObject:UYCredits(section)];
        } else [options addObject:section];
    }
    UYPreferencePool *pool = [[UYPreferencePool alloc] initWithSections:options];
    NSMutableArray *media = [NSMutableArray array], *youtube = [NSMutableArray array], *app = [NSMutableArray array];
    NSMutableArray *downloads = [NSMutableArray array], *playback = [NSMutableArray array];
    NSMutableArray *tabs = [NSMutableArray array], *updates = [NSMutableArray array];
    [pool addTo:downloads header:@"Video files" keys:@[@"uYouFormat",@"downloadQuality",@"downloadedLocation"]
         footer:@"If the selected quality is unavailable, uYou uses the next lower quality."];
    if (!downloads.count) return nil;
    [pool addTo:downloads header:@"Storage" keys:@[@"Open Downloads Folder in Filza",@"Clear Downloading",@"Clear Downloaded",@"Clear All"]
         footer:@"Clearing the queue leaves finished downloads in your library."];
    [pool addTo:playback header:@"Streaming quality" keys:@[@"wifiQuality",@"cellularQuality"] footer:nil];
    [pool addTo:playback header:@"Speed" keys:@[@"defaultPlaybackSpeed"] footer:nil];
    [pool addTo:tabs header:nil keys:@[@"startupPage",@"Hide Tabs",@"Reorder Tabs"]
         footer:@"The uYou tab opens Downloads. Keep it visible to access your library."];
    [pool addTo:updates header:@"Updates" keys:@[@"automaticallyCheckForUpdates",@"Check For Update"] footer:nil];
    [self add:@"Downloads" icon:@"arrow.down.circle" detail:@"Format, quality and storage" to:media sections:downloads link:nil];
    [self add:@"Playback" icon:@"play" detail:@"Wi-Fi, cellular and speed" to:media sections:playback link:nil];
    [self add:@"Player controls" icon:@"slider.horizontal.3" detail:@"Buttons, autoplay and fullscreen" to:media sections:nil link:[pool take:@"Video Player"]];
    [self add:@"Gestures" icon:@"hand.draw" detail:@"Swipe zones and sensitivity" to:media sections:nil link:[pool take:@"Player Gestures Controls"]];
    [self add:@"Tabs & navigation" icon:@"list.bullet" detail:@"Startup page, visibility and order" to:youtube sections:tabs link:nil];
    [self add:@"Home" icon:@"house" detail:@"Feed, captions and casting" to:youtube sections:nil link:[pool take:@"Home"]];
    [self add:@"Shorts" icon:@"rectangle.portrait.on.rectangle.portrait" detail:@"Buttons and progress bar" to:youtube sections:nil link:[pool take:@"Shorts"]];
    [self add:@"General" icon:@"gearshape" detail:@"Background playback and layout" to:youtube sections:nil link:[pool take:@"Other Settings"]];
    [pool appendRemainingTo:updates];
    [updates addObjectsFromArray:about];
    [self add:@"About uYou" icon:@"info.circle" detail:@"Updates, developer and version" to:app sections:updates link:nil];
    NSMutableArray *categories = [NSMutableArray array];
    for (NSArray *group in @[media,youtube,app]) if (group.count) [categories addObject:group];
    _visible = _categories = categories;
    self.title = @"uYou";
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
        target:settings action:@selector(dismissVC)];
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    UISearchController *search = [[UISearchController alloc] initWithSearchResultsController:nil];
    search.obscuresBackgroundDuringPresentation = NO;
    search.searchResultsUpdater = self;
    search.searchBar.placeholder = UYText(@"Search settings");
    // Keep the field under the sheet title when the window changes size.
    // A floating toolbar can otherwise cover the settings rows on the Duo.
    if (@available(iOS 16.0, *))
        self.navigationItem.preferredSearchBarPlacement = UINavigationItemSearchBarPlacementStacked;
    if (@available(iOS 26.0, *))
        self.navigationItem.searchBarPlacementAllowsToolbarIntegration = NO;
    self.navigationItem.searchController = search;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 66;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)controller {
    NSString *term = [controller.searchBar.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableArray *results = [NSMutableArray array];
    for (NSArray *group in _categories) {
        NSMutableArray *matches = [NSMutableArray array];
        for (UYDestination *entry in group)
            if (!term.length || [entry.keywords localizedStandardContainsString:term]) [matches addObject:entry];
        if (matches.count) [results addObject:matches];
    }
    _visible = results;
    UILabel *empty = nil;
    if (!results.count) {
        empty = UYLabel(17, UIFontWeightMedium, UIColor.secondaryLabelColor);
        empty.text = UYText(@"No results");
        empty.textAlignment = NSTextAlignmentCenter;
    }
    self.tableView.backgroundView = empty;
    [self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _visible.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _visible[section].count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"uy.page"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"uy.page"];
    UYDestination *entry = _visible[path.section][path.row];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.image = UYIcon(entry.symbol, 20);
    content.imageProperties.tintColor = UIColor.labelColor;
    content.imageProperties.reservedLayoutSize = CGSizeMake(26,0);
    content.text = entry.title;
    content.secondaryText = entry.detail;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.secondaryTextProperties.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    content.textToSecondaryTextVerticalPadding = 3;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(12,16,12,10);
    cell.contentConfiguration = content;
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    UYDestination *entry = _visible[path.section][path.row];
    SettingsVC *nav = (SettingsVC *)self.navigationController;
    if (entry.link) [entry.link didSelectFromTable:nav.preferences];
    else {
        FRPreferences *page = [NSClassFromString(@"FRPreferences") tableWithSections:entry.sections
                             title:entry.title tintColor:UIColor.labelColor];
        [nav pushViewController:page animated:YES];
    }
}
@end

static void UYGroupControls(FRPreferences *page) {
    UYPreferencePool *pool = [[UYPreferencePool alloc] initWithSections:page.sections];
    NSMutableArray *sections = [NSMutableArray array];
    NSString *restart = @"Restart YouTube for changes to take effect.";
    NSString *title = page.title;
    if ([title isEqual:@"Video Player"]) {
        [pool addTo:sections header:@"Overlay buttons"
            keys:@[@"uYouButtonVideoControlsOverlay",@"uYouRepeatButtonVideoControlsOverlay",
                   @"uYouRightRotateButtonVideoControlsOverlay",@"showPlaybackRate",@"hideNextPreviousButtons",
                   @"replaceNextWithForwardButton"] footer:nil];
        [pool addTo:sections header:@"Playback"
            keys:@[@"disableVideoAutoPlay",@"disableAutoCaption",@"noSuggestedVideoAtEnd",
                   @"autoFullscreen",@"fullscreenOnTheRight"] footer:nil];
        [pool addTo:sections header:@"Gestures"
            keys:@[@"enableGestureControls",@"disableDoubleTapToSeek",@"twoFingersTapToPausePlay"]
            footer:@"Choose what each swipe does in Gestures. Restart YouTube after making changes."];
    } else if ([title isEqual:@"Player Gestures Controls"]) {
        [pool addTo:sections header:@"Swipe zones"
            keys:@[@"gestureControlsTopArea",@"gestureControlsCenterArea",@"gestureControlsBottomArea"]
            footer:@"Swipe horizontally in each part of the video. Enable swipes in Player controls first."];
        [pool addTo:sections header:@"Response"
            keys:@[@"gestureControlsSpeed",@"gestureControlsActivateAfter"]
            footer:@"Sensitivity sets how far you swipe before a gesture starts. The defaults are 250 for speed and 70 for sensitivity."];
    } else if ([title isEqual:@"Shorts"]) {
        [pool addTo:sections header:@"Video" keys:@[@"hideShortsHeaderView",@"shortsProgressBar"] footer:nil];
        [pool addTo:sections header:@"Buttons"
            keys:@[@"hideAllShortsButtons",@"hideUYouButtonShorts",@"hideFullscreenButtonShorts",
                   @"hideShortsLikeButton",@"hideShortsDislikeButton",@"hideShortsCommentButton",
                   @"hideShortsRemixButton",@"hideShortsShareButton"] footer:restart];
    } else if ([title isEqual:@"Home"]) {
        [pool addTo:sections header:@"Feed" keys:@[@"disableVideoAutoPlayHome",@"disableAutoCaptionHome",
             @"removeShortsCell",@"disableStartupToShorts"] footer:nil];
        [pool addTo:sections header:@"Toolbar" keys:@[@"hideNotificationButton",@"hideCastButton",@"askBeforCasting"] footer:restart];
    } else if ([title isEqual:@"Other Settings"]) {
        [pool addTo:sections header:@"Playback" keys:@[@"backgroundPlayback",@"allowHDOnCellularData",
            @"disableVideoPausedAlert"] footer:nil];
        [pool addTo:sections header:@"YouTube" keys:@[@"removeYouTubeAds",@"disableAgeRestriction",@"iPadLayout"] footer:restart];
    } else if ([title isEqual:@"Hide Tabs"]) {
        [pool addTo:sections header:@"Hidden tabs" keys:@[@"hideUYouTab",@"hideShortsTab",@"hideCreateTab",
            @"hideSubscriptionsTab",@"hideLibraryTab",@"hideTrendingTab",@"hideExploreTab"] footer:restart];
    }
    if (!sections.count) return;
    [pool appendRemainingTo:sections];
    page.sections = sections;
    page.title = UYText(title);
}

static void UYStylePreference(FRPCell *cell) {
    if (objc_getAssociatedObject(cell, @selector(didSelectFromTable:))) return;
    objc_setAssociatedObject(cell, @selector(didSelectFromTable:), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *original = cell.textLabel.text;
    if (original.length) cell.textLabel.text = UYText([original isEqual:@"uYou"] ? @"uYou button" : original);
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    if ([cell isKindOfClass:NSClassFromString(@"FRPSwitchCell")]) {
        FRPSwitchCell *row = (FRPSwitchCell *)cell;
        UISwitch *toggle = [UISwitch new];
        toggle.on = row.switchView.isOn;
        toggle.enabled = row.switchView.isEnabled;
        toggle.accessibilityLabel = cell.textLabel.text;
        [toggle addTarget:row action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        row.accessoryView = toggle;
    } else if ([cell isKindOfClass:NSClassFromString(@"FRPListCell")]) {
        FRPListCell *row = (FRPListCell *)cell;
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *item in row.items) [items addObject:UYText(item)];
        row.items = items;
        if (row.detailTextLabel.text.length) row.detailTextLabel.text = UYText(row.detailTextLabel.text);
        row.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        row.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        row.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if ([cell isKindOfClass:NSClassFromString(@"FRPSliderCell")]) {
        UILabel *title = ((FRPSliderCell *)cell).cLabel;
        if (title.text.length) title.text = UYText(title.text);
    } else if ([original hasPrefix:@"Clear "]) {
        cell.textLabel.textColor = UIColor.systemRedColor;
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
}

static void UYInsetTable(UITableViewController *page) {
    UITableView *table = [[UITableView alloc] initWithFrame:page.tableView.frame style:UITableViewStyleInsetGrouped];
    page.tableView = table;
    table.delegate = page;
    table.dataSource = page;
    table.rowHeight = 50;
    table.tintColor = UIColor.labelColor;
}

%hook SettingsVC
- (id)init {
    SettingsVC *nav = %orig;
    if (![nav.preferences isKindOfClass:%c(FRPreferences)] || nav.topViewController != nav.preferences) return nav;
    UYSettingsIndex *index = [[UYSettingsIndex alloc] initWithSettings:nav];
    if (index) {
        nav.navigationBar.prefersLargeTitles = YES;
        nav.navigationBar.tintColor = UIColor.labelColor;
        nav.viewControllers = @[index];
        nav.modalInPresentation = NO;
        nav.sheetPresentationController.prefersGrabberVisible = YES;
    }
    return nav;
}
- (void)pushViewController:(UIViewController *)page animated:(BOOL)animated {
    if ([self.viewControllers.firstObject isKindOfClass:UYSettingsIndex.class]) {
        page.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        page.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
        if ([page isKindOfClass:%c(FRPreferences)]) {
            FRPreferences *prefs = (FRPreferences *)page;
            UYGroupControls(prefs);
            prefs.tintUIColor = UIColor.labelColor;
            for (FRPSection *section in prefs.sections)
                for (FRPCell *cell in section.cells) UYStylePreference(cell);
            UYInsetTable(prefs);
        } else if ([page isKindOfClass:%c(FRPSelectListTable)]) {
            FRPSelectListTable *picker = (FRPSelectListTable *)page;
            picker.tintUIColor = UIColor.labelColor;
            UYInsetTable(picker);
        } else if ([page isKindOfClass:%c(settingsReorderTable)]) {
            page.navigationItem.title = UYText(@"Reorder Tabs");
        }
    }
    %orig;
}
%end

%hook FRPreferences
- (CGFloat)tableView:(UITableView *)table heightForRowAtIndexPath:(NSIndexPath *)path {
    CGFloat height = %orig;
    if (table.style != UITableViewStyleInsetGrouped ||
        ![self.navigationController.viewControllers.firstObject isKindOfClass:UYSettingsIndex.class]) return height;
    FRPCell *cell = self.sections[path.section].cells[path.row];
    if ([cell isKindOfClass:%c(AccountsCell)] || [cell isKindOfClass:%c(FRPSliderCell)]) return height;
    CGFloat inset = MAX(table.layoutMargins.left, 16) + MAX(table.layoutMargins.right, 16);
    CGFloat space = cell.accessoryView ? cell.accessoryView.bounds.size.width + 12 : 28;
    if (cell.detailTextLabel.text.length) space += ceil(cell.detailTextLabel.intrinsicContentSize.width) + 10;
    CGFloat width = MAX(90, table.bounds.size.width - inset - space - 36);
    CGFloat textHeight = ceil([cell.textLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    return MAX(MAX(50, height), textHeight+22);
}
%end

%hook settingsReorderTable
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = %orig;
    if ([self.navigationController.viewControllers.firstObject isKindOfClass:UYSettingsIndex.class]) {
        cell.textLabel.textColor = UIColor.labelColor;
        cell.textLabel.text = UYText(cell.textLabel.text);
        table.backgroundColor = UIColor.systemGroupedBackgroundColor;
    }
    return cell;
}
%end
