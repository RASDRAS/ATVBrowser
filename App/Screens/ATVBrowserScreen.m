#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <ifaddrs.h>
#import <arpa/inet.h>
#import <net/if.h>
#import <netinet/in.h>
#import <sys/socket.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>

#import "ATVScreen.h"
#import "ATVLog.h"
#import "ATVCompat.h"

static UIColor *ATVColor(CGFloat r, CGFloat g, CGFloat b) {
    return [UIColor colorWithRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:1.0];
}

static NSString *ATVLanguageCode(void) {
    NSString *code = [[NSUserDefaults standardUserDefaults] stringForKey:@"ATVBrowserLanguage"];
    return [@[@"it", @"en", @"de", @"fr", @"es"] containsObject:code] ? code : @"it";
}

static NSString *ATVLocalized(NSString *key) {
    Class browserClass = NSClassFromString(@"ATVBrowserScreen");
    NSBundle *resourceBundle = browserClass ? [NSBundle bundleForClass:browserClass] : nil;
    if (!resourceBundle) resourceBundle = [NSBundle mainBundle];
    NSString *language = ATVLanguageCode();
    NSString *resourceName = [NSString stringWithFormat:@"%@.lproj/Localizable.strings", language];
    NSString *path = [resourceBundle.bundlePath stringByAppendingPathComponent:resourceName];
    NSDictionary *strings = [NSDictionary dictionaryWithContentsOfFile:path];
    id value = [strings objectForKey:key];

    // Keep Italian as a dependable fallback if a selected language is
    // missing a string or its resource file cannot be read.
    if (![value isKindOfClass:[NSString class]]) {
        NSString *fallbackPath = [resourceBundle.bundlePath stringByAppendingPathComponent:@"it.lproj/Localizable.strings"];
        NSDictionary *fallbackStrings = [NSDictionary dictionaryWithContentsOfFile:fallbackPath];
        value = [fallbackStrings objectForKey:key];
    }
    return [value isKindOfClass:[NSString class]] ? value : key;
}

#define ATVText(key) ATVLocalized(@key)

@interface ATVPhoneInputServer : NSObject {
    int _listenFD;
    NSString *_token;
    NSString *_address;
}
@property (nonatomic, copy) void (^onURL)(NSString *url);
@property (nonatomic, readonly) NSString *displayAddress;
@property (nonatomic, readonly) NSString *pairingCode;
- (void)start;
- (void)stop;
@end

@implementation ATVPhoneInputServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFD = -1;
        _token = [NSString stringWithFormat:@"%06u", 100000 + arc4random_uniform(900000)];
        struct ifaddrs *interfaces = NULL;
        if (getifaddrs(&interfaces) == 0) {
            NSString *fallback = nil;
            for (struct ifaddrs *item = interfaces; item; item = item->ifa_next) {
                if (!item->ifa_addr || item->ifa_addr->sa_family != AF_INET ||
                    (item->ifa_flags & IFF_LOOPBACK)) continue;
                char addressBuffer[INET_ADDRSTRLEN];
                struct sockaddr_in *socketAddress = (struct sockaddr_in *)item->ifa_addr;
                if (!inet_ntop(AF_INET, &socketAddress->sin_addr, addressBuffer, sizeof(addressBuffer))) continue;
                NSString *candidate = [NSString stringWithUTF8String:addressBuffer];
                NSString *interfaceName = [NSString stringWithUTF8String:item->ifa_name];
                if ([interfaceName isEqualToString:@"en0"]) { fallback = candidate; break; }
                if (!fallback) fallback = candidate;
            }
            freeifaddrs(interfaces);
            _address = fallback;
        }
    }
    return self;
}

- (NSString *)displayAddress {
    return _address.length ? [NSString stringWithFormat:@"http://%@:%d", _address, 8765] : @"IP non disponibile";
}

- (NSString *)pairingCode { return _token; }

- (NSString *)decodeQueryValue:(NSString *)value {
    return [[value stringByReplacingOccurrencesOfString:@"+" withString:@" "] stringByRemovingPercentEncoding] ?: @"";
}

- (void)sendResponse:(NSString *)body status:(NSString *)status toClient:(int)client {
    NSData *data = [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *header = [NSString stringWithFormat:
        @"HTTP/1.1 %@\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n",
        status, (unsigned long)data.length];
    send(client, header.UTF8String, strlen(header.UTF8String), 0);
    if (data.length) send(client, data.bytes, data.length, 0);
}

- (void)handleClient:(int)client {
    struct timeval timeout = {2, 0};
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
    char buffer[8192];
    ssize_t count = recv(client, buffer, sizeof(buffer)-1, 0);
    if (count <= 0) return;
    buffer[count] = '\0';
    NSString *request = [[NSString alloc] initWithBytes:buffer length:(NSUInteger)count encoding:NSUTF8StringEncoding];
    NSString *firstLine = [[request componentsSeparatedByString:@"\r\n"] firstObject];
    NSArray *parts = [firstLine componentsSeparatedByString:@" "];
    if (parts.count < 2 || ![parts[0] isEqualToString:@"GET"]) {
        [self sendResponse:[NSString stringWithFormat:@"<html><body>%@</body></html>", ATVText("phone.unsupported")] status:@"405 Method Not Allowed" toClient:client];
        return;
    }
    NSString *target = parts[1];
    if ([target isEqualToString:@"/"]) {
        NSString *page = @"<!doctype html><html><meta name='viewport' content='width=device-width,initial-scale=1'><meta charset='utf-8'><title>__APP_TITLE__</title><body style='font:18px -apple-system,Arial;max-width:620px;margin:12vh auto;padding:24px;background:#101b2a;color:#fff'><h2>__PHONE_TITLE__</h2><form id='f'><input id='c' inputmode='numeric' autocomplete='one-time-code' placeholder='__PHONE_CODE__' style='box-sizing:border-box;width:100%;font-size:20px;padding:14px;margin-bottom:12px'><input id='u' type='text' autocapitalize='off' placeholder='__PHONE_URL__' style='box-sizing:border-box;width:100%;font-size:20px;padding:14px'><button style='margin-top:16px;font-size:20px;padding:12px 24px'>__PHONE_SUBMIT__</button></form><p id='s'></p><script>document.getElementById('f').onsubmit=function(e){e.preventDefault();var u=document.getElementById('u').value.trim(),c=document.getElementById('c').value.trim();if(!u||!c)return;document.getElementById('s').textContent='__PHONE_SENDING__';location.href='/open?token='+encodeURIComponent(c)+'&url='+encodeURIComponent(u);};</script></body></html>";
        NSDictionary *labels = @{
            @"__APP_TITLE__": ATVText("app.title"),
            @"__PHONE_TITLE__": ATVText("phone.title"),
            @"__PHONE_CODE__": ATVText("phone.codePlaceholder"),
            @"__PHONE_URL__": ATVText("phone.urlPlaceholder"),
            @"__PHONE_SUBMIT__": ATVText("phone.submit"),
            @"__PHONE_SENDING__": ATVText("phone.sending")
        };
        for (NSString *placeholder in labels)
            page = [page stringByReplacingOccurrencesOfString:placeholder withString:[labels objectForKey:placeholder]];
        [self sendResponse:page status:@"200 OK" toClient:client];
        return;
    }
    NSRange queryStart = [target rangeOfString:@"?"];
    if (queryStart.location == NSNotFound || ![[target substringToIndex:queryStart.location] isEqualToString:@"/open"]) {
        [self sendResponse:[NSString stringWithFormat:@"<html><body>%@</body></html>", ATVText("phone.notFound")] status:@"404 Not Found" toClient:client];
        return;
    }
    NSString *token = nil;
    NSString *url = nil;
    NSString *query = [target substringFromIndex:queryStart.location+1];
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange equals = [pair rangeOfString:@"="];
        if (equals.location == NSNotFound) continue;
        NSString *key = [self decodeQueryValue:[pair substringToIndex:equals.location]];
        NSString *value = [self decodeQueryValue:[pair substringFromIndex:equals.location+1]];
        if ([key isEqualToString:@"token"]) token = value;
        else if ([key isEqualToString:@"url"]) url = value;
    }
    if (![token isEqualToString:_token] || !url.length || url.length > 2048) {
        [self sendResponse:[NSString stringWithFormat:@"<html><body>%@</body></html>", ATVText("phone.invalid")] status:@"403 Forbidden" toClient:client];
        return;
    }
    void (^handler)(NSString *) = self.onURL;
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(url); });
    NSString *sentPage = [NSString stringWithFormat:@"<!doctype html><html><meta name='viewport' content='width=device-width,initial-scale=1'><meta charset='utf-8'><body style='font:20px -apple-system,Arial;margin:15vh auto;max-width:600px;text-align:center'>%@</body></html>", ATVText("phone.sent")];
    [self sendResponse:sentPage status:@"200 OK" toClient:client];
}

- (void)start {
    if (_listenFD >= 0) return;
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { ATVLog(@"Phone input server: socket failed"); return; }
    int reuse = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_port = htons(8765);
    address.sin_addr.s_addr = htonl(INADDR_ANY);
    if (bind(fd, (struct sockaddr *)&address, sizeof(address)) != 0 || listen(fd, 4) != 0) {
        ATVLog(@"Phone input server: bind/listen failed errno=%d", errno);
        close(fd);
        return;
    }
    _listenFD = fd;
    ATVLog(@"Phone input ready at %@ code=%@", self.displayAddress, _token);
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        for (;;) {
            int client = accept(fd, NULL, NULL);
            if (client < 0) break;
            [self handleClient:client];
            close(client);
        }
    });
}

- (void)stop {
    if (_listenFD < 0) return;
    shutdown(_listenFD, SHUT_RDWR);
    close(_listenFD);
    _listenFD = -1;
}

- (void)dealloc { [self stop]; }
@end

@interface ATVBrowserRootView : UIView
@end

@implementation ATVBrowserRootView
- (BOOL)active { return YES; }
- (BOOL)acceptsFocus { return YES; }
- (void)_setControlFocused:(BOOL)focused { (void)focused; }
- (void)_setFocus:(BOOL)focused { (void)focused; }
- (void)_focusControlTreeWithDefaults {}
- (id)focusedControl { return nil; }
@end

@interface ATVBrowserScreen : ATVScreen <UIWebViewDelegate>
- (void)openAddressFromPhone:(NSString *)url;
@end

@implementation ATVBrowserScreen {
    UIView *_rootView;
    UIView *_contentView;
    UIWebView *_webView;
    UIView *_cursorOverlay;
    UIView *_cursorView;
    CGPoint _cursorPosition;
    CADisplayLink *_cursorDisplayLink;
    CFTimeInterval _cursorMotionStartTime;
    CFTimeInterval _cursorMotionLastTimestamp;
    BOOL _scrollMode;
    CFTimeInterval _lastSelectActivation;
    NSMutableArray *_focusItems;
    NSInteger _focusIndex;
    NSInteger _mode; // 0 home, 1 keyboard, 2 web, 3 favorites, 4 history, 5 web keyboard, 6 player, 7 settings, 8 language, 9 user-agent, 10 search engine
    NSInteger _historyPageOffset;
    NSString *_settingsNotice;
    NSMutableArray *_favorites;
    NSMutableArray *_history;
    NSMutableString *_address;
    UILabel *_addressLabel;
    ATVKey _heldKey;
    UIProgressView *_loadingBar;
    ATVPhoneInputServer *_phoneInputServer;
    AVPlayer *_nativePlayer;
    NSURL *_nativeMediaURL;
    AVPlayerLayer *_nativePlayerLayer;
    NSTimer *_nativePlayerStatusTimer;
    UILabel *_nativePlayerStatusLabel;
    NSTimer *_loadingProgressTimer;
    NSTimer *_loadingHideTimer;
    NSInteger _keyboardPage;
    UIView *_webKeyboardOverlay;
    NSArray *_webReturnFocusItems;
    NSInteger _webReturnFocusIndex;
    NSString *_webInputText;
    UILabel *_webInputLabel;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        ATVCompatibilityInit();
        ATVLog(@"Using legacy UIWebView engine for Apple TV 3 compatibility (UA=%@)", ATVCurrentUserAgentProfile());

        NSUserDefaults *store = [NSUserDefaults standardUserDefaults];
        NSArray *savedFavorites = [store arrayForKey:@"ATVBrowserFavorites"];
        NSArray *savedHistory = [store arrayForKey:@"ATVBrowserHistory"];
        _focusItems = [NSMutableArray array];
        _favorites = savedFavorites ? [savedFavorites mutableCopy] : [NSMutableArray array];
        _history = savedHistory ? [savedHistory mutableCopy] : [NSMutableArray array];
        _address = [NSMutableString string];
        _focusIndex = 0;
        _mode = 0;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleMemoryWarning:)
                                                     name:UIApplicationDidReceiveMemoryWarningNotification
                                                   object:nil];
        _phoneInputServer = [[ATVPhoneInputServer alloc] init];
        __weak typeof(self) weakSelf = self;
        _phoneInputServer.onURL = ^(NSString *url) { [weakSelf openAddressFromPhone:url]; };
        [_phoneInputServer start];
        ATVLog(@"ATV Browser: native browser interface initialized");
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_loadingProgressTimer invalidate];
    [_loadingHideTimer invalidate];
    [_nativePlayerStatusTimer invalidate];
    [_phoneInputServer stop];
}

- (void)handleMemoryWarning:(NSNotification *)notification {
    (void)notification;
    [[NSURLCache sharedURLCache] removeAllCachedResponses];
    ATVLog(@"MEMORY: received memory warning, flushed NSURLCache (blocked=%lu)",
           (unsigned long)ATVAdBlockBlockedCount());
}

- (void)didAppear {
    [super didAppear];
    [_phoneInputServer start];
    ATVLog(@"ATV Browser: didAppear; waiting for host layout");
}

- (void)willDisappear {
    [self stopKeyRepeat];
    [_loadingProgressTimer invalidate];
    _loadingProgressTimer = nil;
    [_loadingHideTimer invalidate];
    _loadingHideTimer = nil;
    [_phoneInputServer stop];
    [_nativePlayer pause];
    if (_webView.isLoading) [_webView stopLoading];
}

- (void)hostDidLayout {
    UIView *hostView = (UIView *)self.host;

    ATVLog(@"DIAG hostDidLayout: host=%p", hostView);

    if (![hostView isKindOfClass:[UIView class]] ||
        !hostView.window || CGRectIsEmpty(hostView.bounds)) {
        ATVLog(@"DIAG hostDidLayout: host not ready");
        return;
    }

    ATVLog(@"DIAG hostDidLayout: class=%@ bounds=%@ transform=%@ layerTransform=%@ windowTransform=%@",
           NSStringFromClass([hostView class]),
           NSStringFromCGRect(hostView.bounds),
           NSStringFromCGAffineTransform(hostView.transform),
           [NSString stringWithFormat:@"(%.3f %.3f %.3f %.3f)",
             hostView.layer.transform.m11, hostView.layer.transform.m22,
             hostView.layer.transform.m41, hostView.layer.transform.m42],
           NSStringFromCGAffineTransform(hostView.window.transform));

    if (!_rootView) {
        @try {
            ATVLog(@"DIAG: before buildRootView");
            [self buildRootViewWithFrame:hostView.bounds];

            ATVLog(@"DIAG: after buildRootView root=%p class=%@",
                   _rootView, NSStringFromClass([_rootView class]));

            if (!_rootView) {
                ATVLog(@"DIAG ERROR: buildRootView returned without rootView");
                return;
            }

            ATVLog(@"DIAG: before addSubview");
            [hostView addSubview:_rootView];

            ATVLog(@"DIAG: after addSubview superview=%@ rootBounds=%@ rootTransform=%@ rootLayerTransform=%@",
                   NSStringFromClass([_rootView.superview class]),
                   NSStringFromCGRect(_rootView.bounds),
                   NSStringFromCGAffineTransform(_rootView.transform),
                   [NSString stringWithFormat:@"(%.3f %.3f %.3f %.3f)",
                     _rootView.layer.transform.m11, _rootView.layer.transform.m22,
                     _rootView.layer.transform.m41, _rootView.layer.transform.m42]);

            ATVLog(@"ATV Browser: native interface attached at %@",
                   NSStringFromCGRect(hostView.bounds));
        }
        @catch (NSException *exception) {
            ATVLog(@"DIAG EXCEPTION hostDidLayout: %@ | %@",
                   exception.name, exception.reason);
        }
    } else {
        // Avoid assigning frame while the root view has a 180-degree transform.
        _rootView.bounds = hostView.bounds;
        _rootView.center = CGPointMake(CGRectGetMidX(hostView.bounds),
                                       CGRectGetMidY(hostView.bounds));
        if (_webView) {
            _webView.frame = CGRectMake(0, 145, _contentView.bounds.size.width, _contentView.bounds.size.height-145);
            _cursorOverlay.frame = _webView.frame;
        }
    }
}

- (void)buildRootViewWithFrame:(CGRect)frame {
    _rootView = [[ATVBrowserRootView alloc] initWithFrame:frame];
    _rootView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                                 UIViewAutoresizingFlexibleHeight;
    _rootView.backgroundColor = ATVColor(11, 19, 32);

    // The BackRow host flips its UIKit content vertically (Y axis).
    // Apply the inverse vertical flip to restore normal text and layout.
    // A 180-degree rotation also flips X, which caused the horizontal mirror.
    _rootView.transform = CGAffineTransformMakeScale(1.0, -1.0);

    UIView *top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, 8)];
    top.backgroundColor = ATVColor(45, 170, 235);
    top.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_rootView addSubview:top];

    _contentView = [[UIView alloc] initWithFrame:_rootView.bounds];
    _contentView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                                    UIViewAutoresizingFlexibleHeight;
    _contentView.backgroundColor = [UIColor clearColor];
    [_rootView addSubview:_contentView];

    [self renderCurrentScreen];
}

- (void)clearContent {
    [_nativePlayerStatusTimer invalidate];
    _nativePlayerStatusTimer = nil;
    [_nativePlayer pause];
    [_nativePlayerLayer removeFromSuperlayer];
    _nativePlayerLayer = nil;
    _nativePlayer = nil;
    _nativePlayerStatusLabel = nil;
    for (UIView *view in [_contentView.subviews copy]) {
        [view removeFromSuperview];
    }
    [_focusItems removeAllObjects];
    _focusIndex = 0;
    _webView = nil;
    _cursorOverlay = nil;
    _cursorView = nil;
    _addressLabel = nil;
    _webInputLabel = nil;
}

- (UILabel *)label:(NSString *)text frame:(CGRect)frame size:(CGFloat)size color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.text = text;
    label.font = [UIFont fontWithName:@"HelveticaNeue" size:size] ?: [UIFont systemFontOfSize:size];
    label.textColor = color;
    label.backgroundColor = [UIColor clearColor];
    label.numberOfLines = 1;
    [_contentView addSubview:label];
    return label;
}

- (UIButton *)button:(NSString *)title frame:(CGRect)frame tag:(NSInteger)tag {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = frame;
    button.tag = tag;
    button.backgroundColor = ATVColor(27, 42, 61);
    button.layer.cornerRadius = 12.0;
    button.layer.borderWidth = 3.0;
    button.layer.borderColor = ATVColor(48, 69, 91).CGColor;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:ATVColor(236, 243, 249) forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:30] ?: [UIFont boldSystemFontOfSize:30];
    button.titleLabel.numberOfLines = 2;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    [button addTarget:self action:@selector(buttonPressed:) forControlEvents:UIControlEventTouchUpInside];
    [_contentView addSubview:button];
    [_focusItems addObject:button];
    return button;
}

- (UIButton *)keyboardButton:(NSString *)title frame:(CGRect)frame parent:(UIView *)parent action:(NSString *)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = frame;
    button.backgroundColor = ATVColor(37, 45, 54);
    button.layer.cornerRadius = 9.0;
    button.layer.borderWidth = 2.0;
    button.layer.borderColor = ATVColor(73, 87, 100).CGColor;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:ATVColor(239, 244, 249) forState:UIControlStateNormal];
    // Explicit legacy-compatible face; systemFontOfSize drew missing-glyph
    // boxes for these titles on the target Apple TV UIKit.
    button.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:28.0] ?: [UIFont boldSystemFontOfSize:28.0];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = 0.7;
    button.accessibilityIdentifier = action;
    [button addTarget:self action:@selector(buttonPressed:) forControlEvents:UIControlEventTouchUpInside];
    [parent addSubview:button];
    [_focusItems addObject:button];
    return button;
}

- (void)buildKeyboardInView:(UIView *)parent webMode:(BOOL)webMode {
    CGFloat w = parent.bounds.size.width;
    CGFloat tabWidth = 220.0;
    CGFloat tabGap = 18.0;
    CGFloat tabsWidth = tabWidth * 4.0 + tabGap * 3.0;
    CGFloat tabX = (w - tabsWidth) / 2.0;
    NSArray *tabTitles = @[@"abc", @"ABC", @"#+-", ATVText("keyboard.recent")];
    NSArray *tabActions = @[@"tab:lower", @"tab:upper", @"tab:symbol", @"tab:recent"];
    for (NSInteger i = 0; i < (NSInteger)tabTitles.count; i++) {
        CGFloat tabsY = webMode ? 48.0 : 128.0;
        UIButton *tab = [self keyboardButton:[tabTitles objectAtIndex:i]
                                        frame:CGRectMake(tabX + i*(tabWidth+tabGap), tabsY, tabWidth, 64)
                                       parent:parent
                                       action:[tabActions objectAtIndex:i]];
        if (i == _keyboardPage) {
            tab.backgroundColor = ATVColor(83, 91, 98);
            tab.layer.borderColor = ATVColor(180, 218, 245).CGColor;
        }
    }

    if (webMode) {
        _webInputLabel = [[UILabel alloc] initWithFrame:CGRectMake(180, 132, w-360, 70)];
        _webInputLabel.text = _webInputText ?: @"";
        _webInputLabel.font = [UIFont fontWithName:@"HelveticaNeue" size:30.0] ?: [UIFont systemFontOfSize:30.0];
        _webInputLabel.textColor = ATVColor(235, 241, 247);
        _webInputLabel.backgroundColor = ATVColor(30, 39, 49);
        _webInputLabel.layer.cornerRadius = 8.0;
        _webInputLabel.clipsToBounds = YES;
        _webInputLabel.textAlignment = NSTextAlignmentLeft;
        _webInputLabel.frame = CGRectInset(_webInputLabel.frame, -5, 0);
        [parent addSubview:_webInputLabel];
    }

    if (_keyboardPage == 3) {
        NSArray *items = _history.count > 8 ? [_history subarrayWithRange:NSMakeRange(0, 8)] : _history;
        if (items.count == 0) {
            UILabel *empty = [[UILabel alloc] initWithFrame:CGRectMake(230, 330, w-460, 80)];
            empty.text = ATVText("keyboard.emptyRecent");
            empty.font = [UIFont systemFontOfSize:30.0];
            empty.textColor = ATVColor(170, 184, 197);
            empty.textAlignment = NSTextAlignmentCenter;
            [parent addSubview:empty];
        } else {
            CGFloat rowY = webMode ? 245.0 : 225.0;
            for (NSString *item in items) {
                [self keyboardButton:item
                                frame:CGRectMake(245, rowY, w-490, 62)
                               parent:parent
                               action:@"recent"];
                rowY += 74.0;
            }
        }
    } else {
        NSArray *rows;
        if (_keyboardPage == 2) {
            rows = @[@[@"!", @"@", @"#", @"$", @"%", @"^"],
                     @[@"&", @"*", @"(", @")", @"-", @"_"],
                     @[@"+", @"=", @"[", @"]", @"{", @"}"],
                     @[@"\\", @"|", @";", @":", @"'", @"\""],
                     @[@",", @".", @"/", @"?", @"<", @">"],
                     @[@"~", @"`", @"£", @"€", @"¥", @"§"]];
        } else {
            NSString *alphabetRows = _keyboardPage == 1
                ? @"ABCDEF GHIJKL MNOPQR STUVWX YZ1234 567890"
                : @"abcdef ghijkl mnopqr stuvwx yz1234 567890";
            NSMutableArray *builtRows = [NSMutableArray array];
            for (NSString *row in [alphabetRows componentsSeparatedByString:@" "]) {
                NSMutableArray *characters = [NSMutableArray array];
                for (NSUInteger i = 0; i < row.length; i++) {
                    [characters addObject:[row substringWithRange:NSMakeRange(i, 1)]];
                }
                [builtRows addObject:characters];
            }
            rows = builtRows;
        }

        CGFloat keyW = 188.0;
        CGFloat keyH = 64.0;
        CGFloat gapX = 22.0;
        CGFloat startY = webMode ? 235.0 : 290.0;
        CGFloat gapY = 10.0;
        for (NSInteger rowIndex = 0; rowIndex < (NSInteger)rows.count; rowIndex++) {
            NSArray *row = [rows objectAtIndex:rowIndex];
            CGFloat rowWidth = keyW*row.count + gapX*(row.count-1);
            CGFloat rowX = (w-rowWidth)/2.0;
            for (NSInteger col = 0; col < (NSInteger)row.count; col++) {
                NSString *character = [row objectAtIndex:col];
                [self keyboardButton:character
                                frame:CGRectMake(rowX + col*(keyW+gapX), startY + rowIndex*(keyH+gapY), keyW, keyH)
                               parent:parent
                               action:[@"insert:" stringByAppendingString:character]];
            }
        }

        CGFloat shortcutY = startY + 6*(keyH+gapY) + 2.0;
        NSArray *shortcuts = @[@".", @"-", @"@", @".com", @".it"];
        CGFloat shortW = 190.0;
        CGFloat shortGap = 22.0;
        CGFloat shortStart = (w - (shortW*5.0 + shortGap*4.0))/2.0;
        for (NSInteger i = 0; i < (NSInteger)shortcuts.count; i++) {
            NSString *shortcut = [shortcuts objectAtIndex:i];
            [self keyboardButton:shortcut
                            frame:CGRectMake(shortStart+i*(shortW+shortGap), shortcutY, shortW, 58.0)
                           parent:parent
                           action:[@"insert:" stringByAppendingString:shortcut]];
        }
    }

    if (_keyboardPage != 3) {
        CGFloat bottomY = 894.0;
        NSArray *bottomTitles = @[ATVText("keyboard.space"), @"⌫", ATVText("keyboard.clear"), ATVText("keyboard.enter")];
        NSArray *bottomActions = @[@"space", @"backspace", @"clear", @"enter"];
        NSArray *bottomWidths = @[@390.0, @220.0, @280.0, @280.0];
        CGFloat bottomGap = 22.0;
        CGFloat totalBottomWidth = 0.0;
        for (NSNumber *width in bottomWidths) totalBottomWidth += width.doubleValue;
        totalBottomWidth += bottomGap * 3.0;
        CGFloat bottomX = (w-totalBottomWidth)/2.0;
        for (NSInteger i = 0; i < (NSInteger)bottomTitles.count; i++) {
            CGFloat width = [[bottomWidths objectAtIndex:i] doubleValue];
            [self keyboardButton:[bottomTitles objectAtIndex:i]
                            frame:CGRectMake(bottomX, bottomY, width, 78.0)
                           parent:parent
                           action:[bottomActions objectAtIndex:i]];
            bottomX += width + bottomGap;
        }
    }
}

- (void)updateFocus {
    for (NSUInteger i = 0; i < _focusItems.count; i++) {
        UIButton *button = [_focusItems objectAtIndex:i];
        BOOL focused = ((NSInteger)i == _focusIndex);
        NSString *action = button.accessibilityIdentifier ?: @"";
        NSInteger tabPage = [action isEqualToString:@"tab:lower"] ? 0 :
                            ([action isEqualToString:@"tab:upper"] ? 1 :
                            ([action isEqualToString:@"tab:symbol"] ? 2 :
                            ([action isEqualToString:@"tab:recent"] ? 3 : -1)));
        BOOL selectedTab = (tabPage == _keyboardPage);
        button.layer.borderColor = focused ? ATVColor(77, 190, 255).CGColor :
                                   (selectedTab ? ATVColor(180, 218, 245).CGColor : ATVColor(48, 69, 91).CGColor);
        button.backgroundColor = focused ? ATVColor(35, 75, 105) :
                                 (selectedTab ? ATVColor(83, 91, 98) : ATVColor(27, 42, 61));
        button.transform = focused ? CGAffineTransformMakeScale(1.035, 1.035) : CGAffineTransformIdentity;
    }
}

- (void)renderCurrentScreen {
    if (!_contentView) return;
    [self clearContent];

    CGFloat w = _contentView.bounds.size.width;
    CGFloat h = _contentView.bounds.size.height;
    CGFloat left = 145.0;
    CGFloat right = w - 145.0;

    if (_mode == 0) {
        [self label:ATVText("app.title") frame:CGRectMake(left, 105, 900, 90) size:68 color:ATVColor(245, 249, 253)];
        [self label:ATVText("home.tagline") frame:CGRectMake(left+3, 195, 900, 48) size:29 color:ATVColor(157, 177, 197)];

        UIButton *address = [self button:_address.length > 8 ? _address : ATVText("home.searchPrompt") frame:CGRectMake(left, 305, right-left, 105) tag:1];
        address.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        address.contentEdgeInsets = UIEdgeInsetsMake(0, 38, 0, 25);
        address.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:31] ?: [UIFont boldSystemFontOfSize:31];

        [self label:ATVText("home.quickAccess") frame:CGRectMake(left+2, 455, 600, 42) size:20 color:ATVColor(116, 145, 171)];
        CGFloat gap = 22;
        CGFloat cardW = (right-left-gap*3)/4.0;
        CGFloat cardY = 510;
        CGFloat cardH = 155;
        [self button:[NSString stringWithFormat:@"★\n%@", ATVText("home.favorites")] frame:CGRectMake(left, cardY, cardW, cardH) tag:2];
        [self button:[NSString stringWithFormat:@"◷\n%@", ATVText("home.history")] frame:CGRectMake(left+cardW+gap, cardY, cardW, cardH) tag:3];
        [self button:[NSString stringWithFormat:@"＋\n%@", ATVText("home.addFavorite")] frame:CGRectMake(left+(cardW+gap)*2, cardY, cardW, cardH) tag:4];
        [self button:[NSString stringWithFormat:@"⚙\n%@", ATVText("settings.title")] frame:CGRectMake(left+(cardW+gap)*3, cardY, cardW, cardH) tag:5];

        UIView *phoneCard = [[UIView alloc] initWithFrame:CGRectMake(left, 700, right-left, 205)];
        phoneCard.backgroundColor = ATVColor(18, 38, 57);
        phoneCard.layer.cornerRadius = 13.0;
        phoneCard.layer.borderWidth = 2.0;
        phoneCard.layer.borderColor = ATVColor(45, 170, 235).CGColor;
        [_contentView addSubview:phoneCard];
        [self label:ATVText("home.phoneTitle") frame:CGRectMake(left+25, 713, right-left-50, 36) size:24 color:ATVColor(90, 202, 255)];
        NSString *phoneAddress = _phoneInputServer.displayAddress ?: ATVText("home.ipUnavailable");
        [self label:ATVText("home.phoneInstruction") frame:CGRectMake(left+25, 750, right-left-50, 32) size:20 color:ATVColor(173, 198, 219)];
        UILabel *phoneURL = [self label:phoneAddress frame:CGRectMake(left+25, 783, right-left-50, 42) size:28 color:ATVColor(245, 249, 253)];
        phoneURL.adjustsFontSizeToFitWidth = YES;
        phoneURL.minimumScaleFactor = 0.65;
        [self label:[NSString stringWithFormat:ATVText("home.phoneCode"), _phoneInputServer.pairingCode ?: @"------"]
              frame:CGRectMake(left+25, 831, right-left-50, 42) size:25 color:ATVColor(245, 249, 253)];
        [self label:ATVText("home.remoteHint") frame:CGRectMake(left, h-95, right-left, 42) size:19 color:ATVColor(125, 145, 165)];
    } else if (_mode == 1) {
        [self label:ATVText("keyboard.title") frame:CGRectMake(left, 42, 1200, 72) size:52 color:ATVColor(245,249,253)];
        _addressLabel = [self label:_address frame:CGRectMake(180, 210, w-360, 70) size:30 color:ATVColor(226,239,250)];
        _addressLabel.backgroundColor = ATVColor(27,42,61);
        _addressLabel.layer.cornerRadius = 10;
        _addressLabel.clipsToBounds = YES;
        _addressLabel.textAlignment = NSTextAlignmentLeft;
        _addressLabel.frame = CGRectInset(_addressLabel.frame, -5, 0);
        [self buildKeyboardInView:_contentView webMode:NO];
    } else if (_mode == 2) {
        [self label:ATVText("app.title") frame:CGRectMake(70, 24, 400, 55) size:34 color:ATVColor(245,249,253)];
        [self button:ATVText("web.home") frame:CGRectMake(w-250, 18, 180, 62) tag:10];
        [self button:ATVText("web.back") frame:CGRectMake(w-460, 18, 190, 62) tag:11];
        [self label:_address frame:CGRectMake(70, 88, w-140, 42) size:20 color:ATVColor(160,184,205)];
        _loadingBar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _loadingBar.frame = CGRectMake(70, 132, w-140, 5);
        _loadingBar.progressTintColor = ATVColor(45,170,235);
        _loadingBar.trackTintColor = ATVColor(32,45,59);
        _loadingBar.hidden = YES;
        [_contentView addSubview:_loadingBar];
        _webView = [[UIWebView alloc] initWithFrame:CGRectMake(0, 145, w, h-145)];
        _webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _webView.delegate = self;
        _webView.scalesPageToFit = YES;
        _webView.mediaPlaybackRequiresUserAction = NO;
        _webView.allowsInlineMediaPlayback = NO;
        _webView.mediaPlaybackAllowsAirPlay = YES;
        [_contentView addSubview:_webView];

        // Transparent overlay receives remote-controlled pointer coordinates.
        // It never intercepts UIKit touches; clicks are dispatched into the page.
        _cursorOverlay = [[UIView alloc] initWithFrame:_webView.frame];
        _cursorOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _cursorOverlay.backgroundColor = [UIColor clearColor];
        _cursorOverlay.userInteractionEnabled = NO;
        [_contentView addSubview:_cursorOverlay];

        _cursorView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 34, 34)];
        _cursorView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        _cursorView.layer.cornerRadius = 17.0;
        _cursorView.layer.borderWidth = 3.0;
        _cursorView.layer.borderColor = [UIColor whiteColor].CGColor;
        _cursorView.layer.shadowColor = [UIColor blackColor].CGColor;
        _cursorView.layer.shadowOpacity = 0.9;
        _cursorView.layer.shadowRadius = 4.0;
        _cursorView.layer.shadowOffset = CGSizeMake(0, 2);
        _cursorView.userInteractionEnabled = NO;
        [_cursorOverlay addSubview:_cursorView];

        UIView *cursorDot = [[UIView alloc] initWithFrame:CGRectMake(12, 12, 10, 10)];
        cursorDot.backgroundColor = [UIColor whiteColor];
        cursorDot.layer.cornerRadius = 5.0;
        [_cursorView addSubview:cursorDot];

        _scrollMode = NO;
        _cursorPosition = CGPointMake(CGRectGetMidX(_cursorOverlay.bounds),
                                      CGRectGetMidY(_cursorOverlay.bounds));
        [self updateNavigationModeUI];

        NSURL *url = [NSURL URLWithString:_address];
        if (url && url.scheme.length) {
            NSString *ua = ATVCurrentUserAgent();
            ATVLog(@"Browser: loading %@ (UA profile=%@ adblock=%@)",
                   _address, ATVCurrentUserAgentProfile(), ATVAdBlockIsEnabled() ? @"ON" : @"OFF");
            NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                                   cachePolicy:NSURLRequestUseProtocolCachePolicy
                                                               timeoutInterval:35.0];
            // Explicit request headers override the NSUserDefaults UserAgent.
            // Keep this in sync with the active profile.
            [request setValue:ua forHTTPHeaderField:@"User-Agent"];
            [_webView loadRequest:request];
        } else {
            ATVLog(@"Browser: invalid URL %@", _address);
        }
    } else if (_mode == 6) {
        _contentView.backgroundColor = [UIColor blackColor];
        _nativePlayer = _nativeMediaURL ? [AVPlayer playerWithURL:_nativeMediaURL] : nil;
        [self label:ATVText("player.title") frame:CGRectMake(70, 24, 800, 55) size:34 color:ATVColor(245,249,253)];
        [self button:ATVText("web.home") frame:CGRectMake(w-250, 18, 180, 62) tag:10];
        _nativePlayerStatusLabel = [self label:ATVText("player.loading") frame:CGRectMake(140, h-150, w-280, 50) size:25 color:ATVColor(230,238,245)];
        _nativePlayerStatusLabel.textAlignment = NSTextAlignmentCenter;
        _nativePlayerLayer = [AVPlayerLayer playerLayerWithPlayer:_nativePlayer];
        _nativePlayerLayer.frame = CGRectMake(0, 0, w, h);
        _nativePlayerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
        [_contentView.layer insertSublayer:_nativePlayerLayer atIndex:0];
        [self label:ATVText("player.controls")
              frame:CGRectMake(140, h-82, w-280, 38) size:18 color:ATVColor(180,195,207)];
        _nativePlayerStatusTimer = [NSTimer scheduledTimerWithTimeInterval:1.0
                                                                      target:self
                                                                    selector:@selector(updateNativePlayerStatus:)
                                                                    userInfo:nil
                                                                     repeats:YES];
        [self updateNativePlayerStatus:nil];
        [_nativePlayer play];
    } else if (_mode == 3 || _mode == 4) {
        NSString *heading = _mode == 3 ? ATVText("home.favorites") : ATVText("home.history");
        [self label:heading frame:CGRectMake(left, 105, 900, 80) size:60 color:ATVColor(245,249,253)];
        NSArray *items = _mode == 3 ? _favorites : _history;
        if (items.count == 0) {
            [self label:_mode == 3 ? ATVText("list.emptyFavorites") : ATVText("list.emptyHistory")
                  frame:CGRectMake(left, 260, right-left, 60) size:30 color:ATVColor(164,184,202)];
        } else {
            NSInteger start = _mode == 4 ? MIN(_historyPageOffset, MAX(0, (NSInteger)items.count-1)) : 0;
            NSInteger visibleCount = MIN(6, (NSInteger)items.count-start);
            for (NSInteger i=0; i<visibleCount; i++) {
                NSInteger itemIndex = start+i;
                [self button:[items objectAtIndex:itemIndex]
                       frame:CGRectMake(left, 205+i*100, right-left, 82)
                        tag:300+itemIndex];
            }
        }
        if (_mode == 4 && _history.count > 6) {
            UIButton *previous = [self button:ATVText("list.previous") frame:CGRectMake(left, 820, 300, 70) tag:20];
            previous.enabled = _historyPageOffset > 0;
            UIButton *next = [self button:ATVText("list.next") frame:CGRectMake(left+330, 820, 300, 70) tag:21];
            next.enabled = _historyPageOffset+6 < (NSInteger)_history.count;
        }
        [self button:ATVText("list.backHome") frame:CGRectMake(left, h-145, 330, 82) tag:10];
    } else if (_mode == 7) {
        [self label:ATVText("settings.title") frame:CGRectMake(left, 56, 1000, 74) size:54 color:ATVColor(245,249,253)];
        [self label:_settingsNotice.length ? _settingsNotice : ATVText("settings.description")
              frame:CGRectMake(left, 134, right-left, 42) size:23 color:_settingsNotice.length ? ATVColor(110,215,155) : ATVColor(173,198,219)];

        NSString *languageName = ATVLocalized([@"language." stringByAppendingString:ATVLanguageCode()]);
        UIButton *language = [self button:[NSString stringWithFormat:@"%@\n%@", ATVText("settings.language"), languageName]
                                    frame:CGRectMake(left, 198, right-left, 112) tag:700];
        language.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:27] ?: [UIFont boldSystemFontOfSize:27];

        NSString *adblockState = ATVAdBlockIsEnabled() ? ATVText("settings.on") : ATVText("settings.off");
        NSString *adblockTitle = [NSString stringWithFormat:@"%@\n%@ (%@: %lu)",
                                  ATVText("settings.adblock"), adblockState,
                                  ATVText("settings.blockedCount"), (unsigned long)ATVAdBlockBlockedCount()];
        UIButton *adblock = [self button:adblockTitle frame:CGRectMake(left, 326, right-left, 112) tag:701];
        adblock.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:27] ?: [UIFont boldSystemFontOfSize:27];

        NSString *uaName = ATVLocalized([@"ua." stringByAppendingString:ATVCurrentUserAgentProfile()]);
        UIButton *uaButton = [self button:[NSString stringWithFormat:@"%@\n%@", ATVText("settings.userAgent"), uaName]
                                    frame:CGRectMake(left, 454, right-left, 112) tag:702];
        uaButton.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:27] ?: [UIFont boldSystemFontOfSize:27];

        NSString *searchName = ATVLocalized([@"search." stringByAppendingString:ATVCurrentSearchEngine()]);
        UIButton *searchButton = [self button:[NSString stringWithFormat:@"%@\n%@", ATVText("settings.searchEngine"), searchName]
                                        frame:CGRectMake(left, 582, right-left, 112) tag:704];
        searchButton.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:27] ?: [UIFont boldSystemFontOfSize:27];

        UIButton *clearCache = [self button:ATVText("settings.clearCache")
                                      frame:CGRectMake(left, 710, right-left, 98) tag:703];
        clearCache.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:27] ?: [UIFont boldSystemFontOfSize:27];

        [self button:ATVText("list.backHome") frame:CGRectMake(left, h-125, 360, 74) tag:10];
    } else if (_mode == 8) {
        [self label:ATVText("language.title") frame:CGRectMake(left, 70, 1100, 84) size:58 color:ATVColor(245,249,253)];
        NSArray *codes = @[@"it", @"en", @"de", @"fr", @"es"];
        for (NSInteger i = 0; i < (NSInteger)codes.count; i++) {
            NSString *code = [codes objectAtIndex:i];
            NSString *name = ATVLocalized([@"language." stringByAppendingString:code]);
            if ([code isEqualToString:ATVLanguageCode()]) name = [NSString stringWithFormat:@"✓  %@", name];
            UIButton *option = [self button:name frame:CGRectMake(left, 170+i*115, right-left, 86) tag:800+i];
            option.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:30] ?: [UIFont boldSystemFontOfSize:30];
        }
        [self button:ATVText("settings.back") frame:CGRectMake(left, h-100, 360, 70) tag:10];
    } else if (_mode == 9) {
        [self label:ATVText("ua.title") frame:CGRectMake(left, 70, 1100, 84) size:56 color:ATVColor(245,249,253)];
        [self label:ATVText("ua.description") frame:CGRectMake(left, 152, right-left, 44) size:23 color:ATVColor(173,198,219)];
        NSArray *profiles = ATVAvailableUserAgentProfiles();
        NSString *current = ATVCurrentUserAgentProfile();
        for (NSInteger i = 0; i < (NSInteger)profiles.count; i++) {
            NSString *profile = [profiles objectAtIndex:i];
            NSString *name = ATVLocalized([@"ua." stringByAppendingString:profile]);
            if ([profile isEqualToString:current]) name = [NSString stringWithFormat:@"✓  %@", name];
            UIButton *option = [self button:name frame:CGRectMake(left, 230+i*130, right-left, 98) tag:900+i];
            option.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:29] ?: [UIFont boldSystemFontOfSize:29];
        }
        [self button:ATVText("settings.back") frame:CGRectMake(left, h-115, 360, 74) tag:10];
    } else if (_mode == 10) {
        [self label:ATVText("search.title") frame:CGRectMake(left, 70, 1100, 84) size:56 color:ATVColor(245,249,253)];
        [self label:ATVText("search.description") frame:CGRectMake(left, 152, right-left, 44) size:23 color:ATVColor(173,198,219)];
        NSArray *engines = ATVAvailableSearchEngines();
        NSString *current = ATVCurrentSearchEngine();
        for (NSInteger i = 0; i < (NSInteger)engines.count; i++) {
            NSString *engine = [engines objectAtIndex:i];
            NSString *name = ATVLocalized([@"search." stringByAppendingString:engine]);
            if ([engine isEqualToString:current]) name = [NSString stringWithFormat:@"✓  %@", name];
            UIButton *option = [self button:name frame:CGRectMake(left, 240+i*140, right-left, 106) tag:1000+i];
            option.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:29] ?: [UIFont boldSystemFontOfSize:29];
        }
        [self button:ATVText("settings.back") frame:CGRectMake(left, h-115, 360, 74) tag:10];
    }
    [self updateFocus];
}

- (void)submitAddress {
    NSString *candidate = [_address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (candidate.length == 0 || [candidate isEqualToString:@"https://"]) {
        _mode = 0;
        [self renderCurrentScreen];
        return;
    }
    if ([candidate rangeOfCharacterFromSet:[NSCharacterSet whitespaceCharacterSet]].location != NSNotFound) {
        candidate = ATVSearchURLForQuery(candidate);
    } else if (![candidate containsString:@"://"]) {
        if ([candidate rangeOfString:@"."].location != NSNotFound) {
            candidate = [@"https://" stringByAppendingString:candidate];
        } else {
            candidate = ATVSearchURLForQuery(candidate);
        }
    }
    [_address setString:candidate];
    if ([self isDirectMediaAddress:candidate]) {
        NSURL *mediaURL = [NSURL URLWithString:candidate];
        if (mediaURL) {
            [self openNativePlayerURL:mediaURL];
            return;
        }
    }
    _mode = 2;
    if (![_history containsObject:_address]) [_history insertObject:[_address copy] atIndex:0];
    if (_history.count > 50) [_history removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:_history forKey:@"ATVBrowserHistory"];
    [self renderCurrentScreen];
}

- (BOOL)isDirectMediaAddress:(NSString *)address {
    NSURL *url = [NSURL URLWithString:address];
    NSString *extension = url.pathExtension.lowercaseString;
    return [@[@"mp4", @"m4v", @"mov", @"m3u8"] containsObject:extension];
}

- (void)openNativePlayerURL:(NSURL *)url {
    [self stopKeyRepeat];
    ATVLog(@"Native player opening direct media URL: %@", url.absoluteString);
    _nativeMediaURL = url;
    if (![_history containsObject:url.absoluteString]) [_history insertObject:url.absoluteString atIndex:0];
    if (_history.count > 50) [_history removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:_history forKey:@"ATVBrowserHistory"];
    _mode = 6;
    [self renderCurrentScreen];
}

- (void)updateNativePlayerStatus:(NSTimer *)timer {
    if (!_nativePlayerStatusLabel || !_nativePlayer) return;
    AVPlayerItem *item = _nativePlayer.currentItem;
    if (item.status == AVPlayerItemStatusFailed) {
        ATVLog(@"Native player failed: %@", item.error);
        _nativePlayerStatusLabel.text = [NSString stringWithFormat:ATVText("player.failed"), item.error.localizedDescription ?: ATVText("player.unsupported")];
        return;
    }
    Float64 current = CMTimeGetSeconds(_nativePlayer.currentTime);
    Float64 duration = CMTimeGetSeconds(item.duration);
    NSString *state = _nativePlayer.rate > 0.0 ? ATVText("player.playing") : ATVText("player.paused");
    if (isfinite(duration) && duration > 0.0 && isfinite(current)) {
        NSInteger now = (NSInteger)current;
        NSInteger total = (NSInteger)duration;
        _nativePlayerStatusLabel.text = [NSString stringWithFormat:@"%@   %02ld:%02ld / %02ld:%02ld",
            state, (long)(now/60), (long)(now%60), (long)(total/60), (long)(total%60)];
    } else if (item.status == AVPlayerItemStatusReadyToPlay) {
        _nativePlayerStatusLabel.text = state;
    } else {
        _nativePlayerStatusLabel.text = ATVText("player.loading");
    }
}

- (void)toggleNativePlayback {
    if (!_nativePlayer) return;
    if (_nativePlayer.rate > 0.0) [_nativePlayer pause];
    else [_nativePlayer play];
    [self updateNativePlayerStatus:nil];
}

- (void)seekNativePlayerBy:(NSInteger)seconds {
    if (!_nativePlayer) return;
    Float64 current = CMTimeGetSeconds(_nativePlayer.currentTime);
    if (!isfinite(current)) current = 0.0;
    [_nativePlayer seekToTime:CMTimeMakeWithSeconds(MAX(0.0, current+seconds), 600)
            toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
}

- (void)openAddressFromPhone:(NSString *)url {
    NSString *candidate = [url stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!candidate.length) return;
    ATVLog(@"Address received from iPhone: %@", candidate);
    [_address setString:candidate];
    _mode = 1;
    [self submitAddress];
}

- (NSString *)javascriptStringLiteral:(NSString *)string {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@[string ?: @""] options:0 error:NULL];
    NSString *arrayJSON = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (arrayJSON.length < 2) return @"""";
    return [arrayJSON substringWithRange:NSMakeRange(1, arrayJSON.length-2)];
}

- (void)openWebKeyboardWithEncodedValue:(NSString *)encodedValue {
    if (_mode != 2 || !_webView) return;
    _webInputText = [encodedValue stringByRemovingPercentEncoding] ?: @"";
    _webReturnFocusItems = [_focusItems copy];
    _webReturnFocusIndex = _focusIndex;
    _focusItems = [NSMutableArray array];
    _focusIndex = 0;
    _webKeyboardOverlay = [[UIView alloc] initWithFrame:_contentView.bounds];
    _webKeyboardOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _webKeyboardOverlay.backgroundColor = [UIColor colorWithWhite:0.03 alpha:0.90];
    _webKeyboardOverlay.userInteractionEnabled = YES;
    [_contentView addSubview:_webKeyboardOverlay];
    _mode = 5;
    [self buildKeyboardInView:_webKeyboardOverlay webMode:YES];
    [self updateFocus];
}

- (void)rebuildWebKeyboard {
    if (!_webKeyboardOverlay) return;
    for (UIView *view in [_webKeyboardOverlay.subviews copy]) [view removeFromSuperview];
    [_focusItems removeAllObjects];
    [self buildKeyboardInView:_webKeyboardOverlay webMode:YES];
    // The four tabs are always the first focus items. Keep focus on the
    // selected tab after switching pages, so Down enters that page's content.
    _focusIndex = _keyboardPage;
    [self updateFocus];
}

- (void)closeWebKeyboard {
    [_webKeyboardOverlay removeFromSuperview];
    _webKeyboardOverlay = nil;
    _mode = 2;
    _focusItems = [_webReturnFocusItems mutableCopy] ?: [NSMutableArray array];
    _focusIndex = _webReturnFocusIndex;
    _webReturnFocusItems = nil;
    [self updateFocus];
}

- (void)applyWebKeyboardOperation:(NSString *)operation value:(NSString *)value {
    if (!_webView) return;
    NSString *op = [self javascriptStringLiteral:operation];
    NSString *quoted = [self javascriptStringLiteral:value ?: @""];
    NSString *script = [NSString stringWithFormat:
        @"(function(){var e=window.__atvBrowserTarget;if(!e)return '';var v=String(e.value||'');var a=(typeof e.selectionStart==='number')?e.selectionStart:v.length;var b=(typeof e.selectionEnd==='number')?e.selectionEnd:v.length;var k=%@;if(%@==='insert'){v=v.substring(0,a)+k+v.substring(b);a=a+k.length;}else if(%@==='backspace'){if(a===b&&a>0)a--;v=v.substring(0,a)+v.substring(b);}else if(%@==='clear'){v='';a=0;}e.value=v;try{e.setSelectionRange(a,a);}catch(z){}try{var ev=document.createEvent('HTMLEvents');ev.initEvent('input',true,false);e.dispatchEvent(ev);}catch(z){}return encodeURIComponent(v);})()",
        quoted, op, op, op];
    NSString *encoded = [_webView stringByEvaluatingJavaScriptFromString:script];
    if ([encoded isKindOfClass:[NSString class]] && [encoded length])
        _webInputText = [encoded stringByRemovingPercentEncoding] ?: _webInputText;
    _webInputLabel.text = _webInputText ?: @"";
}

- (void)submitWebKeyboardInput {
    NSString *script = @"(function(){var e=window.__atvBrowserTarget;if(!e)return 'missing';try{var c=document.createEvent('HTMLEvents');c.initEvent('change',true,false);e.dispatchEvent(c);}catch(z){}var f=e.form;if(f){try{HTMLFormElement.prototype.submit.call(f);return 'submitted';}catch(z){}}return 'no-form';})()";
    NSString *result = [_webView stringByEvaluatingJavaScriptFromString:script];
    ATVLog(@"Web keyboard submit: %@", result);
    [self closeWebKeyboard];
}

- (void)buttonPressed:(UIButton *)sender {
    NSInteger tag = sender.tag;
    NSString *action = sender.accessibilityIdentifier ?: @"";

    if (_mode == 1 || _mode == 5) {
        if ([action hasPrefix:@"tab:"]) {
            if ([action isEqualToString:@"tab:lower"]) _keyboardPage = 0;
            else if ([action isEqualToString:@"tab:upper"]) _keyboardPage = 1;
            else if ([action isEqualToString:@"tab:symbol"]) _keyboardPage = 2;
            else if ([action isEqualToString:@"tab:recent"]) _keyboardPage = 3;
            if (_mode == 1) {
                [self renderCurrentScreen];
                _focusIndex = _keyboardPage;
                [self updateFocus];
            }
            else [self rebuildWebKeyboard];
            return;
        }

        if (_mode == 1) {
            if ([action hasPrefix:@"insert:"]) {
                [_address appendString:[action substringFromIndex:7]];
            } else if ([action isEqualToString:@"recent"]) {
                [_address setString:sender.titleLabel.text ?: @""];
            } else if ([action isEqualToString:@"space"]) {
                [_address appendString:@" "];
            } else if ([action isEqualToString:@"backspace"] && _address.length) {
                [_address deleteCharactersInRange:NSMakeRange(_address.length-1, 1)];
            } else if ([action isEqualToString:@"clear"]) {
                [_address setString:@""];
            } else if ([action isEqualToString:@"enter"]) {
                [self submitAddress];
                return;
            } else if ([action isEqualToString:@"cancel"]) {
                _mode = 0;
                [self renderCurrentScreen];
                return;
            }
            _addressLabel.text = _address;
            [self updateFocus];
            return;
        }

        if ([action hasPrefix:@"insert:"]) {
            [self applyWebKeyboardOperation:@"insert" value:[action substringFromIndex:7]];
        } else if ([action isEqualToString:@"recent"]) {
            NSString *recent = sender.titleLabel.text ?: @"";
            [self applyWebKeyboardOperation:@"clear" value:@""];
            [self applyWebKeyboardOperation:@"insert" value:recent];
        } else if ([action isEqualToString:@"space"]) {
            [self applyWebKeyboardOperation:@"insert" value:@" "];
        } else if ([action isEqualToString:@"backspace"]) {
            [self applyWebKeyboardOperation:@"backspace" value:@""];
        } else if ([action isEqualToString:@"clear"]) {
            [self applyWebKeyboardOperation:@"clear" value:@""];
        } else if ([action isEqualToString:@"enter"]) {
            [self submitWebKeyboardInput];
            return;
        } else if ([action isEqualToString:@"cancel"]) {
            [self closeWebKeyboard];
            return;
        }
        return;
    }

    if (_mode == 6) {
        if (tag == 10) {
            _mode = 0;
            [self renderCurrentScreen];
        }
        return;
    }

    if (_mode == 7) {
        NSInteger restoreFocus = _focusIndex;
        if (tag == 10) {
            _settingsNotice = nil;
            _mode = 0;
        } else if (tag == 700) {
            _settingsNotice = nil;
            _mode = 8;
        } else if (tag == 701) {
            ATVSetAdBlockEnabled(!ATVAdBlockIsEnabled());
            _settingsNotice = nil;
            [self renderCurrentScreen];
            _focusIndex = MIN(restoreFocus, MAX(0, (NSInteger)_focusItems.count - 1));
            [self updateFocus];
            return;
        } else if (tag == 702) {
            _settingsNotice = nil;
            _mode = 9;
        } else if (tag == 704) {
            _settingsNotice = nil;
            _mode = 10;
        } else if (tag == 703) {
            ATVClearBrowserCacheAndCookies();
            _settingsNotice = ATVText("settings.cacheCleared");
            [self renderCurrentScreen];
            _focusIndex = MIN(restoreFocus, MAX(0, (NSInteger)_focusItems.count - 1));
            [self updateFocus];
            return;
        }
        [self renderCurrentScreen];
        return;
    }

    if (_mode == 8) {
        if (tag == 10) {
            _mode = 7;
        } else if (tag >= 800 && tag <= 804) {
            NSArray *codes = @[@"it", @"en", @"de", @"fr", @"es"];
            [[NSUserDefaults standardUserDefaults] setObject:[codes objectAtIndex:tag-800] forKey:@"ATVBrowserLanguage"];
            _mode = 7;
        }
        [self renderCurrentScreen];
        return;
    }

    if (_mode == 9) {
        NSArray *profiles = ATVAvailableUserAgentProfiles();
        if (tag == 10) {
            _mode = 7;
        } else if (tag >= 900 && tag < 900 + (NSInteger)profiles.count) {
            ATVSetUserAgentProfile([profiles objectAtIndex:tag - 900]);
            _settingsNotice = ATVText("ua.saved");
            _mode = 7;
        }
        [self renderCurrentScreen];
        return;
    }

    if (_mode == 10) {
        NSArray *engines = ATVAvailableSearchEngines();
        if (tag == 10) {
            _mode = 7;
        } else if (tag >= 1000 && tag < 1000 + (NSInteger)engines.count) {
            ATVSetSearchEngine([engines objectAtIndex:tag - 1000]);
            _settingsNotice = ATVText("search.saved");
            _mode = 7;
        }
        [self renderCurrentScreen];
        return;
    }

    if (_mode == 0) {
        if (tag == 1) {
            _keyboardPage = 0;
            _mode = 1;
        } else if (tag == 2) _mode = 3;
        else if (tag == 3) _mode = 4;
        else if (tag == 4) {
            if (_address.length > 8 && ![_favorites containsObject:_address]) {
                [_favorites addObject:[_address copy]];
                [[NSUserDefaults standardUserDefaults] setObject:_favorites forKey:@"ATVBrowserFavorites"];
            }
            ATVLog(@"Bookmark added: %@", _address);
        } else if (tag == 5) _mode = 7;
    } else if (_mode == 2) {
        if (tag == 10) {
            [self stopKeyRepeat];
            _mode = 0;
        } else if (tag == 11 && _webView.canGoBack) [_webView goBack];
    } else if (_mode == 3 || _mode == 4) {
        if (tag == 10) _mode = 0;
        else if (_mode == 4 && tag == 20) {
            _historyPageOffset = MAX(0, _historyPageOffset-6);
        } else if (_mode == 4 && tag == 21 && _historyPageOffset+6 < (NSInteger)_history.count) {
            _historyPageOffset += 6;
        }
        else if (tag >= 300) {
            NSArray *items = _mode == 3 ? _favorites : _history;
            NSInteger index = tag-300;
            if (index >= 0 && index < (NSInteger)items.count) {
                NSString *selectedURL = [items objectAtIndex:index];
                ATVLog(@"History selection index=%ld url=%@", (long)index, selectedURL);
                [_address setString:selectedURL];
                _mode = 2;
                if (![_history containsObject:_address]) [_history insertObject:[_address copy] atIndex:0];
                if (_history.count > 50) [_history removeLastObject];
                [[NSUserDefaults standardUserDefaults] setObject:_history forKey:@"ATVBrowserHistory"];
            }
        }
    }
    [self renderCurrentScreen];
}

- (void)updateNavigationModeUI {
    if (!_cursorOverlay || !_cursorView) return;
    _cursorView.hidden = _scrollMode;
    _cursorView.center = _cursorPosition;
}

- (void)moveCursorByX:(CGFloat)dx y:(CGFloat)dy {
    if (!_cursorOverlay) return;
    CGFloat inset = 18.0;
    CGFloat maxX = MAX(inset, _cursorOverlay.bounds.size.width - inset);
    CGFloat maxY = MAX(inset, _cursorOverlay.bounds.size.height - inset);
    _cursorPosition.x = MIN(maxX, MAX(inset, _cursorPosition.x + dx));
    _cursorPosition.y = MIN(maxY, MAX(inset, _cursorPosition.y + dy));
    [self updateNavigationModeUI];
}

- (void)scrollWebPageByX:(CGFloat)dx y:(CGFloat)dy {
    if (!_webView) return;
    CGFloat viewportWidth = MAX(1.0, _webView.bounds.size.width);
    CGFloat viewportHeight = MAX(1.0, _webView.bounds.size.height);
    NSString *innerScrollScript = [NSString stringWithFormat:
        @"(function(){var e=document.elementFromPoint(window.innerWidth*%.6f,window.innerHeight*%.6f);while(e&&e!==document.body){var s=window.getComputedStyle(e);if((s.overflowY==='auto'||s.overflowY==='scroll')&&e.scrollHeight>e.clientHeight+2){e.scrollLeft+=window.innerWidth*%.6f;e.scrollTop+=window.innerHeight*%.6f;return 'inner';}e=e.parentElement;}return 'page';})()",
        _cursorPosition.x/viewportWidth, _cursorPosition.y/viewportHeight,
        dx/viewportWidth, dy/viewportHeight];
    NSString *scrollTarget = [_webView stringByEvaluatingJavaScriptFromString:innerScrollScript];
    if ([scrollTarget isEqualToString:@"inner"]) return;
    UIScrollView *scrollView = _webView.scrollView;
    CGPoint offset = scrollView.contentOffset;
    CGFloat maxX = MAX(0.0, scrollView.contentSize.width - scrollView.bounds.size.width);
    CGFloat maxY = MAX(0.0, scrollView.contentSize.height - scrollView.bounds.size.height);
    offset.x = MIN(maxX, MAX(0.0, offset.x + dx));
    offset.y = MIN(maxY, MAX(0.0, offset.y + dy));
    [scrollView setContentOffset:offset animated:NO];
}

- (void)clickAtCursorPosition {
    if (!_webView || !_cursorOverlay) return;
    CGFloat width = MAX(1.0, _cursorOverlay.bounds.size.width);
    CGFloat height = MAX(1.0, _cursorOverlay.bounds.size.height);
    CGFloat x = _cursorPosition.x * 1000.0 / width;
    CGFloat y = _cursorPosition.y * 1000.0 / height;
    NSString *script = [NSString stringWithFormat:
        @"(function(){var x=window.innerWidth*%.6f,y=window.innerHeight*%.6f;var e=document.elementFromPoint(x,y);if(!e)return 'target=none';var t=e;while(t&&t!==document.body&&!(/^(A|BUTTON|INPUT|TEXTAREA|SELECT|LABEL)$/.test(t.tagName)||t.onclick||t.getAttribute('role')==='button'))t=t.parentElement;if(!t||t===document.body)t=e;var tag=(t.tagName||'').toUpperCase();var editable=(tag==='TEXTAREA'||(tag==='INPUT'&&!/^(button|submit|reset|checkbox|radio|file|hidden|image)$/i.test(t.type||'text'))||t.isContentEditable);if(editable){window.__atvBrowserTarget=t;try{t.focus();}catch(z){}return 'EDITABLE|'+encodeURIComponent(String(t.value||t.innerText||''))+'|'+tag+'|'+(t.type||'');}window.__atvBrowserTarget=null;try{t.focus();}catch(z){}var names=['pointerdown','mousedown','pointerup','mouseup'];for(var i=0;i<names.length;i++){try{var C=names[i].indexOf('pointer')===0?window.PointerEvent:window.MouseEvent;if(C)t.dispatchEvent(new C(names[i],{bubbles:true,cancelable:true,view:window,clientX:x,clientY:y,button:0,buttons:(i<2?1:0)}));}catch(z){}}try{t.click();}catch(z){}var v=t;while(v&&v!==document.body&&(v.tagName||'').toUpperCase()!=='VIDEO')v=v.parentElement;if(v&&(v.tagName||'').toUpperCase()==='VIDEO'){v.controls=true;try{var p=v.play();if(p&&p.catch)p.catch(function(){});}catch(z){}}return 'CLICK|'+tag+'#'+(t.id||'')+'.'+(t.className||'')+' active='+(document.activeElement?document.activeElement.tagName+'#'+(document.activeElement.id||''):'none')+' viewport='+window.innerWidth+'x'+window.innerHeight+' point='+Math.round(x)+','+Math.round(y);})()",
        x / 1000.0, y / 1000.0];
    NSString *value = [_webView stringByEvaluatingJavaScriptFromString:script] ?: @"";
    if ([value hasPrefix:@"EDITABLE|"]) {
        NSArray *parts = [value componentsSeparatedByString:@"|"];
        NSString *encodedValue = parts.count > 1 ? [parts objectAtIndex:1] : @"";
        ATVLog(@"Web text field focused: %@", value);
        [self openWebKeyboardWithEncodedValue:encodedValue];
    } else {
        ATVLog(@"Pointer click normalized=%.4f,%.4f -> %@", x/1000.0, y/1000.0, value);
    }
}

- (void)stopKeyRepeat {
    [_cursorDisplayLink invalidate];
    _cursorDisplayLink = nil;
    _heldKey = ATVKeyNone;
    _cursorMotionStartTime = 0.0;
    _cursorMotionLastTimestamp = 0.0;
}

- (void)advanceLoadingProgress:(NSTimer *)timer {
    if (!_loadingBar || _loadingBar.progress >= 0.90f) {
        [_loadingProgressTimer invalidate];
        _loadingProgressTimer = nil;
        return;
    }
    _loadingBar.progress = MIN(0.90f, _loadingBar.progress + 0.025f);
}

- (void)hideLoadingBar:(NSTimer *)timer {
    [_loadingHideTimer invalidate];
    _loadingHideTimer = nil;
    _loadingBar.hidden = YES;
    _loadingBar.progress = 0.0f;
}

- (void)finishLoadingBar {
    [_loadingProgressTimer invalidate];
    _loadingProgressTimer = nil;
    if (!_loadingBar) return;
    _loadingBar.progress = 1.0f;
    [_loadingHideTimer invalidate];
    _loadingHideTimer = [NSTimer scheduledTimerWithTimeInterval:0.35
                                                         target:self
                                                       selector:@selector(hideLoadingBar:)
                                                       userInfo:nil
                                                        repeats:NO];
}

- (void)cursorMotionTick:(CADisplayLink *)displayLink {
    if (_heldKey == ATVKeyNone || _mode != 2 || !_webView) {
        [self stopKeyRepeat];
        return;
    }

    CFTimeInterval now = displayLink.timestamp;
    CFTimeInterval dt = now - _cursorMotionLastTimestamp;
    _cursorMotionLastTimestamp = now;
    if (dt <= 0.0) dt = displayLink.duration;
    dt = MIN(dt, 0.05);

    CFTimeInterval held = MAX(0.0, now - _cursorMotionStartTime);
    CGFloat ramp = (CGFloat)MIN(1.0, held / 1.25);
    CGFloat speed = _scrollMode ? (260.0 + ramp * 520.0) : (115.0 + ramp * 285.0);
    CGFloat distance = speed * (CGFloat)dt;
    CGFloat dx = _heldKey == ATVKeyLeft ? -distance : (_heldKey == ATVKeyRight ? distance : 0.0);
    CGFloat dy = _heldKey == ATVKeyUp ? -distance : (_heldKey == ATVKeyDown ? distance : 0.0);

    CGPoint oldCursor = _cursorPosition;
    CGPoint oldOffset = _webView.scrollView.contentOffset;
    if (_scrollMode) [self scrollWebPageByX:dx y:dy];
    else [self moveCursorByX:dx y:dy];

    BOOL moved = _scrollMode
        ? !CGPointEqualToPoint(oldOffset, _webView.scrollView.contentOffset)
        : !CGPointEqualToPoint(oldCursor, _cursorPosition);
    if (!moved) {
        ATVLog(@"Smooth pointer stopped at boundary: direction=%ld scroll=%@ position={%.1f,%.1f}",
               (long)_heldKey, _scrollMode ? @"YES" : @"NO", _cursorPosition.x, _cursorPosition.y);
        [self stopKeyRepeat];
    }
}

- (void)moveKeyboardFocus:(ATVKey)key {
    if (_focusItems.count == 0 || _focusIndex < 0 || _focusIndex >= (NSInteger)_focusItems.count) return;

    UIButton *current = [_focusItems objectAtIndex:_focusIndex];
    CGPoint origin = CGPointMake(CGRectGetMidX(current.frame), CGRectGetMidY(current.frame));
    NSInteger bestIndex = _focusIndex;
    CGFloat bestScore = CGFLOAT_MAX;

    for (NSInteger i = 0; i < (NSInteger)_focusItems.count; i++) {
        if (i == _focusIndex) continue;
        UIButton *candidate = [_focusItems objectAtIndex:i];
        CGPoint point = CGPointMake(CGRectGetMidX(candidate.frame), CGRectGetMidY(candidate.frame));
        CGFloat dx = point.x - origin.x;
        CGFloat dy = point.y - origin.y;

        if (key == ATVKeyLeft || key == ATVKeyRight) {
            BOOL inDirection = key == ATVKeyLeft ? dx < -1.0 : dx > 1.0;
            BOOL sameRow = fabs(dy) < 1.0;
            if (!inDirection || !sameRow) continue;
            CGFloat score = fabs(dx);
            if (score < bestScore) {
                bestScore = score;
                bestIndex = i;
            }
        } else {
            BOOL inDirection = key == ATVKeyUp ? dy < -1.0 : dy > 1.0;
            if (!inDirection) continue;
            // Prefer the key most directly above/below; use distance as a tie-breaker.
            CGFloat score = fabs(dx) * 1000.0 + fabs(dy);
            if (score < bestScore) {
                bestScore = score;
                bestIndex = i;
            }
        }
    }

    if (bestIndex != _focusIndex) {
        _focusIndex = bestIndex;
        [self updateFocus];
    }
}

- (BOOL)handleKey:(ATVKey)key pressed:(BOOL)pressed {
    BOOL arrow = (key == ATVKeyUp || key == ATVKeyDown || key == ATVKeyLeft || key == ATVKeyRight);
    if (!pressed) {
        if (_heldKey == key) {
            CFTimeInterval held = _cursorMotionStartTime > 0.0 ? CACurrentMediaTime() - _cursorMotionStartTime : 0.0;
            ATVLog(@"Navigation released: key=%ld held=%.3fs mode=%ld", (long)key, held, (long)_mode);
            [self stopKeyRepeat];
        }
        return YES;
    }
    if (arrow) {
        if (_heldKey == key) return YES;
        if (_heldKey != ATVKeyNone) [self stopKeyRepeat];
        _heldKey = key;
        if (_mode == 2 && _webView) {
            _cursorMotionStartTime = CACurrentMediaTime();
            _cursorMotionLastTimestamp = _cursorMotionStartTime;
            if (_scrollMode) [self scrollWebPageByX:(key == ATVKeyLeft ? -6.0 : (key == ATVKeyRight ? 6.0 : 0.0))
                                                  y:(key == ATVKeyUp ? -6.0 : (key == ATVKeyDown ? 6.0 : 0.0))];
            else [self moveCursorByX:(key == ATVKeyLeft ? -2.0 : (key == ATVKeyRight ? 2.0 : 0.0))
                                      y:(key == ATVKeyUp ? -2.0 : (key == ATVKeyDown ? 2.0 : 0.0))];
            _cursorDisplayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(cursorMotionTick:)];
            [_cursorDisplayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        } else {
            // Menus move exactly one focus item per press, even if the remote
            // repeats key-down events while a direction is held.
            [self handleKey:key];
        }
        return YES;
    }
    if (key == ATVKeySelectHold) return YES;
    if (key == ATVKeySelect) {
        CFTimeInterval now = CACurrentMediaTime();
        // Some BackRow firmware builds omit SELECT's value=0 release event.
        // Use a short debounce instead of latching the key until release.
        if (_lastSelectActivation > 0.0 && now - _lastSelectActivation < 0.30) return YES;
        _lastSelectActivation = now;
    }
    return [self handleKey:key];
}

- (BOOL)handleKey:(ATVKey)key {
    if (_mode == 5) {
        if (key == ATVKeyMenu || key == ATVKeyMenuHold) {
            [self closeWebKeyboard];
            return YES;
        }
        if (key == ATVKeyUp || key == ATVKeyDown || key == ATVKeyLeft || key == ATVKeyRight) {
            [self moveKeyboardFocus:key];
            return YES;
        }
        if (key == ATVKeySelect || key == ATVKeySelectHold) {
            if (_focusIndex >= 0 && _focusIndex < (NSInteger)_focusItems.count) {
                [[_focusItems objectAtIndex:_focusIndex] sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
            return YES;
        }
        return YES;
    }

    if (_mode == 6) {
        if (key == ATVKeyMenu || key == ATVKeyMenuHold) {
            _mode = 0;
            [self renderCurrentScreen];
            return YES;
        }
        if (key == ATVKeySelect || key == ATVKeyPlayPause) {
            [self toggleNativePlayback];
            return YES;
        }
        if (key == ATVKeyLeft || key == ATVKeyRewind) {
            [self seekNativePlayerBy:-10];
            return YES;
        }
        if (key == ATVKeyRight || key == ATVKeyFastForward) {
            [self seekNativePlayerBy:10];
            return YES;
        }
        return YES;
    }

    if (_mode == 2) {
        if (key == ATVKeyMenu || key == ATVKeyMenuHold) {
            [self stopKeyRepeat];
            _mode = 0;
            [self renderCurrentScreen];
            return YES;
        }
        if (key == ATVKeyUp || key == ATVKeyDown || key == ATVKeyLeft || key == ATVKeyRight) {
            CGFloat step = 38.0;
            if (_scrollMode) {
                CGFloat dx = key == ATVKeyLeft ? -120.0 : (key == ATVKeyRight ? 120.0 : 0.0);
                CGFloat dy = key == ATVKeyUp ? -150.0 : (key == ATVKeyDown ? 150.0 : 0.0);
                [self scrollWebPageByX:dx y:dy];
            } else {
                CGFloat dx = key == ATVKeyLeft ? -step : (key == ATVKeyRight ? step : 0.0);
                CGFloat dy = key == ATVKeyUp ? -step : (key == ATVKeyDown ? step : 0.0);
                // The 0.3.2 vertical flip corrects rendering only; remote axes stay natural.
                [self moveCursorByX:dx y:dy];
            }
            return YES;
        }
        if (key == ATVKeySelect) {
            if (_scrollMode) {
                _scrollMode = NO;
                [self updateNavigationModeUI];
            } else {
                [self clickAtCursorPosition];
            }
            return YES;
        }
        if (key == ATVKeyPlayPause) {
            _scrollMode = !_scrollMode;
            [self updateNavigationModeUI];
            return YES;
        }
        if (key == ATVKeyRewind) {
            if (_webView.canGoBack) [_webView goBack];
            return YES;
        }
        if (key == ATVKeyFastForward) {
            if (_webView.canGoForward) [_webView goForward];
            return YES;
        }
        if (key == ATVKeySelectHold) {
            [self clickAtCursorPosition];
            return YES;
        }
        return YES;
    }

    if (key == ATVKeyMenu) {
        if (_mode == 1) _mode = 0;
        else if (_mode == 8 || _mode == 9 || _mode == 10) _mode = 7;
        else if (_mode != 0) {
            if (_mode == 7) _settingsNotice = nil;
            _mode = 0;
        }
        else return NO;
        [self renderCurrentScreen];
        return YES;
    }

    if (_focusItems.count == 0) return NO;

    if ((_mode == 1 || _mode == 5) && (key == ATVKeyLeft || key == ATVKeyRight || key == ATVKeyUp || key == ATVKeyDown)) {
        [self moveKeyboardFocus:key];
        return YES;
    }

    NSInteger columns = ((_mode == 3 || _mode == 4 || _mode == 7 || _mode == 8 || _mode == 9 || _mode == 10) ? 1 : (_mode == 0 ? 4 : 3));
    if (key == ATVKeyLeft) {
        _focusIndex = MAX(0, _focusIndex-1);
    } else if (key == ATVKeyRight) {
        _focusIndex = MIN((NSInteger)_focusItems.count-1, _focusIndex+1);
    } else if (key == ATVKeyUp) {
        if (_mode == 0 && _focusIndex > 0) _focusIndex = 0;
        else _focusIndex = MAX(0, _focusIndex-columns);
    } else if (key == ATVKeyDown) {
        if (_mode == 0 && _focusIndex == 0) _focusIndex = 1;
        else _focusIndex = MIN((NSInteger)_focusItems.count-1, _focusIndex+columns);
    } else if (key == ATVKeySelect) {
        if (_focusIndex >= 0 && _focusIndex < (NSInteger)_focusItems.count) {
            [[_focusItems objectAtIndex:_focusIndex] sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
        return YES;
    } else if (key == ATVKeyPlayPause) {
        return YES;
    } else if (key == ATVKeyRewind) {
        return YES;
    } else if (key == ATVKeyFastForward) {
        return YES;
    } else return NO;

    [self updateFocus];
    return YES;
}

- (BOOL)webView:(UIWebView *)webView shouldStartLoadWithRequest:(NSURLRequest *)request navigationType:(UIWebViewNavigationType)navigationType {
    NSString *absolute = request.URL.absoluteString;
    if ([request.URL.scheme.lowercaseString isEqualToString:@"atvbrowser-log"]) {
        ATVLog(@"WEB DIAGNOSTIC EVENT: %@", absolute);
        return NO;
    }
    if (absolute.length && ([request.URL.scheme.lowercaseString isEqualToString:@"http"] ||
                            [request.URL.scheme.lowercaseString isEqualToString:@"https"])) {
        [_address setString:absolute];
        ATVLog(@"UIWebView main navigation request: %@", absolute);
        [self startLoadingBar];
    }
    return YES;
}

- (void)startLoadingBar {
    [_loadingHideTimer invalidate];
    _loadingHideTimer = nil;
    if (_loadingBar) {
        _loadingBar.hidden = NO;
        _loadingBar.progress = 0.0f;
        [_loadingProgressTimer invalidate];
        _loadingProgressTimer = [NSTimer scheduledTimerWithTimeInterval:0.10
                                                                  target:self
                                                                selector:@selector(advanceLoadingProgress:)
                                                                userInfo:nil
                                                                 repeats:YES];
    }
    ATVLog(@"Web navigation started: %@", _address);
}

- (void)recordLoadedURL:(NSString *)loadedURL {
    NSURL *loadedURLObject = [NSURL URLWithString:loadedURL];
    BOOL isWebURL = [loadedURLObject.scheme.lowercaseString isEqualToString:@"http"] ||
                    [loadedURLObject.scheme.lowercaseString isEqualToString:@"https"];
    if (loadedURL.length && isWebURL) {
        [_address setString:loadedURL];
        if (![_history containsObject:loadedURL]) [_history insertObject:[loadedURL copy] atIndex:0];
        if (_history.count > 50) [_history removeLastObject];
        [[NSUserDefaults standardUserDefaults] setObject:_history forKey:@"ATVBrowserHistory"];
        ATVLog(@"Main document loaded and recorded: %@ (adblock_blocked=%lu)",
           loadedURL, (unsigned long)ATVAdBlockBlockedCount());
    }
    ATVLog(@"Web navigation finished: %@", _address);
    [self finishLoadingBar];
}

- (void)webViewDidStartLoad:(UIWebView *)webView {
    [self startLoadingBar];
}

- (void)webViewDidFinishLoad:(UIWebView *)webView {
    // Keep each site's own viewport. Only supply a fallback when a page omits it.
    // Also route new-window links into this single WebView, which has no native popup host.
    NSString *script = @"(function(){var m=document.querySelector('meta[name=viewport]');if(!m){m=document.createElement('meta');m.setAttribute('name','viewport');m.setAttribute('content','width=device-width, initial-scale=1.0, minimum-scale=0.5, maximum-scale=2.0, user-scalable=yes');(document.head||document.documentElement).appendChild(m);}if(!window.__atvPopupBridge){window.__atvPopupBridge=true;var oldOpen=window.open;window.open=function(url){if(url&&url!=='about:blank'){window.location.href=url;}return window;};document.addEventListener('click',function(e){var a=e.target;while(a&&a!==document&&String(a.tagName).toUpperCase()!=='A')a=a.parentNode;if(a&&a!==document&&a.target&&a.target.toLowerCase()==='_blank'){e.preventDefault();window.location.href=a.href;}},true);}var vs=document.getElementsByTagName('video'),fs=document.getElementsByTagName('iframe'),v=vs.length?vs[0]:null,st=document.createElement('div').style;window.onerror=function(msg,src,line,col){window.location.href='atvbrowser-log://js?line='+line+'&col='+col+'&msg='+encodeURIComponent(msg)+'&src='+encodeURIComponent(src||'');return false;};for(var i=0;i<vs.length;i++){vs[i].controls=true;vs[i].playsInline=false;vs[i].setAttribute('controls','controls');if(!vs[i].__atvMediaHooks){vs[i].__atvMediaHooks=true;['error','stalled','waiting','playing'].forEach(function(ev){vs[i].addEventListener(ev,function(){var e=vs[i].error;window.location.href='atvbrowser-log://media?event='+ev+'&code='+(e?e.code:0)+'&src='+encodeURIComponent(vs[i].currentSrc||vs[i].src||'');});});}}var mp4=v?v.canPlayType('video/mp4; codecs=\"avc1.42E01E, mp4a.40.2\"'):'none';var hls=v?v.canPlayType('application/vnd.apple.mpegurl'):'none';return String(document.documentElement?document.documentElement.clientWidth:0)+'|'+encodeURIComponent(String(window.location.href||''))+'|media videos='+vs.length+' iframes='+fs.length+' MSE='+typeof window.MediaSource+' mp4='+mp4+' hls='+hls+' src='+encodeURIComponent(v?(v.currentSrc||v.src||''):'')+' frame='+encodeURIComponent(fs.length?(fs[0].src||''):'')+'|viewport-meta='+encodeURIComponent(m?m.getAttribute('content'):'missing')+'|compat fetch='+typeof window.fetch+' Promise='+typeof window.Promise+' URL='+typeof window.URL+' MutationObserver='+typeof window.MutationObserver+' flex='+(('flex' in st)||('-webkit-flex' in st))+' grid='+('grid' in st)+' charset='+(document.characterSet||document.charset||'?')+' scripts='+document.scripts.length+' text='+((document.body&&document.body.innerText)||'').length;})()";
    NSString *result = [webView stringByEvaluatingJavaScriptFromString:script] ?: @"";
    NSArray *parts = [result componentsSeparatedByString:@"|"];
    ATVLog(@"UIWebView viewport=%@", parts.count ? parts[0] : @"?");
    if (parts.count > 2) ATVLog(@"MEDIA DIAGNOSTIC: %@", [parts subarrayWithRange:NSMakeRange(2, parts.count-2)]);
    NSString *loadedURL = parts.count > 1 ? [parts[1] stringByRemovingPercentEncoding] : webView.request.URL.absoluteString;
    [self recordLoadedURL:loadedURL ?: webView.request.URL.absoluteString];
}

- (NSString *)escapeHTML:(NSString *)text {
    if (!text.length) return @"";
    NSString *escaped = [text stringByReplacingOccurrencesOfString:@"&" withString:@"&amp;"];
    escaped = [escaped stringByReplacingOccurrencesOfString:@"<" withString:@"&lt;"];
    escaped = [escaped stringByReplacingOccurrencesOfString:@">" withString:@"&gt;"];
    escaped = [escaped stringByReplacingOccurrencesOfString:@"\"" withString:@"&quot;"];
    return escaped;
}

- (void)showErrorPageForURL:(NSString *)failingURL error:(NSError *)error {
    if (!_webView) return;
    NSString *title = ATVText("error.networkTitle");
    NSString *body = ATVText("error.networkBody");
    if (error.code == NSURLErrorSecureConnectionFailed ||
        error.code == NSURLErrorServerCertificateHasBadDate ||
        error.code == NSURLErrorServerCertificateUntrusted ||
        error.code == NSURLErrorServerCertificateHasUnknownRoot ||
        error.code == NSURLErrorServerCertificateNotYetValid) {
        title = ATVText("error.sslTitle");
        body = ATVText("error.sslBody");
    }
    NSString *safeTitle = [self escapeHTML:title];
    NSString *safeBody = [self escapeHTML:body];
    NSString *safeURL = [self escapeHTML:failingURL ?: _address];
    NSString *safeDetail = [self escapeHTML:error.localizedDescription ?: @""];
    NSString *html = [NSString stringWithFormat:
        @"<!doctype html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>"
         "<style>body{margin:0;padding:8%% 10%%;background:#0b1320;color:#eaf2fa;font-family:-apple-system,HelveticaNeue,Arial,sans-serif;}"
         ".card{background:#122639;border:2px solid #2daaeb;border-radius:14px;padding:36px 42px;max-width:920px;}"
         "h1{margin:0 0 18px;font-size:38px;color:#5acaff;}"
         "p{margin:0 0 18px;font-size:24px;line-height:1.45;color:#dbe7f3;}"
         ".meta{font-size:18px;color:#93adc6;word-break:break-all;margin-top:22px;padding-top:16px;border-top:1px solid #294560;}"
         "</style></head><body><div class='card'><h1>%@</h1><p>%@</p><div class='meta'>%@<br>Code %ld: %@</div></div></body></html>",
        safeTitle, safeBody, safeURL, (long)error.code, safeDetail];
    [_webView loadHTMLString:html baseURL:nil];
}

- (void)webView:(UIWebView *)webView didFailLoadWithError:(NSError *)error {
    if (error.code != NSURLErrorCancelled) {
        ATVLog(@"Web navigation error %ld: %@", (long)error.code, error.localizedDescription);
        [self finishLoadingBar];
        NSString *failingURL = [error.userInfo objectForKey:NSURLErrorFailingURLStringErrorKey] ?: @"";
        BOOL isInternalScheme = [failingURL.lowercaseString hasPrefix:@"atvbrowser-log://"];
        BOOL isFrameInterrupt = ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102);
        if (!isInternalScheme && !isFrameInterrupt && !webView.isLoading) {
            [self showErrorPageForURL:failingURL error:error];
        }
    } else if (!webView.isLoading) {
        [self finishLoadingBar];
    }
}

- (void)didPop {
    ATVLog(@"ATV Browser screen closed");
    [self stopKeyRepeat];
    [_loadingProgressTimer invalidate];
    _loadingProgressTimer = nil;
    [_loadingHideTimer invalidate];
    _loadingHideTimer = nil;
    [_phoneInputServer stop];
    [_nativePlayerStatusTimer invalidate];
    _nativePlayerStatusTimer = nil;
    [_nativePlayer pause];
    [_nativePlayerLayer removeFromSuperlayer];
    _nativePlayerLayer = nil;
    if (_webView) {
        _webView.delegate = nil;
        [_webView stopLoading];
        [_webView removeFromSuperview];
        _webView = nil;
    }
    [_rootView removeFromSuperview];
    _rootView = nil;
    [super didPop];
}

@end
