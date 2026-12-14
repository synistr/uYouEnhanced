#import "OfflineUI.h"
#import <YouTubeHeader/YTActionSheetController.h>
#import <YouTubeHeader/YTActionSheetAction.h>
#import <YouTubeHeader/YTUIResources.h>

@interface YTActionSheetController (UYOffline)
- (NSArray<YTActionSheetAction *> *)actions;
@end
@interface YTActionSheetAction (UYOffline)
@property (nonatomic, readonly) NSString *title;
@property (nonatomic, readonly) UIImage *iconImage;
@end

// uYou constructs the sheet synchronously. Capture only that presentation
// while asking one of our buttons for its actions. Later confirmations,
// share sheets and YouTube's own menus still use their normal presenters.
static NSMutableArray *UYRequestedActions;
%hook YTActionSheetController
- (void)presentFromViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if (NSThread.isMainThread && UYRequestedActions && [self respondsToSelector:@selector(actions)]) {
        for (YTActionSheetAction *action in self.actions) {
            if ([action respondsToSelector:@selector(handler)] && action.handler && action.title.length)
                [UYRequestedActions addObject:action];
        }
        if (UYRequestedActions.count) return;
    }
    %orig;
}
%end

static UIMenu *UYInline(NSArray *items) {
    return [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items];
}

static NSArray<UIMenuElement *> *UYMenuItems(UIButton *button, SEL selector) {
    if (!button.window || !button.enabled || UYRequestedActions) return @[];
    NSMutableArray *actions = [NSMutableArray array];
    for (id target in button.allTargets) {
        if (![[button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]
                containsObject:NSStringFromSelector(selector)]) continue;
        UYRequestedActions = actions;
        @try {
            [button sendAction:selector to:target forEvent:nil];
        } @finally {
            UYRequestedActions = nil;
        }
        break;
    }
    BOOL sort = selector == @selector(sorting:);
    UIImage *check = sort && [NSClassFromString(@"YTUIResources") respondsToSelector:@selector(iconCheckTemplateImage)]
                    ? [NSClassFromString(@"YTUIResources") iconCheckTemplateImage] : nil;
    NSDictionary *symbols = @{
        @"Play on YouTube": @"play.rectangle", @"Open Channel": @"person.crop.circle",
        @"Select All": @"checkmark.circle", @"Rename": @"pencil", @"Share": @"square.and.arrow.up", @"Export to Camera Roll": @"square.and.arrow.down",
        @"Change Thumbnail": @"photo", @"Download Original Thumbnail": @"arrow.counterclockwise",
        @"Save Thumbnail to Camera Roll": @"square.and.arrow.down", @"Open in Filza": @"folder",
        @"Copy Video Link": @"link", @"Copy Audio Link": @"link", @"Delete": @"trash", @"Cancel Download": @"xmark.circle"
    };
    NSMutableArray *links = [NSMutableArray array], *files = [NSMutableArray array];
    NSMutableArray *art = [NSMutableArray array], *destructive = [NSMutableArray array];
    for (YTActionSheetAction *source in actions) {
        NSString *name = source.title;
        UIImage *image = symbols[name] ? UYIcon(symbols[name], 17) : (sort ? nil : source.iconImage);
        UIAction *item = [UIAction actionWithTitle:UYText(name) image:image identifier:nil handler:^(UIAction *sender) {
            void (^invoke)(YTActionSheetAction *) = source.handler;
            if (invoke) invoke(source);
        }];
        if (sort) {
            if ([source.iconImage isEqual:check]) item.state = UIMenuElementStateOn;
            [([name hasPrefix:@"Video Title"] ? links : files) addObject:item];
        } else if ([name isEqual:@"Delete"] || [name isEqual:@"Cancel Download"]) {
            item.attributes = UIMenuElementAttributesDestructive;
            [destructive addObject:item];
        } else if ([name containsString:@"Thumbnail"]) {
            [art addObject:item];
        } else if ([name isEqual:@"Play on YouTube"] || [name isEqual:@"Open Channel"]) {
            [links addObject:item];
        } else {
            [files addObject:item];
        }
    }
    NSMutableArray *groups = [NSMutableArray array];
    if (links.count) [groups addObject:UYInline(links)];
    if (art.count) [files addObject:[UIMenu menuWithTitle:UYText(@"Thumbnail") image:UYIcon(@"photo",17)
                                           identifier:nil options:0 children:art]];
    if (files.count) [groups addObject:UYInline(files)];
    if (destructive.count) [groups addObject:UYInline(destructive)];
    return groups;
}

void UYInstallMenu(UIButton *button, SEL selector) {
    if (!button || button.menu || ![NSClassFromString(@"YTActionSheetController") instancesRespondToSelector:@selector(actions)]) return;
    __weak UIButton *source = button;
    UIDeferredMenuElement *items = [UIDeferredMenuElement elementWithUncachedProvider:^(void (^finish)(NSArray<UIMenuElement *> *)) {
        finish(UYMenuItems(source, selector));
    }];
    button.menu = [UIMenu menuWithChildren:@[items]];
    button.showsMenuAsPrimaryAction = YES;
    if (@available(iOS 16.0, *)) button.preferredMenuElementOrder = UIContextMenuConfigurationElementOrderFixed;
}

UIContextMenuConfiguration *UYRowMenu(UIButton *button) {
    if (!button.menu) return nil;
    __weak UIButton *source = button;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *suggestions) {
        return source.menu;
    }];
}
