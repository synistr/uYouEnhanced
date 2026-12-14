#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Only uYou's offline screens use these helpers. Keep native controls and
// their actions so selection, playback and accessibility stay in sync.
extern NSBundle *uYouPlusBundle();
static inline NSString *UYText(NSString *text) {
    return [uYouPlusBundle() localizedStringForKey:text value:text table:@"Offline"];
}
static inline UIColor *UYAccent(void) {
    return [UIColor colorWithRed:1 green:0.14 blue:0.27 alpha:1];
}
static inline UIImage *UYIcon(NSString *name, CGFloat points) {
    return [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:points weight:UIImageSymbolWeightMedium]];
}
static inline UILabel *UYLabel(CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    return label;
}
static inline void UYRound(UIView *view, CGFloat radius) {
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.layer.cornerRadius = radius;
    view.clipsToBounds = YES;
}
static inline void UYButton(UIButton *button, NSString *symbol, CGFloat size, UIColor *tint, NSString *label) {
    if (!button) return;
    UIImage *image = UYIcon(symbol, size);
    if (image && ![image isEqual:button.currentImage]) [button setImage:image forState:UIControlStateNormal];
    button.tintColor = tint;
    button.accessibilityLabel = UYText(label);
}
// uYou pins controls to fixed sizes. Release just the constraints that
// position the controls we lay out, leaving UIKit's internal layout alone.
static inline void UYManualLayout(UIView *parent, NSArray<UIView *> *controls) {
    NSMutableArray *remove = [NSMutableArray array];
    for (NSLayoutConstraint *c in parent.constraints)
        if ([controls containsObject:c.firstItem] || (c.secondItem && [controls containsObject:c.secondItem]))
            [remove addObject:c];
    for (UIView *control in controls) {
        for (NSLayoutConstraint *c in control.constraints)
            if (c.firstItem == control && !c.secondItem) [remove addObject:c];
        control.translatesAutoresizingMaskIntoConstraints = YES;
        control.autoresizingMask = UIViewAutoresizingNone;
    }
    [NSLayoutConstraint deactivateConstraints:remove];
}
static inline CGRect UYFrame(UIView *parent, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    if (parent.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
        x = parent.bounds.size.width - x - w;
    return CGRectMake(round(x), round(y), round(MAX(w, 0)), round(MAX(h, 0)));
}

@interface PlayerManager : NSObject
+ (instancetype)sharedInstance;
- (BOOL)isPlaying;
- (NSString *)currentPlayingPath;
@end

// The pivot is a sibling of the navigation controller. On the outer
// display it can be a vertical strip confined to the lower left or right.
// Reserve only its own edge, without counting an existing safe inset twice.
static inline UIEdgeInsets UYOfflineInsets(UIView *container) {
    UIEdgeInsets insets = container.safeAreaInsets;
    CGRect bounds = container.bounds;
    for (UIView *sibling in container.superview.subviews) {
        if (sibling.hidden || sibling.alpha < .01 ||
            !([sibling isKindOfClass:NSClassFromString(@"YTFloatingPivotBarView")] ||
              [sibling isKindOfClass:NSClassFromString(@"YTPivotBarView")])) continue;
        CGRect bar = [sibling convertRect:sibling.bounds toView:container];
        if (CGRectIsEmpty(bar) || !CGRectIntersectsRect(bounds, bar)) continue;
        if (bar.size.height > bar.size.width) {
            if (CGRectGetMaxX(bar) <= CGRectGetMidX(bounds))
                insets.left = MAX(insets.left, CGRectGetMaxX(bar) - CGRectGetMinX(bounds) + 8);
            else if (CGRectGetMinX(bar) >= CGRectGetMidX(bounds))
                insets.right = MAX(insets.right, CGRectGetMaxX(bounds) - CGRectGetMinX(bar) + 8);
        } else if (CGRectGetMinY(bar) > CGRectGetMidY(bounds)) {
            insets.bottom = MAX(insets.bottom, CGRectGetMaxY(bounds) - CGRectGetMinY(bar) + 8);
        }
    }
    return insets;
}

// On the open Duo in landscape, the status area moves to one side.
// The opposite corner is rounded even when UIKit reports zero insets.
static inline UIEdgeInsets UYLibraryInsets(UIView *host) {
    UIEdgeInsets insets = UYOfflineInsets(host);
    CGSize size = host.bounds.size;
    if (size.width > size.height && MIN(insets.left, insets.right) < 16) {
        insets.top = MAX(insets.top, 16);
        insets.left = MAX(insets.left, 16);
        insets.right = MAX(insets.right, 16);
    }
    return insets;
}

// Full-width pages move during a swipe. Use their resting margins rather
// than the transient offset. A narrower child may already exclude the bar.
static inline UIEdgeInsets UYPageInsets(UIView *view, UIView *host) {
    UIEdgeInsets insets = view.safeAreaInsets;
    if (!host) return insets;
    UIEdgeInsets dock = UYLibraryInsets(host);
    insets.bottom = dock.bottom;
    if (fabs(host.bounds.size.width - view.bounds.size.width) < 1) {
        insets.left = MAX(insets.left, dock.left);
        insets.right = MAX(insets.right, dock.right);
    }
    return insets;
}

// Resolve the original menu lazily so reused cells always target the current item.
void UYInstallMenu(UIButton *button, SEL selector);
UIContextMenuConfiguration *UYRowMenu(UIButton *button);

static inline void UYFade(UIView *view) {
    if (!view.window || UIAccessibilityIsReduceMotionEnabled()) return;
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = .22;
    [view.layer addAnimation:fade forKey:@"uy.content"];
}
