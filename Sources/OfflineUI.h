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

// The pivot is a sibling of the navigation controller. LNPopup normally
// docks to its hidden toolbar, which only accounts for the home indicator.
static inline CGFloat UYBottomEdge(UIView *container) {
    CGFloat bottom = CGRectGetMaxY(container.bounds) - container.safeAreaInsets.bottom;
    for (UIView *sibling in container.superview.subviews) {
        if (sibling.hidden || sibling.alpha < .01 ||
            !([sibling isKindOfClass:NSClassFromString(@"YTFloatingPivotBarView")] ||
              [sibling isKindOfClass:NSClassFromString(@"YTPivotBarView")])) continue;
        CGRect bar = [sibling convertRect:sibling.bounds toView:container];
        if (CGRectIntersectsRect(container.bounds, bar) && CGRectGetMinY(bar) > CGRectGetMidY(container.bounds))
            bottom = MIN(bottom, CGRectGetMinY(bar) - 8);
    }
    return bottom;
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
