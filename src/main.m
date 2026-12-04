#import <Cocoa/Cocoa.h>
#import <math.h>
#import <stdlib.h>

#import "CTAboutView.h"
#import "CTBuildInfo.h"
#import "CTClockView.h"
#import "CTZones.h"

static const CGFloat kWindowWidth = 440.0;
static const CGFloat kWindowHeight = 216.0;
static const CGFloat kAboutWidth = 420.0;
static const CGFloat kAboutHeight = 300.0;

/// 关于窗口：Esc 关闭。
@interface CTAboutWindow : NSWindow
@end

@implementation CTAboutWindow

- (void)cancelOperation:(id)sender {
    (void)sender;
    [self performClose:nil];
}

@end

static BOOL CTRenderViewToPNG(NSView *view, NSString *path) {
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png writeToFile:path atomically:YES];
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

@interface CTAppDelegate : NSObject <NSApplicationDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) CTClockView *clockView;
@property (nonatomic, strong) NSWindow *aboutWindow;
@property (nonatomic, strong) NSTimer *tickTimer;
@property (nonatomic, copy) NSString *configPath;
@property (nonatomic) NSTimeInterval configMTime;
- (BOOL)renderToFile:(NSString *)path;
- (BOOL)renderAboutToFile:(NSString *)path;
@end

@implementation CTAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    [self buildMainMenu];
    [self buildWindow];
    self.configPath = CTResolveConfigPath();
    [self reloadZonesForce:YES];
    [self.window center];
    [self scheduleNextTick];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    (void)sender;
    return YES;
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    (void)notification;
    [self reloadZonesForce:NO];
    [self.clockView setNeedsDisplay:YES];
}

#pragma mark - 界面

- (void)buildWindow {
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable;
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)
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
    window.level = NSFloatingWindowLevel;
    window.hidesOnDeactivate = NO;

    CTClockView *view = [[CTClockView alloc] initWithFrame:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    window.contentView = view;
    [window makeKeyAndOrderFront:nil];

    self.window = window;
    self.clockView = view;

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
    NSTimeInterval fireAt = floor(now) + 1.02;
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
    [self reloadZonesForce:NO];
    [self.clockView setNeedsDisplay:YES];
    [self scheduleNextTick];
}

#pragma mark - 离屏渲染（用于自检 / 截图）

- (BOOL)renderToFile:(NSString *)path {
    self.clockView = [[CTClockView alloc] initWithFrame:NSMakeRect(0, 0, kWindowWidth, kWindowHeight)];
    self.configPath = CTResolveConfigPath();
    [self reloadZonesForce:YES];

    NSSize size = [self.clockView preferredContentSize];
    self.clockView.frame = NSMakeRect(0, 0, size.width, size.height);
    return CTRenderViewToPNG(self.clockView, path);
}

- (BOOL)renderAboutToFile:(NSString *)path {
    CTAboutView *view = [[CTAboutView alloc] initWithFrame:NSMakeRect(0, 0, kAboutWidth, kAboutHeight)];
    return CTRenderViewToPNG(view, path);
}

@end

int main(int argc, const char *argv[]) {
    NSString *renderPath = nil;
    NSString *renderAboutPath = nil;
    for (int i = 1; i < argc; i++) {
        if (strcmp(argv[i], "--render") == 0 && i + 1 < argc) {
            renderPath = [NSString stringWithUTF8String:argv[++i]];
        } else if (strcmp(argv[i], "--render-about") == 0 && i + 1 < argc) {
            renderAboutPath = [NSString stringWithUTF8String:argv[++i]];
        }
    }

    @autoreleasepool {
        [NSApplication sharedApplication];

        CTAppDelegate *delegate = [[CTAppDelegate alloc] init];
        NSApp.delegate = delegate;

        if (renderPath != nil || renderAboutPath != nil) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
            BOOL ok = YES;
            if (renderPath != nil) {
                ok = [delegate renderToFile:renderPath] && ok;
                fprintf(ok ? stdout : stderr, "render %s: %s\n",
                        renderPath.UTF8String, ok ? "ok" : "failed");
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
