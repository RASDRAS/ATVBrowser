#import "ATVScreen.h"
#import "../Core/ATVRuntime.h"
#import "../Core/ATVBackRow.h"
#import "../Core/ATVLog.h"
#import <objc/runtime.h>

static char ATVMenuPopPendingKey;

static ATVKey ATVKeyForAction(int action) {
    switch (action) {
        case 1: return ATVKeyMenu;
        case 2: return ATVKeyMenuHold;
        case 3: return ATVKeyUp;
        case 4: return ATVKeyDown;
        case 5: return ATVKeySelect;
        case 6: return ATVKeyLeft;
        case 7: return ATVKeyRight;
        case 8: return ATVKeyRewind;
        case 9: return ATVKeyFastForward;
        case 10: return ATVKeyPlayPause;
        case 11: return ATVKeyPlayPauseHold;
        case 12: return ATVKeySelect;
        case 22: return ATVKeySelectHold;
        case 15:
        case 16: return ATVKeyPlayPause;
        case 18: return ATVKeyFastForward;
        case 19: return ATVKeyRewind;
        default: return ATVKeyNone;
    }
}

@interface ATVHostTemplate : NSObject
@end

@implementation ATVHostTemplate

- (ATVScreen *)atv_screen {
    return ATVGet(self, "screen");
}

- (void)atv_attach {
    UIView *view = (UIView *)self;

    view.backgroundColor = [UIColor blackColor];
    // The active interface is built with UIKit subviews. Avoid attaching the
    // unused legacy CALayer canvas to BackRow's view hierarchy.
    [self atv_layout];
}

- (void)atv_layout {
    UIView *view = (UIView *)self;
    CGRect bounds = view.bounds;
    ATVLog(@"LAYOUT: native UIKit host bounds=%@ transform=%@ layer=(%.3f %.3f %.3f %.3f)",
           NSStringFromCGRect(bounds),
           NSStringFromCGAffineTransform(view.transform),
           view.layer.transform.m11, view.layer.transform.m22,
           view.layer.transform.m41, view.layer.transform.m42);
}

- (void)layoutSubcontrols {
    UIView *view = (UIView *)self;

    ATVLog(@"LAYOUT: layoutSubcontrols ENTER bounds={{%.1f, %.1f}, {%.1f, %.1f}} window=%@",
           view.bounds.origin.x, view.bounds.origin.y,
           view.bounds.size.width, view.bounds.size.height,
           view.window ? @"YES" : @"NO");

    ATV_SUPER("ATVBrowserHostController", void, self);

    view = (UIView *)self;

    ATVLog(@"LAYOUT: layoutSubcontrols AFTER SUPER bounds={{%.1f, %.1f}, {%.1f, %.1f}} window=%@",
           view.bounds.origin.x, view.bounds.origin.y,
           view.bounds.size.width, view.bounds.size.height,
           view.window ? @"YES" : @"NO");

    [self atv_layout];
    [[self atv_screen] hostDidLayout];
}

- (char)brEventAction:(id)event {
    int action = [event remoteAction];
    int value = ATVEventValue(event);
    BOOL pressed = (value != 0);
    ATVKey key = ATVKeyForAction(action);

    ATVLog(@"REMOTE event=%@ action=%d value=%d key=%ld pressed=%@",
           NSStringFromClass([event class]), action, value, (long)key,
           pressed ? @"YES" : @"NO");

    if (action == 23) return 1;

    if (key == ATVKeyNone) {
        return ATV_SUPER_ARGS(
            "ATVBrowserHostController",
            char,
            (id),
            self,
            event
        );
    }

    @try {
        BOOL handled = [[self atv_screen] handleKey:key pressed:pressed];
        ATVLog(@"REMOTE dispatch action=%d value=%d key=%ld pressed=%@ handled=%@",
               action, value, (long)key,
               pressed ? @"YES" : @"NO",
               handled ? @"YES" : @"NO");
        if (!handled &&
            key == ATVKeyMenu &&
            [[[self stack] controllers] count] > 1) {
            if ([objc_getAssociatedObject(self, &ATVMenuPopPendingKey) boolValue]) return 1;
            objc_setAssociatedObject(self, &ATVMenuPopPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [[self stack] popController];
        }
    }
    @catch (NSException *exception) {
        ATVLog(@"Remote event exception: %@ %@",
               exception.name, exception.reason);
    }

    return 1;
}

- (void)wasPushed {
    objc_setAssociatedObject(self, &ATVMenuPopPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *view = (UIView *)self;

    ATVLog(@"LIFECYCLE: wasPushed ENTER bounds={{%.1f, %.1f}, {%.1f, %.1f}} window=%@",
           view.bounds.origin.x, view.bounds.origin.y,
           view.bounds.size.width, view.bounds.size.height,
           view.window ? @"YES" : @"NO");

    ATV_SUPER("ATVBrowserHostController", void, self);

    ATVLog(@"LIFECYCLE: wasPushed AFTER SUPER");

    [[self atv_screen] didAppear];
}

- (void)wasExhumed {
    objc_setAssociatedObject(self, &ATVMenuPopPendingKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    ATV_SUPER("ATVBrowserHostController", void, self);
    [self atv_layout];
    [[self atv_screen] didAppear];
}

- (void)wasBuried {
    [[self atv_screen] willDisappear];
    ATV_SUPER("ATVBrowserHostController", void, self);
}

- (void)wasPopped {
    ATVScreen *screen = [self atv_screen];

    [screen willDisappear];
    [screen didPop];

    ATV_SUPER("ATVBrowserHostController", void, self);
}

@end

id ATVHostControllerForScreen(ATVScreen *screen) {
    Class cls = ATVCreateSubclass(
        "ATVBrowserHostController",
        "BRController",
        [ATVHostTemplate class]
    );

    if (!cls) {
        ATVLog(@"Unable to create BRController subclass");
        return nil;
    }

    id controller = [[cls alloc] init];

    ATVSet(controller, "screen", screen);
    screen.host = controller;

    [controller atv_attach];

    return controller;
}

@implementation ATVScreen

- (instancetype)init {
    self = [super init];

    if (self) {
        _size = CGSizeMake(1920, 1080);
        _layer = [CALayer layer];

        _layer.geometryFlipped = NO;
        _layer.bounds = CGRectMake(0, 0, _size.width, _size.height);
        _layer.masksToBounds = YES;
    }

    return self;
}

- (void)push:(ATVScreen *)screen {
    id controller = ATVHostControllerForScreen(screen);

    if (controller) {
        [[self.host stack] pushController:controller];
    }
}

- (void)pop {
    if ([self isOnTop]) {
        [[self.host stack] popController];
    }
}

- (BOOL)isOnTop {
    return self.host &&
        [[self.host stack] peekController] == self.host;
}

- (void)didAppear {}
- (void)hostDidLayout {}
- (void)willDisappear {}
- (void)didPop {}

- (BOOL)handleKey:(ATVKey)key {
    return NO;
}

- (BOOL)handleKey:(ATVKey)key pressed:(BOOL)pressed {
    return pressed ? [self handleKey:key] : YES;
}

@end
