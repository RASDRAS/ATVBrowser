#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

typedef NS_ENUM(NSInteger, ATVKey) {
    ATVKeyNone = 0,
    ATVKeyMenu,
    ATVKeyMenuHold,
    ATVKeyUp,
    ATVKeyDown,
    ATVKeyLeft,
    ATVKeyRight,
    ATVKeySelect,
    ATVKeyPlayPause,
    ATVKeyPlayPauseHold,
    ATVKeySelectHold,
    ATVKeyFastForward,
    ATVKeyRewind
};

@interface ATVScreen : NSObject

@property (nonatomic, readonly) CALayer *layer;
@property (nonatomic, readonly) CGSize size;
@property (nonatomic, weak) id host;

- (void)push:(ATVScreen *)screen;
- (void)pop;
- (BOOL)isOnTop;

- (void)didAppear;
- (void)hostDidLayout;
- (void)willDisappear;
- (void)didPop;

- (BOOL)handleKey:(ATVKey)key;
- (BOOL)handleKey:(ATVKey)key pressed:(BOOL)pressed;

@end

id ATVHostControllerForScreen(ATVScreen *screen);
