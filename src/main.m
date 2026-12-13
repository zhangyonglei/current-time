#import <Cocoa/Cocoa.h>
#import <ServiceManagement/ServiceManagement.h>
#import <math.h>
#import <stdlib.h>

#import "CTAboutView.h"
#import "CTBuildInfo.h"
#import "CTClockView.h"
#import "CTGlowView.h"
#import "CTZones.h"

static const CGFloat kWindowWidth = 440.0;
static const CGFloat kWindowHeight = 216.0;
static const CGFloat kAboutWidth = 420.0;
static const CGFloat kAboutHeight = 300.0;

static NSString *const kCTBackgroundColorKey = @"CTWindowBackgroundColor";
static NSString *const kCTWindowOpacityKey = @"CTWindowOpacity";
static NSString *const kCTShowsDateColumnKey = @"CTShowsDateColumn";
static NSString *const kCTShowsWeekdayKey = @"CTShowsWeekday";
static NSString *const kCTShowsSecondsKey = @"CTShowsSeconds";
static NSString *const kCTColonBlinkDisabledKey = @"CTColonBlinkDisabled";
static NSString *const kCTFontStyleKey = @"CTFontStyle";
static NSString *const kCTUses12HourClockKey = @"CTUses12HourClock";
static NSString *const kCTAmpmAtRightKey = @"CTAmpmAtRight";
static NSString *const kCTFlashDisabledKey = @"CTFlashDisabled";
static NSString *const kCTFlashMinutesKey = @"CTFlashMinutes";
static NSString *const kCTFlashIntervalKey = @"CTFlashIntervalMinutes";
static NSString *const kCTFlashIntervalStartKey = @"CTFlashIntervalStart";
static NSString *const kCTFlashColorKey = @"CTFlashColor";
static NSString *const kCTFlashPulseCountKey = @"CTFlashPulseCount";
static NSString *const kCTFlashAreaKey = @"CTFlashArea";
static NSString *const kCTWindowOriginKey = @"CTWindowOrigin";
static const CGFloat kCTMinWindowOpacity = 0.3;

/// 默认在 15/25/30/45/55/60 分刻度提醒；60 与 0 同义。
static const NSInteger kCTDefaultFlashMinutes[] = {15, 25, 30, 45, 55, 0};
static const NSTimeInterval kCTFlashPulseDuration = 0.14;
static const NSInteger kCTDefaultFlashPulseCount = 3;
static const NSInteger kCTMinFlashPulseCount = 1;
static const NSInteger kCTMaxFlashPulseCount = 10;

/// 闪烁范围（可叠加）：整窗背景 / 窗口外沿光晕 / 屏幕四边光晕。
typedef NS_OPTIONS(NSUInteger, CTFlashArea) {
    CTFlashAreaWindow = 1 << 0,
    CTFlashAreaEdgeGlow = 1 << 1,
    CTFlashAreaScreenEdge = 1 << 2,
    CTFlashAreaAll = CTFlashAreaWindow | CTFlashAreaEdgeGlow | CTFlashAreaScreenEdge,
    CTFlashAreaDefault = CTFlashAreaWindow,
};

/// 主窗口：右键在窗口任意位置（含标题栏）弹出快捷菜单。
@interface CTClockWindow : NSWindow
@property (nonatomic, strong) NSMenu *contextMenu;
@end

@implementation CTClockWindow

- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeRightMouseDown && self.contextMenu != nil) {
        [NSMenu popUpContextMenu:self.contextMenu withEvent:event forView:self.contentView];
        return;
    }
    [super sendEvent:event];
}

@end

/// 关于窗口：Esc 关闭。
@interface CTAboutWindow : NSWindow
@end

@implementation CTAboutWindow

- (void)cancelOperation:(id)sender {
    (void)sender;
    [self performClose:nil];
}

@end

/// 光晕窗口：透明、无阴影、不接收鼠标事件，只在闪烁帧出现。
@interface CTGlowWindow : NSWindow
@end

@implementation CTGlowWindow

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeMainWindow {
    return NO;
}

@end

static BOOL CTRenderViewToPNG(NSView *view, NSString *path) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:path atomically:YES];
}

/// 偏好里手写的位置可能是字符串（`defaults write -array` 即如此），两种都接受。
static BOOL CTIsNumericValue(id value) {
    return [value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]];
}

/// 保存的窗口位置可能落在已拔掉的外接屏上：取与窗口重叠面积最大的屏幕，没有交集时用主屏。
static NSScreen *CTScreenForWindowFrame(NSRect frame) {
    NSScreen *best = nil;
    CGFloat bestArea = 0.0;
    for (NSScreen *screen in [NSScreen screens]) {
        NSRect intersection = NSIntersectionRect(screen.visibleFrame, frame);
        CGFloat area = NSWidth(intersection) * NSHeight(intersection);
        if (area > bestArea) {
            bestArea = area;
            best = screen;
        }
    }
    return best ?: [NSScreen mainScreen];
}

/// 把窗口收回该屏幕可见区域内（Dock / 菜单栏之外），窗口本身不缩放。
static NSRect CTClampWindowFrame(NSRect frame, NSScreen *screen) {
    NSRect limits = screen.visibleFrame;
    CGFloat minX = NSMinX(limits);
    CGFloat maxX = NSMaxX(limits) - NSWidth(frame);
    frame.origin.x = maxX >= minX ? MIN(MAX(frame.origin.x, minX), maxX) : minX;
    CGFloat minY = NSMinY(limits);
    CGFloat maxY = NSMaxY(limits) - NSHeight(frame);
    frame.origin.y = maxY >= minY ? MIN(MAX(frame.origin.y, minY), maxY) : minY;
    return frame;
}

static NSString *CTApplicationSupportDir(void) {
    NSString *base = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                          NSUserDomainMask, YES).firstObject;
    NSString *dir = [base stringByAppendingPathComponent:@"CurrentTime"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return dir;
}

/// 配置查找顺序：环境变量 → .app 同级 zones.conf（便携模式）→ ~/Library/Application Support/CurrentTime/zones.conf
static NSString *CTResolveConfigPath(void) {
    const char *env = getenv("CURRENT_TIME_CONFIG");
    if (env != NULL && env[0] != '\0') {
        return [NSString stringWithUTF8String:env];
    }

    NSString *adjacent = [[[NSBundle mainBundle].bundlePath stringByDeletingLastPathComponent]
                          stringByAppendingPathComponent:@"zones.conf"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:adjacent]) {
        return adjacent;
    }

    NSString *path = [CTApplicationSupportDir() stringByAppendingPathComponent:@"zones.conf"];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        [CTZone writeDefaultConfigToPath:path];
    }
    return path;
}

/// 登录项（macOS 13+ 的 SMAppService；更早系统没有该能力）。
static BOOL CTLaunchAtLoginIsEnabled(void) {
    if (@available(macOS 13.0, *)) {
        SMAppServiceStatus status = SMAppService.mainAppService.status;
        return status == SMAppServiceStatusEnabled || status == SMAppServiceStatusRequiresApproval;
    }
    return NO;
}

static BOOL CTLaunchAtLoginSetEnabled(BOOL enabled, NSError **error) {
    if (@available(macOS 13.0, *)) {
        SMAppService *service = SMAppService.mainAppService;
        if (enabled) {
            return [service registerAndReturnError:error];
        }
        return [service unregisterAndReturnError:error];
    }
    return NO;
}

@interface CTAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) CTClockView *clockView;
@property (nonatomic, strong) NSWindow *glowWindow;
@property (nonatomic, strong) CTGlowView *glowView;
@property (nonatomic, strong) CTScreenGlow *screenGlow;
@property (nonatomic, strong) NSWindow *aboutWindow;
@property (nonatomic, strong) NSTimer *tickTimer;
@property (nonatomic, strong) NSTimer *flashTimer;
@property (nonatomic, strong) NSTimer *intervalTimer;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *flashMinutes;
@property (nonatomic, strong) NSDate *lastFlashDate;
@property (nonatomic, strong) NSDate *flashIntervalStart;
@property (nonatomic) NSInteger flashIntervalMinutes;
@property (nonatomic) NSInteger flashPulseCount;
@property (nonatomic) CTFlashArea flashArea;
@property (nonatomic) BOOL flashEnabled;
@property (nonatomic) BOOL flashFrameOn;
@property (nonatomic) NSInteger flashTogglesRemaining;
@property (nonatomic) BOOL renderFlashing;
@property (nonatomic, copy) NSString *configPath;
@property (nonatomic) NSTimeInterval configMTime;
- (BOOL)renderToFile:(NSString *)path;
- (BOOL)renderAboutToFile:(NSString *)path;
- (BOOL)renderGlowToFile:(NSString *)path;
- (BOOL)renderScreenGlowToFile:(NSString *)path;
- (CTClockView *)configuredClockViewForRendering;
- (NSMenu *)buildContextMenu;
- (NSColor *)savedWindowBackground;
- (void)applyWindowBackground:(NSColor *)color persist:(BOOL)persist;
- (BOOL)isWindowBackgroundDefault;
- (void)windowBackgroundColorChanged:(NSColorPanel *)panel;
- (CGFloat)savedWindowOpacity;
- (void)applyWindowOpacity:(CGFloat)opacity persist:(BOOL)persist;
- (void)setWindowOpacityFromMenu:(NSMenuItem *)sender;
- (BOOL)savedShowsDateColumn;
- (void)applyShowsDateColumn:(BOOL)showsDateColumn persist:(BOOL)persist;
- (void)setDateColumnFromMenu:(NSMenuItem *)sender;
- (BOOL)savedShowsWeekday;
- (void)applyShowsWeekday:(BOOL)showsWeekday persist:(BOOL)persist;
- (void)setWeekdayFromMenu:(NSMenuItem *)sender;
- (BOOL)savedShowsSeconds;
- (void)applyShowsSeconds:(BOOL)showsSeconds persist:(BOOL)persist;
- (void)setSecondsFromMenu:(NSMenuItem *)sender;
- (BOOL)savedColonBlink;
- (void)applyColonBlink:(BOOL)blink persist:(BOOL)persist;
- (void)setColonBlinkFromMenu:(NSMenuItem *)sender;
- (CTClockFontStyle)savedFontStyle;
- (void)applyFontStyle:(CTClockFontStyle)fontStyle persist:(BOOL)persist;
- (void)setFontStyleFromMenu:(NSMenuItem *)sender;
- (BOOL)savedUses12HourClock;
- (void)applyUses12HourClock:(BOOL)uses12HourClock persist:(BOOL)persist;
- (void)setClockFormatFromMenu:(NSMenuItem *)sender;
- (BOOL)savedAmpmAtRight;
- (void)applyAmpmAtRight:(BOOL)ampmAtRight persist:(BOOL)persist;
- (void)setAmpmPositionFromMenu:(NSMenuItem *)sender;
- (BOOL)savedFlashEnabled;
- (NSMutableSet<NSNumber *> *)savedFlashMinutes;
- (void)applyFlashEnabled:(BOOL)enabled persist:(BOOL)persist;
- (void)toggleFlashEnabled:(NSMenuItem *)sender;
- (void)applyFlashMinute:(NSInteger)minute enabled:(BOOL)enabled persist:(BOOL)persist;
- (void)toggleFlashMinute:(NSMenuItem *)sender;
- (void)selectAllFlashMinutes:(NSMenuItem *)sender;
- (void)clearAllFlashMinutes:(NSMenuItem *)sender;
- (void)persistFlashMinutes;
- (NSInteger)savedFlashInterval;
- (NSDate *)savedFlashIntervalStart;
- (void)applyFlashInterval:(NSInteger)minutes persist:(BOOL)persist;
- (void)setFlashIntervalFromMenu:(NSMenuItem *)sender;
- (void)rescheduleIntervalTimer;
- (void)handleIntervalTimer:(NSTimer *)timer;
- (NSInteger)savedFlashPulseCount;
- (void)applyFlashPulseCount:(NSInteger)count persist:(BOOL)persist;
- (void)setFlashPulseCountFromMenu:(NSMenuItem *)sender;
- (CTFlashArea)savedFlashArea;
- (void)applyFlashArea:(CTFlashArea)area persist:(BOOL)persist;
- (void)toggleFlashArea:(NSMenuItem *)sender;
- (BOOL)flashAreaShowsWindow;
- (BOOL)flashAreaShowsGlow;
- (BOOL)flashAreaShowsScreenGlow;
- (void)buildGlowWindowIfNeeded;
- (void)updateGlowWindowFrame;
- (void)showGlowWindow;
- (void)hideGlowWindow;
- (void)showScreenGlow;
- (void)hideScreenGlow;
- (void)applyFlashFrameState;
- (void)windowGeometryChanged:(NSNotification *)notification;
- (void)mainWindowWillClose:(NSNotification *)notification;
- (void)saveWindowOrigin;
- (BOOL)restoreWindowOrigin;
- (NSColor *)savedFlashColor;
- (void)applyFlashColor:(NSColor *)color persist:(BOOL)persist;
- (void)resetFlashColor:(id)sender;
- (void)chooseFlashColor:(id)sender;
- (void)flashColorChanged:(NSColorPanel *)panel;
- (void)maybeStartFlashForDate:(NSDate *)date;
- (void)startFlashSequence;
- (void)scheduleFlashTimerAfter:(NSTimeInterval)interval;
- (void)handleFlashTimer:(NSTimer *)timer;
- (void)stopFlashSequence;
- (void)toggleLaunchAtLogin:(NSMenuItem *)sender;
- (void)windowOcclusionChanged:(NSNotification *)notification;
- (void)showAbout:(id)sender;
- (void)aboutWindowWillClose:(NSNotification *)notification;
- (void)resetWindowBackground:(id)sender;
- (void)chooseWindowBackgroundColor:(id)sender;
@end

@implementation CTAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self buildMainMenu];
    [self buildWindow];
    [self applyWindowBackground:[self savedWindowBackground] persist:NO];
    [self applyWindowOpacity:[self savedWindowOpacity] persist:NO];
    self.clockView.showsDateColumn = [self savedShowsDateColumn];
    self.clockView.showsWeekday = [self savedShowsWeekday];
    self.clockView.showsSeconds = [self savedShowsSeconds];
    self.clockView.colonBlink = [self savedColonBlink];
    self.clockView.uses12HourClock = [self savedUses12HourClock];
    self.clockView.ampmAtRight = [self savedAmpmAtRight];
    self.clockView.fontStyle = [self savedFontStyle];
    self.flashEnabled = [self savedFlashEnabled];
    self.flashMinutes = [self savedFlashMinutes];
    self.flashPulseCount = [self savedFlashPulseCount];
    self.flashArea = [self savedFlashArea];
    self.flashIntervalMinutes = [self savedFlashInterval];
    self.flashIntervalStart = [self savedFlashIntervalStart];
    if (self.flashIntervalMinutes > 0) {
        // 间隔模式与具体时刻互斥，启动时以间隔配置为准。
        [self.flashMinutes removeAllObjects];
    }
    self.clockView.flashColor = [self savedFlashColor];
    self.configPath = CTResolveConfigPath();
    [self reloadZonesForce:YES];
    if (![self restoreWindowOrigin]) {
        [self.window center];
    }
    [self scheduleNextTick];
    [self rescheduleIntervalTimer];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    (void)notification;
    [self reloadZonesForce:NO];
    [self.clockView setNeedsDisplay:YES];
    if (self.tickTimer == nil &&
        (self.window.occlusionState & NSWindowOcclusionStateVisible) != 0) {
        [self scheduleNextTick];
    }
}

#pragma mark - 界面

- (void)buildWindow {
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable;
    CTClockWindow *window = [[CTClockWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)
                                                             styleMask:style
                                                               backing:NSBackingStoreBuffered
                                                                 defer:NO];
    window.title = @"Current Time";
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    window.backgroundColor = [NSColor blackColor];
    window.titlebarAppearsTransparent = YES;
    window.movableByWindowBackground = YES;
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenNone;
    window.releasedWhenClosed = NO;
    window.level = NSFloatingWindowLevel;
    window.hidesOnDeactivate = NO;
    window.contextMenu = [self buildContextMenu];

    CTClockView *view = [[CTClockView alloc] initWithFrame:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    view.menu = window.contextMenu;
    window.contentView = view;
    [window makeKeyAndOrderFront:nil];

    self.window = window;
    self.clockView = view;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(windowOcclusionChanged:)
                                                 name:NSWindowDidChangeOcclusionStateNotification
                                               object:window];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(windowGeometryChanged:)
                                                 name:NSWindowDidMoveNotification
                                               object:window];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(windowGeometryChanged:)
                                                 name:NSWindowDidResizeNotification
                                               object:window];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(mainWindowWillClose:)
                                                 name:NSWindowWillCloseNotification
                                               object:window];

    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)applyPreferredWindowSize {
    if (self.window == nil || self.clockView == nil) {
        return;
    }
    NSSize size = [self.clockView preferredContentSize];
    NSRect oldFrame = self.window.frame;
    NSRect newFrame = [self.window frameRectForContentRect:NSMakeRect(0, 0, size.width, size.height)];
    if (fabs(NSWidth(newFrame) - NSWidth(oldFrame)) < 0.5 &&
        fabs(NSHeight(newFrame) - NSHeight(oldFrame)) < 0.5) {
        return;
    }
    newFrame.origin.x = NSMinX(oldFrame) + (NSWidth(oldFrame) - NSWidth(newFrame)) / 2.0;
    newFrame.origin.y = NSMinY(oldFrame) + (NSHeight(oldFrame) - NSHeight(newFrame)) / 2.0;
    [self.window setFrame:newFrame display:YES];
}

- (void)buildMainMenu {
    NSMenu *menuBar = [[NSMenu alloc] init];

    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [menuBar addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    appItem.submenu = appMenu;
    NSMenuItem *about = [appMenu addItemWithTitle:@"About Current Time"
                                           action:@selector(showAbout:)
                                    keyEquivalent:@""];
    about.target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *hide = [[NSMenuItem alloc] initWithTitle:@"Hide Current Time"
                                                  action:@selector(hide:)
                                           keyEquivalent:@"h"];
    [appMenu addItem:hide];
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"Quit Current Time"
                                                  action:@selector(terminate:)
                                           keyEquivalent:@"q"];
    [appMenu addItem:quit];

    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    [menuBar addItem:viewItem];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    viewItem.submenu = viewMenu;
    NSMenuItem *reload = [[NSMenuItem alloc] initWithTitle:@"Reload Configuration"
                                                    action:@selector(reloadConfig:)
                                             keyEquivalent:@"r"];
    reload.target = self;
    [viewMenu addItem:reload];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *close = [[NSMenuItem alloc] initWithTitle:@"Close"
                                                   action:@selector(performClose:)
                                            keyEquivalent:@"w"];
    [viewMenu addItem:close];

    NSApp.mainMenu = menuBar;
}

- (NSMenu *)buildContextMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Current Time"];

    NSMenuItem *about = [menu addItemWithTitle:@"About Current Time"
                                        action:@selector(showAbout:)
                                 keyEquivalent:@""];
    about.target = self;

    NSMenuItem *background = [[NSMenuItem alloc] initWithTitle:@"Set Window Background"
                                                        action:nil
                                                 keyEquivalent:@""];
    NSMenu *backgroundMenu = [[NSMenu alloc] initWithTitle:@"Set Window Background"];
    NSMenuItem *black = [backgroundMenu addItemWithTitle:@"Default Black"
                                                  action:@selector(resetWindowBackground:)
                                           keyEquivalent:@""];
    black.target = self;
    NSMenuItem *choose = [backgroundMenu addItemWithTitle:@"Choose Color…"
                                                   action:@selector(chooseWindowBackgroundColor:)
                                            keyEquivalent:@""];
    choose.target = self;
    background.submenu = backgroundMenu;
    [menu addItem:background];

    NSMenuItem *opacity = [[NSMenuItem alloc] initWithTitle:@"Set Window Opacity"
                                                     action:nil
                                              keyEquivalent:@""];
    NSMenu *opacityMenu = [[NSMenu alloc] initWithTitle:@"Set Window Opacity"];
    for (NSInteger percent = 100; percent >= 30; percent -= 10) {
        NSString *title = [NSString stringWithFormat:@"%ld%%", (long)percent];
        NSMenuItem *item = [opacityMenu addItemWithTitle:title
                                                  action:@selector(setWindowOpacityFromMenu:)
                                           keyEquivalent:@""];
        item.target = self;
        item.tag = percent;
    }
    opacity.submenu = opacityMenu;
    [menu addItem:opacity];

    NSMenuItem *dateColumn = [[NSMenuItem alloc] initWithTitle:@"Set Date Column"
                                                        action:nil
                                                 keyEquivalent:@""];
    NSMenu *dateColumnMenu = [[NSMenu alloc] initWithTitle:@"Set Date Column"];
    NSMenuItem *showDate = [dateColumnMenu addItemWithTitle:@"Show Date"
                                                     action:@selector(setDateColumnFromMenu:)
                                              keyEquivalent:@""];
    showDate.target = self;
    showDate.tag = 1;
    NSMenuItem *hideDate = [dateColumnMenu addItemWithTitle:@"Hide Date"
                                                     action:@selector(setDateColumnFromMenu:)
                                              keyEquivalent:@""];
    hideDate.target = self;
    hideDate.tag = 0;
    dateColumn.submenu = dateColumnMenu;
    [menu addItem:dateColumn];

    NSMenuItem *weekdayColumn = [[NSMenuItem alloc] initWithTitle:@"Set Weekday Column"
                                                           action:nil
                                                    keyEquivalent:@""];
    NSMenu *weekdayMenu = [[NSMenu alloc] initWithTitle:@"Set Weekday Column"];
    NSMenuItem *showWeekday = [weekdayMenu addItemWithTitle:@"Show Weekday"
                                                     action:@selector(setWeekdayFromMenu:)
                                              keyEquivalent:@""];
    showWeekday.target = self;
    showWeekday.tag = 1;
    NSMenuItem *hideWeekday = [weekdayMenu addItemWithTitle:@"Hide Weekday"
                                                     action:@selector(setWeekdayFromMenu:)
                                              keyEquivalent:@""];
    hideWeekday.target = self;
    hideWeekday.tag = 0;
    weekdayColumn.submenu = weekdayMenu;
    [menu addItem:weekdayColumn];

    NSMenuItem *seconds = [[NSMenuItem alloc] initWithTitle:@"Set Seconds"
                                                     action:nil
                                              keyEquivalent:@""];
    NSMenu *secondsMenu = [[NSMenu alloc] initWithTitle:@"Set Seconds"];
    NSMenuItem *showSeconds = [secondsMenu addItemWithTitle:@"Show Seconds"
                                                     action:@selector(setSecondsFromMenu:)
                                              keyEquivalent:@""];
    showSeconds.target = self;
    showSeconds.tag = 1;
    NSMenuItem *hideSeconds = [secondsMenu addItemWithTitle:@"Hide Seconds"
                                                     action:@selector(setSecondsFromMenu:)
                                              keyEquivalent:@""];
    hideSeconds.target = self;
    hideSeconds.tag = 0;
    seconds.submenu = secondsMenu;
    [menu addItem:seconds];

    NSMenuItem *colonBlink = [[NSMenuItem alloc] initWithTitle:@"Set Colon Blink"
                                                       action:nil
                                                keyEquivalent:@""];
    NSMenu *colonBlinkMenu = [[NSMenu alloc] initWithTitle:@"Set Colon Blink"];
    NSMenuItem *blinkOn = [colonBlinkMenu addItemWithTitle:@"Blink"
                                                    action:@selector(setColonBlinkFromMenu:)
                                             keyEquivalent:@""];
    blinkOn.target = self;
    blinkOn.tag = 1;
    NSMenuItem *blinkOff = [colonBlinkMenu addItemWithTitle:@"Steady"
                                                     action:@selector(setColonBlinkFromMenu:)
                                              keyEquivalent:@""];
    blinkOff.target = self;
    blinkOff.tag = 0;
    colonBlink.submenu = colonBlinkMenu;
    [menu addItem:colonBlink];

    NSMenuItem *fontStyle = [[NSMenuItem alloc] initWithTitle:@"Set Font Style"
                                                       action:nil
                                                keyEquivalent:@""];
    NSMenu *fontStyleMenu = [[NSMenu alloc] initWithTitle:@"Set Font Style"];
    NSArray<NSString *> *fontStyleTitles = @[@"Default", @"Helvetica Neue", @"LED",
                                             @"7-Segment", @"7-Segment Bar"];
    for (NSUInteger index = 0; index < fontStyleTitles.count; index++) {
        NSMenuItem *item = [fontStyleMenu addItemWithTitle:fontStyleTitles[index]
                                                    action:@selector(setFontStyleFromMenu:)
                                             keyEquivalent:@""];
        item.target = self;
        item.tag = (NSInteger)index;
    }
    fontStyle.submenu = fontStyleMenu;
    [menu addItem:fontStyle];

    NSMenuItem *clockFormat = [[NSMenuItem alloc] initWithTitle:@"Set Clock Format"
                                                         action:nil
                                                  keyEquivalent:@""];
    NSMenu *clockFormatMenu = [[NSMenu alloc] initWithTitle:@"Set Clock Format"];
    NSMenuItem *hour24 = [clockFormatMenu addItemWithTitle:@"24-Hour"
                                                    action:@selector(setClockFormatFromMenu:)
                                             keyEquivalent:@""];
    hour24.target = self;
    hour24.tag = 0;
    NSMenuItem *hour12 = [clockFormatMenu addItemWithTitle:@"12-Hour"
                                                    action:@selector(setClockFormatFromMenu:)
                                             keyEquivalent:@""];
    hour12.target = self;
    hour12.tag = 1;
    clockFormat.submenu = clockFormatMenu;
    [menu addItem:clockFormat];

    NSMenuItem *ampmPosition = [[NSMenuItem alloc] initWithTitle:@"Set AM/PM Position"
                                                          action:nil
                                                   keyEquivalent:@""];
    NSMenu *ampmMenu = [[NSMenu alloc] initWithTitle:@"Set AM/PM Position"];
    NSMenuItem *ampmLeft = [ampmMenu addItemWithTitle:@"Top Left"
                                               action:@selector(setAmpmPositionFromMenu:)
                                        keyEquivalent:@""];
    ampmLeft.target = self;
    ampmLeft.tag = 0;
    NSMenuItem *ampmRight = [ampmMenu addItemWithTitle:@"Top Right"
                                                action:@selector(setAmpmPositionFromMenu:)
                                         keyEquivalent:@""];
    ampmRight.target = self;
    ampmRight.tag = 1;
    ampmPosition.submenu = ampmMenu;
    [menu addItem:ampmPosition];

    NSMenuItem *backgroundFlash = [[NSMenuItem alloc] initWithTitle:@"Set Background Flash"
                                                             action:nil
                                                      keyEquivalent:@""];
    NSMenu *flashMenu = [[NSMenu alloc] initWithTitle:@"Set Background Flash"];
    NSMenuItem *enableFlash = [flashMenu addItemWithTitle:@"Enable Flash"
                                                   action:@selector(toggleFlashEnabled:)
                                            keyEquivalent:@""];
    enableFlash.target = self;
    [flashMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *flashArea = [[NSMenuItem alloc] initWithTitle:@"Set Flash Area"
                                                       action:nil
                                                keyEquivalent:@""];
    NSMenu *flashAreaMenu = [[NSMenu alloc] initWithTitle:@"Set Flash Area"];
    NSArray<NSString *> *flashAreaTitles = @[@"Window", @"Edge Glow", @"Screen Edge"];
    NSArray<NSNumber *> *flashAreaTags = @[@(CTFlashAreaWindow), @(CTFlashAreaEdgeGlow),
                                           @(CTFlashAreaScreenEdge)];
    for (NSUInteger index = 0; index < flashAreaTitles.count; index++) {
        NSMenuItem *item = [flashAreaMenu addItemWithTitle:flashAreaTitles[index]
                                                    action:@selector(toggleFlashArea:)
                                             keyEquivalent:@""];
        item.target = self;
        item.tag = flashAreaTags[index].integerValue;
    }
    flashArea.submenu = flashAreaMenu;
    [flashMenu addItem:flashArea];

    NSMenuItem *flashCount = [[NSMenuItem alloc] initWithTitle:@"Set Flash Count"
                                                        action:nil
                                                 keyEquivalent:@""];
    NSMenu *flashCountMenu = [[NSMenu alloc] initWithTitle:@"Set Flash Count"];
    for (NSInteger count = kCTMinFlashPulseCount; count <= kCTMaxFlashPulseCount; count++) {
        NSString *title = count == 1 ? @"1 Time" : [NSString stringWithFormat:@"%ld Times", (long)count];
        NSMenuItem *item = [flashCountMenu addItemWithTitle:title
                                                     action:@selector(setFlashPulseCountFromMenu:)
                                              keyEquivalent:@""];
        item.target = self;
        item.tag = count;
    }
    flashCount.submenu = flashCountMenu;
    [flashMenu addItem:flashCount];

    NSMenuItem *intervalMode = [[NSMenuItem alloc] initWithTitle:@"Set Interval"
                                                          action:nil
                                                   keyEquivalent:@""];
    NSMenu *intervalMenu = [[NSMenu alloc] initWithTitle:@"Set Interval"];
    NSMenuItem *intervalOff = [intervalMenu addItemWithTitle:@"Off"
                                                      action:@selector(setFlashIntervalFromMenu:)
                                               keyEquivalent:@""];
    intervalOff.target = self;
    intervalOff.tag = 0;
    for (NSInteger minutes = 5; minutes <= 120; minutes += 5) {
        NSMenuItem *item = [intervalMenu addItemWithTitle:[NSString stringWithFormat:@"%ld Minutes", (long)minutes]
                                                   action:@selector(setFlashIntervalFromMenu:)
                                            keyEquivalent:@""];
        item.target = self;
        item.tag = minutes;
    }
    intervalMode.submenu = intervalMenu;
    [flashMenu addItem:intervalMode];
    [flashMenu addItem:[NSMenuItem separatorItem]];

    for (NSInteger minute = 5; minute <= 60; minute += 5) {
        NSMenuItem *item = [flashMenu addItemWithTitle:[NSString stringWithFormat:@"%02ld", (long)minute]
                                                action:@selector(toggleFlashMinute:)
                                         keyEquivalent:@""];
        item.target = self;
        item.tag = minute;
    }
    [flashMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *selectAll = [flashMenu addItemWithTitle:@"Select All"
                                                 action:@selector(selectAllFlashMinutes:)
                                          keyEquivalent:@""];
    selectAll.target = self;
    NSMenuItem *clearAll = [flashMenu addItemWithTitle:@"Clear All"
                                                action:@selector(clearAllFlashMinutes:)
                                         keyEquivalent:@""];
    clearAll.target = self;
    [flashMenu addItem:[NSMenuItem separatorItem]];

    NSMenuItem *flashColor = [[NSMenuItem alloc] initWithTitle:@"Set Flash Color"
                                                        action:nil
                                                 keyEquivalent:@""];
    NSMenu *flashColorMenu = [[NSMenu alloc] initWithTitle:@"Set Flash Color"];
    NSMenuItem *defaultFlashColor = [flashColorMenu addItemWithTitle:@"Default"
                                                              action:@selector(resetFlashColor:)
                                                       keyEquivalent:@""];
    defaultFlashColor.target = self;
    NSMenuItem *chooseFlashColor = [flashColorMenu addItemWithTitle:@"Choose Color…"
                                                             action:@selector(chooseFlashColor:)
                                                      keyEquivalent:@""];
    chooseFlashColor.target = self;
    flashColor.submenu = flashColorMenu;
    [flashMenu addItem:flashColor];
    backgroundFlash.submenu = flashMenu;
    [menu addItem:backgroundFlash];

    if (@available(macOS 13.0, *)) {
        NSMenuItem *launchAtLogin = [menu addItemWithTitle:@"Launch at Login"
                                                    action:@selector(toggleLaunchAtLogin:)
                                             keyEquivalent:@""];
        launchAtLogin.target = self;
    }

    return menu;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(resetWindowBackground:)) {
        item.state = [self isWindowBackgroundDefault] ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setWindowOpacityFromMenu:)) {
        CGFloat current = self.window.alphaValue;
        item.state = fabs(current * 100.0 - item.tag) < 0.5 ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setDateColumnFromMenu:)) {
        BOOL visible = self.clockView.showsDateColumn;
        item.state = (visible == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setWeekdayFromMenu:)) {
        BOOL visible = self.clockView.showsWeekday;
        item.state = (visible == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setSecondsFromMenu:)) {
        BOOL visible = self.clockView.showsSeconds;
        item.state = (visible == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setColonBlinkFromMenu:)) {
        BOOL blink = self.clockView.colonBlink;
        item.state = (blink == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
        // 显示秒时冒号一直存在，闪烁开关无效。
        item.enabled = !self.clockView.showsSeconds;
    } else if (item.action == @selector(setFontStyleFromMenu:)) {
        item.state = ((NSInteger)self.clockView.fontStyle == item.tag)
                         ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setClockFormatFromMenu:)) {
        BOOL twelveHour = self.clockView.uses12HourClock;
        item.state = (twelveHour == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setAmpmPositionFromMenu:)) {
        BOOL atRight = self.clockView.ampmAtRight;
        item.state = (atRight == (item.tag != 0)) ? NSControlStateValueOn : NSControlStateValueOff;
        // 24 小时制不显示 AM / PM，位置选项无效。
        item.enabled = self.clockView.uses12HourClock;
    } else if (item.action == @selector(toggleFlashEnabled:)) {
        item.state = self.flashEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(toggleFlashMinute:)) {
        item.state = [self.flashMinutes containsObject:@(item.tag % 60)]
                         ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setFlashIntervalFromMenu:)) {
        item.state = (item.tag == self.flashIntervalMinutes) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(setFlashPulseCountFromMenu:)) {
        item.state = (item.tag == self.flashPulseCount) ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(toggleFlashArea:)) {
        item.state = ((self.flashArea & (CTFlashArea)item.tag) != 0)
                         ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(resetFlashColor:)) {
        item.state = self.clockView.flashColor == nil ? NSControlStateValueOn : NSControlStateValueOff;
    } else if (item.action == @selector(toggleLaunchAtLogin:)) {
        item.state = CTLaunchAtLoginIsEnabled() ? NSControlStateValueOn : NSControlStateValueOff;
    }
    return YES;
}

#pragma mark - 窗口背景

- (NSColor *)savedWindowBackground {
    NSArray<NSNumber *> *components = [[NSUserDefaults standardUserDefaults] arrayForKey:kCTBackgroundColorKey];
    if (components.count != 4) {
        return [NSColor blackColor];
    }
    return [NSColor colorWithSRGBRed:components[0].doubleValue
                               green:components[1].doubleValue
                                blue:components[2].doubleValue
                               alpha:components[3].doubleValue];
}

- (void)applyWindowBackground:(NSColor *)color persist:(BOOL)persist {
    NSColor *srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: [NSColor blackColor];
    srgb = [srgb colorWithAlphaComponent:1.0];

    self.clockView.backgroundColor = srgb;
    self.window.backgroundColor = srgb;
    self.window.appearance = [NSAppearance appearanceNamed:
                              [CTClockView isLightBackgroundColor:srgb] ? NSAppearanceNameAqua
                                                                        : NSAppearanceNameDarkAqua];
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults setObject:@[@(srgb.redComponent), @(srgb.greenComponent),
                              @(srgb.blueComponent), @(srgb.alphaComponent)]
                     forKey:kCTBackgroundColorKey];
    }
}

- (BOOL)isWindowBackgroundDefault {
    NSColor *color = [self.clockView.backgroundColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    return color.redComponent < 0.002 && color.greenComponent < 0.002 && color.blueComponent < 0.002;
}

- (void)resetWindowBackground:(id)sender {
    (void)sender;
    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    [panel orderOut:nil];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kCTBackgroundColorKey];
    [self applyWindowBackground:[NSColor blackColor] persist:NO];
}

- (void)chooseWindowBackgroundColor:(id)sender {
    (void)sender;
    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    panel.showsAlpha = NO;
    panel.continuous = YES;
    panel.target = nil;
    panel.action = NULL;
    panel.color = self.clockView.backgroundColor;
    panel.target = self;
    panel.action = @selector(windowBackgroundColorChanged:);
    [panel makeKeyAndOrderFront:nil];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)windowBackgroundColorChanged:(NSColorPanel *)panel {
    if (!panel.isVisible) {
        return;
    }
    [self applyWindowBackground:panel.color persist:YES];
}

#pragma mark - 窗口透明度

- (CGFloat)savedWindowOpacity {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTWindowOpacityKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return 1.0;
    }
    CGFloat opacity = [stored doubleValue];
    return MIN(1.0, MAX(kCTMinWindowOpacity, opacity));
}

- (void)applyWindowOpacity:(CGFloat)opacity persist:(BOOL)persist {
    CGFloat clamped = MIN(1.0, MAX(kCTMinWindowOpacity, opacity));
    self.window.alphaValue = clamped;
    if (self.glowWindow.isVisible) {
        self.glowWindow.alphaValue = clamped;
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (clamped >= 0.9995) {
            [defaults removeObjectForKey:kCTWindowOpacityKey];
        } else {
            [defaults setDouble:clamped forKey:kCTWindowOpacityKey];
        }
    }
}

- (void)setWindowOpacityFromMenu:(NSMenuItem *)sender {
    [self applyWindowOpacity:(CGFloat)sender.tag / 100.0 persist:YES];
}

#pragma mark - 日期列

- (BOOL)savedShowsDateColumn {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTShowsDateColumnKey];
    return [stored isKindOfClass:[NSNumber class]] ? [stored boolValue] : YES;
}

- (void)applyShowsDateColumn:(BOOL)showsDateColumn persist:(BOOL)persist {
    self.clockView.showsDateColumn = showsDateColumn;
    [self applyPreferredWindowSize];
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (showsDateColumn) {
            [defaults removeObjectForKey:kCTShowsDateColumnKey];
        } else {
            [defaults setBool:NO forKey:kCTShowsDateColumnKey];
        }
    }
}

- (void)setDateColumnFromMenu:(NSMenuItem *)sender {
    [self applyShowsDateColumn:(sender.tag != 0) persist:YES];
}

#pragma mark - 周几列

- (BOOL)savedShowsWeekday {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTShowsWeekdayKey];
    return [stored isKindOfClass:[NSNumber class]] ? [stored boolValue] : YES;
}

- (void)applyShowsWeekday:(BOOL)showsWeekday persist:(BOOL)persist {
    self.clockView.showsWeekday = showsWeekday;
    [self applyPreferredWindowSize];
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (showsWeekday) {
            [defaults removeObjectForKey:kCTShowsWeekdayKey];
        } else {
            [defaults setBool:NO forKey:kCTShowsWeekdayKey];
        }
    }
}

- (void)setWeekdayFromMenu:(NSMenuItem *)sender {
    [self applyShowsWeekday:(sender.tag != 0) persist:YES];
}

#pragma mark - 秒显示

- (BOOL)savedShowsSeconds {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTShowsSecondsKey];
    return [stored isKindOfClass:[NSNumber class]] ? [stored boolValue] : YES;
}

- (void)applyShowsSeconds:(BOOL)showsSeconds persist:(BOOL)persist {
    self.clockView.showsSeconds = showsSeconds;
    [self applyPreferredWindowSize];
    [self.clockView setNeedsDisplay:YES];

    [self.tickTimer invalidate];
    self.tickTimer = nil;
    if ((self.window.occlusionState & NSWindowOcclusionStateVisible) != 0) {
        [self scheduleNextTick];
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (showsSeconds) {
            [defaults removeObjectForKey:kCTShowsSecondsKey];
        } else {
            [defaults setBool:NO forKey:kCTShowsSecondsKey];
        }
    }
}

- (void)setSecondsFromMenu:(NSMenuItem *)sender {
    [self applyShowsSeconds:(sender.tag != 0) persist:YES];
}

#pragma mark - 冒号闪烁

- (BOOL)savedColonBlink {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTColonBlinkDisabledKey];
    return [stored isKindOfClass:[NSNumber class]] ? ![stored boolValue] : YES;
}

- (void)applyColonBlink:(BOOL)blink persist:(BOOL)persist {
    self.clockView.colonBlink = blink;
    [self.clockView setNeedsDisplay:YES];

    // 关闭闪烁后不再需要每秒刷新，重新排定时器切回每分钟对齐。
    [self.tickTimer invalidate];
    self.tickTimer = nil;
    if ((self.window.occlusionState & NSWindowOcclusionStateVisible) != 0) {
        [self scheduleNextTick];
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (blink) {
            [defaults removeObjectForKey:kCTColonBlinkDisabledKey];
        } else {
            [defaults setBool:YES forKey:kCTColonBlinkDisabledKey];
        }
    }
}

- (void)setColonBlinkFromMenu:(NSMenuItem *)sender {
    [self applyColonBlink:(sender.tag != 0) persist:YES];
}

#pragma mark - 文字字型

- (CTClockFontStyle)savedFontStyle {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFontStyleKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return CTClockFontStyleTerminal;
    }
    NSInteger value = [stored integerValue];
    if (value < CTClockFontStyleTerminal || value > CTClockFontStyleSevenSegmentBar) {
        return CTClockFontStyleTerminal;
    }
    return (CTClockFontStyle)value;
}

- (void)applyFontStyle:(CTClockFontStyle)fontStyle persist:(BOOL)persist {
    self.clockView.fontStyle = fontStyle;
    [self applyPreferredWindowSize];
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (fontStyle == CTClockFontStyleTerminal) {
            [defaults removeObjectForKey:kCTFontStyleKey];
        } else {
            [defaults setInteger:fontStyle forKey:kCTFontStyleKey];
        }
    }
}

- (void)setFontStyleFromMenu:(NSMenuItem *)sender {
    [self applyFontStyle:(CTClockFontStyle)sender.tag persist:YES];
}

#pragma mark - 12 小时制

- (BOOL)savedUses12HourClock {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTUses12HourClockKey];
    return [stored isKindOfClass:[NSNumber class]] ? [stored boolValue] : NO;
}

- (void)applyUses12HourClock:(BOOL)uses12HourClock persist:(BOOL)persist {
    self.clockView.uses12HourClock = uses12HourClock;
    [self applyPreferredWindowSize];
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (uses12HourClock) {
            [defaults setBool:YES forKey:kCTUses12HourClockKey];
        } else {
            [defaults removeObjectForKey:kCTUses12HourClockKey];
        }
    }
}

- (void)setClockFormatFromMenu:(NSMenuItem *)sender {
    [self applyUses12HourClock:(sender.tag != 0) persist:YES];
}

- (BOOL)savedAmpmAtRight {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTAmpmAtRightKey];
    return [stored isKindOfClass:[NSNumber class]] ? [stored boolValue] : NO;
}

- (void)applyAmpmAtRight:(BOOL)ampmAtRight persist:(BOOL)persist {
    self.clockView.ampmAtRight = ampmAtRight;
    [self.clockView setNeedsDisplay:YES];

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (ampmAtRight) {
            [defaults setBool:YES forKey:kCTAmpmAtRightKey];
        } else {
            [defaults removeObjectForKey:kCTAmpmAtRightKey];
        }
    }
}

- (void)setAmpmPositionFromMenu:(NSMenuItem *)sender {
    [self applyAmpmAtRight:(sender.tag != 0) persist:YES];
}

#pragma mark - 背景闪烁提醒

- (BOOL)savedFlashEnabled {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFlashDisabledKey];
    return [stored isKindOfClass:[NSNumber class]] ? ![stored boolValue] : YES;
}

- (NSMutableSet<NSNumber *> *)savedFlashMinutes {
    NSMutableSet<NSNumber *> *minutes = [NSMutableSet set];
    id stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kCTFlashMinutesKey];
    if ([stored isKindOfClass:[NSArray class]]) {
        for (id value in stored) {
            if (![value isKindOfClass:[NSNumber class]]) {
                continue;
            }
            NSInteger minute = [value integerValue] % 60;
            if (minute >= 0 && minute % 5 == 0) {
                [minutes addObject:@(minute)];
            }
        }
        return minutes;
    }

    for (size_t i = 0; i < sizeof(kCTDefaultFlashMinutes) / sizeof(kCTDefaultFlashMinutes[0]); i++) {
        [minutes addObject:@(kCTDefaultFlashMinutes[i])];
    }
    return minutes;
}

- (void)persistFlashMinutes {
    NSMutableSet<NSNumber *> *defaults = [NSMutableSet set];
    for (size_t i = 0; i < sizeof(kCTDefaultFlashMinutes) / sizeof(kCTDefaultFlashMinutes[0]); i++) {
        [defaults addObject:@(kCTDefaultFlashMinutes[i])];
    }

    NSUserDefaults *userDefaults = [NSUserDefaults standardUserDefaults];
    if ([self.flashMinutes isEqualToSet:defaults]) {
        [userDefaults removeObjectForKey:kCTFlashMinutesKey];
    } else {
        [userDefaults setObject:[self.flashMinutes.allObjects sortedArrayUsingSelector:@selector(compare:)]
                         forKey:kCTFlashMinutesKey];
    }
}

- (void)applyFlashEnabled:(BOOL)enabled persist:(BOOL)persist {
    self.flashEnabled = enabled;

    if (enabled) {
        [self rescheduleIntervalTimer];
    } else {
        [self.intervalTimer invalidate];
        self.intervalTimer = nil;
        [self stopFlashSequence];
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (enabled) {
            [defaults removeObjectForKey:kCTFlashDisabledKey];
        } else {
            [defaults setBool:YES forKey:kCTFlashDisabledKey];
        }
    }
}

- (void)toggleFlashEnabled:(NSMenuItem *)sender {
    (void)sender;
    [self applyFlashEnabled:!self.flashEnabled persist:YES];
}

- (void)applyFlashMinute:(NSInteger)minute enabled:(BOOL)enabled persist:(BOOL)persist {
    minute %= 60;
    if (enabled) {
        // 具体时刻与间隔模式互斥：任一刻度生效即关掉间隔。
        [self applyFlashInterval:0 persist:persist];
        [self.flashMinutes addObject:@(minute)];
    } else {
        [self.flashMinutes removeObject:@(minute)];
    }

    if (persist) {
        [self persistFlashMinutes];
    }
}

- (void)toggleFlashMinute:(NSMenuItem *)sender {
    NSNumber *minute = @(sender.tag % 60);
    [self applyFlashMinute:minute.integerValue
                   enabled:![self.flashMinutes containsObject:minute]
                    persist:YES];
}

- (void)selectAllFlashMinutes:(NSMenuItem *)sender {
    (void)sender;
    [self applyFlashInterval:0 persist:YES];
    [self.flashMinutes removeAllObjects];
    for (NSInteger minute = 5; minute <= 60; minute += 5) {
        [self.flashMinutes addObject:@(minute % 60)];
    }
    [self persistFlashMinutes];
}

- (void)clearAllFlashMinutes:(NSMenuItem *)sender {
    (void)sender;
    [self.flashMinutes removeAllObjects];
    [self persistFlashMinutes];
}

- (NSInteger)savedFlashPulseCount {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFlashPulseCountKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return kCTDefaultFlashPulseCount;
    }
    return MIN(kCTMaxFlashPulseCount, MAX(kCTMinFlashPulseCount, [stored integerValue]));
}

- (void)applyFlashPulseCount:(NSInteger)count persist:(BOOL)persist {
    self.flashPulseCount = MIN(kCTMaxFlashPulseCount, MAX(kCTMinFlashPulseCount, count));

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (self.flashPulseCount == kCTDefaultFlashPulseCount) {
            [defaults removeObjectForKey:kCTFlashPulseCountKey];
        } else {
            [defaults setInteger:self.flashPulseCount forKey:kCTFlashPulseCountKey];
        }
    }
}

- (void)setFlashPulseCountFromMenu:(NSMenuItem *)sender {
    [self applyFlashPulseCount:sender.tag persist:YES];
}

- (CTFlashArea)savedFlashArea {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFlashAreaKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return CTFlashAreaDefault;
    }
    return (CTFlashArea)([stored unsignedIntegerValue] & CTFlashAreaAll);
}

- (void)applyFlashArea:(CTFlashArea)area persist:(BOOL)persist {
    self.flashArea = area & CTFlashAreaAll;

    // 正在闪烁时立即按新范围切换效果。
    if (self.flashTimer != nil) {
        [self applyFlashFrameState];
    } else {
        [self hideGlowWindow];
        [self hideScreenGlow];
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (self.flashArea == CTFlashAreaDefault) {
            [defaults removeObjectForKey:kCTFlashAreaKey];
        } else {
            [defaults setInteger:(NSInteger)self.flashArea forKey:kCTFlashAreaKey];
        }
    }
}

- (void)toggleFlashArea:(NSMenuItem *)sender {
    [self applyFlashArea:(self.flashArea ^ (CTFlashArea)sender.tag) persist:YES];
}

- (BOOL)flashAreaShowsWindow {
    return (self.flashArea & CTFlashAreaWindow) != 0;
}

- (BOOL)flashAreaShowsGlow {
    return (self.flashArea & CTFlashAreaEdgeGlow) != 0;
}

- (BOOL)flashAreaShowsScreenGlow {
    return (self.flashArea & CTFlashAreaScreenEdge) != 0;
}

- (NSInteger)savedFlashInterval {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFlashIntervalKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return 0;
    }
    NSInteger minutes = [stored integerValue];
    if (minutes < 5 || minutes > 120) {
        return 0;
    }
    return (minutes / 5) * 5;
}

- (NSDate *)savedFlashIntervalStart {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:kCTFlashIntervalStartKey];
    if (![stored isKindOfClass:[NSNumber class]]) {
        return nil;
    }
    NSTimeInterval seconds = [stored doubleValue];
    return seconds > 0 ? [NSDate dateWithTimeIntervalSince1970:seconds] : nil;
}

- (void)applyFlashInterval:(NSInteger)minutes persist:(BOOL)persist {
    if (minutes > 0) {
        minutes = MIN(120, MAX(5, (minutes / 5) * 5));
        self.flashIntervalMinutes = minutes;
        // 间隔从设置这一刻起算。
        self.flashIntervalStart = [NSDate date];
        [self.flashMinutes removeAllObjects];
        [self rescheduleIntervalTimer];
    } else {
        self.flashIntervalMinutes = 0;
        self.flashIntervalStart = nil;
        [self.intervalTimer invalidate];
        self.intervalTimer = nil;
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (minutes > 0) {
            [defaults setInteger:minutes forKey:kCTFlashIntervalKey];
            [defaults setDouble:self.flashIntervalStart.timeIntervalSince1970
                         forKey:kCTFlashIntervalStartKey];
            [self persistFlashMinutes];
        } else {
            [defaults removeObjectForKey:kCTFlashIntervalKey];
            [defaults removeObjectForKey:kCTFlashIntervalStartKey];
        }
    }
}

- (void)setFlashIntervalFromMenu:(NSMenuItem *)sender {
    [self applyFlashInterval:sender.tag persist:YES];
}

- (void)rescheduleIntervalTimer {
    [self.intervalTimer invalidate];
    self.intervalTimer = nil;

    if (!self.flashEnabled || self.flashIntervalMinutes <= 0) {
        return;
    }
    if (self.flashIntervalStart == nil) {
        self.flashIntervalStart = [NSDate date];
    }

    NSTimeInterval interval = (NSTimeInterval)self.flashIntervalMinutes * 60.0;
    NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate:self.flashIntervalStart];
    NSTimeInterval delay;
    if (elapsed < 0.0) {
        delay = -elapsed;
    } else {
        delay = interval - fmod(elapsed, interval);
        // 距边界太近（含定时器略早触发）时顺延一整轮，避免连续两次闪烁。
        if (delay < 0.5) {
            delay += interval;
        }
    }

    NSTimer *timer = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:delay]
                                              interval:0
                                                target:self
                                              selector:@selector(handleIntervalTimer:)
                                              userInfo:nil
                                               repeats:NO];
    timer.tolerance = 0.05;
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    self.intervalTimer = timer;
}

- (void)handleIntervalTimer:(NSTimer *)timer {
    (void)timer;
    self.intervalTimer = nil;
    if (self.flashIntervalMinutes <= 0 || !self.flashEnabled) {
        return;
    }
    if ((self.window.occlusionState & NSWindowOcclusionStateVisible) != 0) {
        [self startFlashSequence];
    }
    [self rescheduleIntervalTimer];
}

- (NSColor *)savedFlashColor {
    NSArray<NSNumber *> *components = [[NSUserDefaults standardUserDefaults] arrayForKey:kCTFlashColorKey];
    if (components.count != 4) {
        return nil;
    }
    return [NSColor colorWithSRGBRed:components[0].doubleValue
                               green:components[1].doubleValue
                                blue:components[2].doubleValue
                               alpha:1.0];
}

- (void)applyFlashColor:(NSColor *)color persist:(BOOL)persist {
    NSColor *srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (srgb != nil) {
        srgb = [srgb colorWithAlphaComponent:1.0];
    }
    self.clockView.flashColor = srgb;
    if (self.glowView != nil) {
        self.glowView.glowColor = srgb ?: [CTClockView defaultFlashColor];
    }
    if (self.screenGlow != nil) {
        self.screenGlow.glowColor = srgb ?: [CTClockView defaultFlashColor];
    }

    if (persist) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if (srgb == nil) {
            [defaults removeObjectForKey:kCTFlashColorKey];
        } else {
            [defaults setObject:@[@(srgb.redComponent), @(srgb.greenComponent),
                                  @(srgb.blueComponent), @(srgb.alphaComponent)]
                         forKey:kCTFlashColorKey];
        }
    }
}

- (void)resetFlashColor:(id)sender {
    (void)sender;
    [[NSColorPanel sharedColorPanel] orderOut:nil];
    [self applyFlashColor:nil persist:YES];
}

- (void)chooseFlashColor:(id)sender {
    (void)sender;
    NSColorPanel *panel = [NSColorPanel sharedColorPanel];
    panel.showsAlpha = NO;
    panel.continuous = YES;
    panel.target = nil;
    panel.action = NULL;
    panel.color = self.clockView.flashColor ?: [CTClockView defaultFlashColor];
    panel.target = self;
    panel.action = @selector(flashColorChanged:);
    [panel makeKeyAndOrderFront:nil];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)flashColorChanged:(NSColorPanel *)panel {
    if (!panel.isVisible) {
        return;
    }
    [self applyFlashColor:panel.color persist:YES];
}

- (void)maybeStartFlashForDate:(NSDate *)date {
    if (!self.flashEnabled || self.flashIntervalMinutes > 0 ||
        self.flashMinutes.count == 0 || self.flashTimer != nil) {
        return;
    }
    if (self.lastFlashDate != nil && [date timeIntervalSinceDate:self.lastFlashDate] < 60.0) {
        return;
    }
    NSDateComponents *components = [[NSCalendar currentCalendar]
        components:(NSCalendarUnitMinute | NSCalendarUnitSecond) fromDate:date];
    // 只认整分那一刻，窗口重新可见时错过的刻度不补闪。
    if (components.second > 2 || ![self.flashMinutes containsObject:@(components.minute)]) {
        return;
    }
    self.lastFlashDate = date;
    [self startFlashSequence];
}

- (void)startFlashSequence {
    [self.flashTimer invalidate];
    self.flashTogglesRemaining = self.flashPulseCount * 2 - 1;
    self.flashFrameOn = YES;
    [self applyFlashFrameState];
    [self scheduleFlashTimerAfter:kCTFlashPulseDuration];
}

- (void)applyFlashFrameState {
    self.clockView.flashing = self.flashFrameOn && [self flashAreaShowsWindow];
    if (self.flashFrameOn && [self flashAreaShowsGlow]) {
        [self showGlowWindow];
    } else {
        [self hideGlowWindow];
    }
    if (self.flashFrameOn && [self flashAreaShowsScreenGlow]) {
        [self showScreenGlow];
    } else {
        [self hideScreenGlow];
    }
}

- (void)scheduleFlashTimerAfter:(NSTimeInterval)interval {
    NSTimer *timer = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:interval]
                                              interval:0
                                                target:self
                                              selector:@selector(handleFlashTimer:)
                                              userInfo:nil
                                               repeats:NO];
    timer.tolerance = 0.01;
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    self.flashTimer = timer;
}

- (void)handleFlashTimer:(NSTimer *)timer {
    (void)timer;
    self.flashTimer = nil;
    if (self.flashTogglesRemaining <= 0) {
        [self stopFlashSequence];
        return;
    }
    self.flashTogglesRemaining--;
    self.flashFrameOn = !self.flashFrameOn;
    [self applyFlashFrameState];
    [self scheduleFlashTimerAfter:kCTFlashPulseDuration];
}

- (void)stopFlashSequence {
    [self.flashTimer invalidate];
    self.flashTimer = nil;
    self.flashTogglesRemaining = 0;
    self.flashFrameOn = NO;
    [self applyFlashFrameState];
}

#pragma mark - 窗口外沿光晕

- (void)buildGlowWindowIfNeeded {
    if (self.glowWindow != nil) {
        return;
    }

    CTGlowWindow *window = [[CTGlowWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10)
                                                           styleMask:NSWindowStyleMaskBorderless
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];
    window.opaque = NO;
    window.backgroundColor = [NSColor clearColor];
    window.hasShadow = NO;
    window.ignoresMouseEvents = YES;
    window.level = NSFloatingWindowLevel;
    window.animationBehavior = NSWindowAnimationBehaviorNone;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenNone |
                                NSWindowCollectionBehaviorIgnoresCycle;
    window.hidesOnDeactivate = NO;
    window.releasedWhenClosed = NO;

    CTGlowView *view = [[CTGlowView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [view setNeedsDisplay:YES];
    window.contentView = view;

    self.glowWindow = window;
    self.glowView = view;
}

- (void)updateGlowWindowFrame {
    if (self.window == nil || self.glowWindow == nil) {
        return;
    }
    CGFloat margin = [CTGlowView glowMargin];
    NSRect frame = NSIntegralRect(NSInsetRect(self.window.frame, -margin, -margin));
    if (!NSEqualRects(frame, self.glowWindow.frame)) {
        [self.glowWindow setFrame:frame display:NO];
    }

    self.glowView.glowColor = self.clockView.flashColor ?: [CTClockView defaultFlashColor];
    self.glowWindow.alphaValue = self.window.alphaValue;
}

- (void)showGlowWindow {
    [self buildGlowWindowIfNeeded];
    [self updateGlowWindowFrame];
    [self.glowWindow orderFrontRegardless];
}

- (void)hideGlowWindow {
    if (self.glowWindow != nil && self.glowWindow.isVisible) {
        [self.glowWindow orderOut:nil];
    }
}

- (void)showScreenGlow {
    if (self.screenGlow == nil) {
        self.screenGlow = [[CTScreenGlow alloc] init];
    }
    self.screenGlow.glowColor = self.clockView.flashColor ?: [CTClockView defaultFlashColor];
    [self.screenGlow showOnScreen:self.window.screen ?: [NSScreen mainScreen]];
}

- (void)hideScreenGlow {
    [self.screenGlow hide];
}

- (void)windowGeometryChanged:(NSNotification *)notification {
    (void)notification;
    if (self.glowWindow.isVisible) {
        [self updateGlowWindowFrame];
    }
    [self.screenGlow updateForScreen:self.window.screen ?: [NSScreen mainScreen]];
}

- (void)mainWindowWillClose:(NSNotification *)notification {
    (void)notification;
    [self saveWindowOrigin];
    [self stopFlashSequence];
}

#pragma mark - 窗口位置记忆

- (void)saveWindowOrigin {
    if (self.window == nil) {
        return;
    }
    NSRect frame = self.window.frame;
    [[NSUserDefaults standardUserDefaults] setObject:@[@(frame.origin.x), @(frame.origin.y)]
                                              forKey:kCTWindowOriginKey];
}

/// 恢复上次退出时的窗口位置；显示器布局变化导致越界时收回到最近的屏幕。
- (BOOL)restoreWindowOrigin {
    if (self.window == nil) {
        return NO;
    }
    NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kCTWindowOriginKey];
    if (stored.count != 2 ||
        !CTIsNumericValue(stored[0]) ||
        !CTIsNumericValue(stored[1])) {
        return NO;
    }
    NSRect frame = self.window.frame;
    frame.origin = NSMakePoint([stored[0] doubleValue], [stored[1] doubleValue]);
    frame = CTClampWindowFrame(frame, CTScreenForWindowFrame(frame));
    [self.window setFrameOrigin:frame.origin];
    return YES;
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    [self saveWindowOrigin];
}

#pragma mark - 开机自启

- (void)toggleLaunchAtLogin:(NSMenuItem *)sender {
    (void)sender;
    if (@available(macOS 13.0, *)) {
        BOOL enable = !CTLaunchAtLoginIsEnabled();
        NSError *error = nil;
        if (!CTLaunchAtLoginSetEnabled(enable, &error)) {
            NSAlert *alert = [[NSAlert alloc] init];
            alert.alertStyle = NSAlertStyleWarning;
            alert.messageText = @"Unable to Update Launch at Login";
            alert.informativeText = error.localizedDescription ?: @"The login item could not be changed.";
            [alert runModal];
            return;
        }

        if (enable && SMAppService.mainAppService.status == SMAppServiceStatusRequiresApproval) {
            NSURL *url = [NSURL URLWithString:
                          @"x-apple.systempreferences:com.apple.LoginItems-Settings.extension"];
            if (url != nil) {
                [[NSWorkspace sharedWorkspace] openURL:url];
            }
        }
    }
}

- (void)showAbout:(id)sender {
    (void)sender;
    if (self.aboutWindow == nil) {
        CTAboutWindow *window = [[CTAboutWindow alloc] initWithContentRect:NSMakeRect(0, 0, kAboutWidth, kAboutHeight)
                                                                styleMask:(NSWindowStyleMaskTitled |
                                                                           NSWindowStyleMaskClosable)
                                                                  backing:NSBackingStoreBuffered
                                                                    defer:NO];
        window.title = @"About Current Time";
        window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        window.backgroundColor = [NSColor blackColor];
        window.titlebarAppearsTransparent = YES;
        window.movableByWindowBackground = YES;
        window.tabbingMode = NSWindowTabbingModeDisallowed;
        window.releasedWhenClosed = NO;
        window.level = NSFloatingWindowLevel;
        window.hidesOnDeactivate = NO;
        window.contentView = [[CTAboutView alloc] initWithFrame:NSMakeRect(0, 0, kAboutWidth, kAboutHeight)];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(aboutWindowWillClose:)
                                                     name:NSWindowWillCloseNotification
                                                   object:window];
        self.aboutWindow = window;
    }

    [self.aboutWindow center];
    [self.aboutWindow makeKeyAndOrderFront:nil];
    [self.aboutWindow makeFirstResponder:self.aboutWindow.contentView];
    if (@available(macOS 14.0, *)) {
        [NSApp activate];
    } else {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

/// About 窗口关闭后释放，避免窗口、视图与图标解码结果常驻内存。
- (void)aboutWindowWillClose:(NSNotification *)notification {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSWindowWillCloseNotification
                                                  object:notification.object];
    if (notification.object == self.aboutWindow) {
        self.aboutWindow = nil;
    }
}

- (void)reloadConfig:(id)sender {
    (void)sender;
    [self reloadZonesForce:YES];
    [self.clockView setNeedsDisplay:YES];
}

#pragma mark - 时区配置

- (void)reloadZonesForce:(BOOL)force {
    if (self.configPath.length == 0) {
        return;
    }

    NSDate *modified = [[NSFileManager defaultManager] attributesOfItemAtPath:self.configPath
                                                                        error:NULL].fileModificationDate;
    NSTimeInterval mtime = modified.timeIntervalSince1970;
    if (!force && mtime == self.configMTime) {
        return;
    }
    self.configMTime = mtime;

    NSArray<CTZone *> *zones = [CTZone zonesFromFile:self.configPath];
    if (zones.count == 0) {
        zones = [CTZone defaultZones];
    }
    self.clockView.zones = zones;
    [self applyPreferredWindowSize];
}

#pragma mark - 每秒对齐刷新

- (void)scheduleNextTick {
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    // 显示秒、或隐藏秒但冒号闪烁时都需要每秒刷新；两者都没有时回到每分钟对齐以省电。
    BOOL needsSecondTick = self.clockView.showsSeconds || self.clockView.colonBlink;
    NSTimeInterval step = needsSecondTick ? 1.0 : 60.0;
    NSTimeInterval fireAt = floor(now / step) * step + step + 0.02;
    NSTimer *timer = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceReferenceDate:fireAt]
                                              interval:0
                                                target:self
                                              selector:@selector(handleTick:)
                                              userInfo:nil
                                               repeats:NO];
    timer.tolerance = 0.02;
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    self.tickTimer = timer;
}

- (void)handleTick:(NSTimer *)timer {
    (void)timer;
    self.tickTimer = nil;
    if ((self.window.occlusionState & NSWindowOcclusionStateVisible) == 0) {
        return;
    }
    [self reloadZonesForce:NO];
    [self maybeStartFlashForDate:[NSDate date]];
    [self.clockView refreshForSecondTick];
    [self scheduleNextTick];
}

- (void)windowOcclusionChanged:(NSNotification *)notification {
    NSWindow *window = notification.object;
    if ((window.occlusionState & NSWindowOcclusionStateVisible) != 0) {
        if (self.tickTimer == nil) {
            [self.clockView setNeedsDisplay:YES];
            [self scheduleNextTick];
        }
    } else {
        [self.tickTimer invalidate];
        self.tickTimer = nil;
        [self stopFlashSequence];
    }
}

#pragma mark - 离屏渲染（用于自检 / 截图）

- (CTClockView *)configuredClockViewForRendering {
    CTClockView *view = [[CTClockView alloc] initWithFrame:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)];
    view.showsDateColumn = [self savedShowsDateColumn];
    view.showsWeekday = [self savedShowsWeekday];
    view.showsSeconds = [self savedShowsSeconds];
    view.colonBlink = [self savedColonBlink];
    view.uses12HourClock = [self savedUses12HourClock];
    view.ampmAtRight = [self savedAmpmAtRight];
    view.fontStyle = [self savedFontStyle];
    view.flashing = self.renderFlashing;
    view.flashColor = [self savedFlashColor];

    self.clockView = view;
    self.configPath = CTResolveConfigPath();
    [self reloadZonesForce:YES];

    NSSize size = [view preferredContentSize];
    view.frame = NSMakeRect(0, 0, size.width, size.height);
    return view;
}

- (BOOL)renderToFile:(NSString *)path {
    CTClockView *view = [self configuredClockViewForRendering];
    return CTRenderViewToPNG(view, path);
}

- (BOOL)renderGlowToFile:(NSString *)path {
    CTClockView *clockView = [self configuredClockViewForRendering];
    CGFloat margin = [CTGlowView glowMargin];
    NSRect frame = NSMakeRect(0, 0, clockView.frame.size.width + margin * 2.0,
                              clockView.frame.size.height + margin * 2.0);
    CTGlowView *glowView = [[CTGlowView alloc] initWithFrame:frame];
    glowView.glowColor = [self savedFlashColor] ?: [CTClockView defaultFlashColor];
    return CTRenderViewToPNG(glowView, path);
}

- (BOOL)renderScreenGlowToFile:(NSString *)path {
    CTGlowView *view = [[CTGlowView alloc] initWithFrame:
                        NSMakeRect(0, 0, 480, [CTGlowView screenGlowDepth])];
    view.style = CTGlowStyleScreenEdge;
    view.screenEdge = CTGlowEdgeTop;
    view.glowColor = [self savedFlashColor] ?: [CTClockView defaultFlashColor];
    return CTRenderViewToPNG(view, path);
}

- (BOOL)renderAboutToFile:(NSString *)path {
    CTAboutView *view = [[CTAboutView alloc] initWithFrame:NSMakeRect(0, 0, kAboutWidth, kAboutHeight)];
    return CTRenderViewToPNG(view, path);
}

@end

int main(int argc, const char *argv[]) {
    NSString *renderPath = nil;
    NSString *renderAboutPath = nil;
    NSString *renderGlowPath = nil;
    NSString *renderScreenGlowPath = nil;
    BOOL renderFlashing = NO;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--render") == 0 && i + 1 < argc) {
            renderPath = [NSString stringWithUTF8String:argv[++i]];
        } else if (strcmp(argv[i], "--render-about") == 0 && i + 1 < argc) {
            renderAboutPath = [NSString stringWithUTF8String:argv[++i]];
        } else if (strcmp(argv[i], "--render-glow") == 0 && i + 1 < argc) {
            renderGlowPath = [NSString stringWithUTF8String:argv[++i]];
        } else if (strcmp(argv[i], "--render-screen-glow") == 0 && i + 1 < argc) {
            renderScreenGlowPath = [NSString stringWithUTF8String:argv[++i]];
        } else if (strcmp(argv[i], "--render-flash") == 0) {
            renderFlashing = YES;
        }
    }

    @autoreleasepool {
        [NSApplication sharedApplication];

        CTAppDelegate *delegate = [[CTAppDelegate alloc] init];
        delegate.renderFlashing = renderFlashing;
        NSApp.delegate = delegate;

        if (renderPath != nil || renderAboutPath != nil || renderGlowPath != nil ||
            renderScreenGlowPath != nil) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
            BOOL ok = YES;
            if (renderPath != nil) {
                ok = [delegate renderToFile:renderPath] && ok;
                fprintf(ok ? stdout : stderr, "render %s: %s\n",
                        renderPath.UTF8String, ok ? "ok" : "failed");
            }
            if (renderGlowPath != nil) {
                ok = [delegate renderGlowToFile:renderGlowPath] && ok;
                fprintf(ok ? stdout : stderr, "render %s: %s\n",
                        renderGlowPath.UTF8String, ok ? "ok" : "failed");
            }
            if (renderScreenGlowPath != nil) {
                ok = [delegate renderScreenGlowToFile:renderScreenGlowPath] && ok;
                fprintf(ok ? stdout : stderr, "render %s: %s\n",
                        renderScreenGlowPath.UTF8String, ok ? "ok" : "failed");
            }
            if (renderAboutPath != nil) {
                ok = [delegate renderAboutToFile:renderAboutPath] && ok;
                fprintf(ok ? stdout : stderr, "render %s: %s\n",
                        renderAboutPath.UTF8String, ok ? "ok" : "failed");
            }
            return ok ? 0 : 1;
        }

        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSApp run];
    }
    return 0;
}
