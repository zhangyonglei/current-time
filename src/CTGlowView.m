#import "CTGlowView.h"

#import <math.h>

static const CGFloat kCTGlowMargin = 10.0;
static const CGFloat kCTGlowCornerRadius = 12.0;
static const CGFloat kCTGlowRingStep = 1.25;
static const NSInteger kCTGlowRingCount = 8;
static const CGFloat kCTScreenGlowDepth = 44.0;

static NSColor *CTGlowDefaultColor(void) {
    return [NSColor colorWithSRGBRed:0.30 green:0.45 blue:0.20 alpha:1.0];
}

@implementation CTGlowView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _glowColor = CTGlowDefaultColor();
        _style = CTGlowStyleWindowEdge;
        _screenEdge = CTGlowEdgeTop;
    }
    return self;
}

+ (CGFloat)glowMargin {
    return kCTGlowMargin;
}

+ (CGFloat)screenGlowDepth {
    return kCTScreenGlowDepth;
}

- (BOOL)isOpaque {
    return NO;
}

- (void)setGlowColor:(NSColor *)glowColor {
    NSColor *srgb = [glowColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: CTGlowDefaultColor();
    if ([_glowColor isEqual:srgb]) {
        return;
    }
    _glowColor = srgb;
    [self setNeedsDisplay:YES];
}

- (void)setStyle:(CTGlowStyle)style {
    if (_style == style) {
        return;
    }
    _style = style;
    [self setNeedsDisplay:YES];
}

- (void)setScreenEdge:(CTGlowEdge)screenEdge {
    if (_screenEdge == screenEdge) {
        return;
    }
    _screenEdge = screenEdge;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    if (self.style == CTGlowStyleScreenEdge) {
        [self drawScreenGlow];
    } else {
        [self drawWindowEdgeGlow];
    }
}

/// 窗口外沿：由外向内叠画半透明描边，并在窗口轮廓内侧再压一圈，让光晕紧贴窗口边缘。
- (void)drawWindowEdgeGlow {
    NSRect plate = NSInsetRect(self.bounds, kCTGlowMargin, kCTGlowMargin);
    if (NSWidth(plate) <= 0.0 || NSHeight(plate) <= 0.0) {
        return;
    }

    NSColor *color = self.glowColor ?: CTGlowDefaultColor();

    for (NSInteger ring = kCTGlowRingCount; ring >= 1; ring--) {
        CGFloat progress = (CGFloat)ring / (CGFloat)kCTGlowRingCount;
        CGFloat alpha = 0.70 * pow(1.0 - progress, 1.6);
        CGFloat expand = kCTGlowRingStep * (CGFloat)ring;
        NSRect ringRect = NSInsetRect(plate, -expand, -expand);
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:ringRect
                                                            xRadius:kCTGlowCornerRadius + expand
                                                            yRadius:kCTGlowCornerRadius + expand];
        path.lineWidth = kCTGlowRingStep * 1.6;
        [[color colorWithAlphaComponent:alpha] setStroke];
        [path stroke];
    }

    NSRect bleedRect = NSInsetRect(plate, 2.0, 2.0);
    NSBezierPath *bleed = [NSBezierPath bezierPathWithRoundedRect:bleedRect
                                                            xRadius:kCTGlowCornerRadius
                                                            yRadius:kCTGlowCornerRadius];
    bleed.lineWidth = 4.0;
    [[color colorWithAlphaComponent:0.35] setStroke];
    [bleed stroke];

    NSRect rimRect = NSInsetRect(plate, 0.6, 0.6);
    NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:rimRect
                                                        xRadius:kCTGlowCornerRadius
                                                        yRadius:kCTGlowCornerRadius];
    rim.lineWidth = 2.2;
    [[color colorWithAlphaComponent:0.98] setStroke];
    [rim stroke];
}

/// 屏幕边缘：沿条带由屏幕外侧向屏幕内部渐隐。
- (void)drawScreenGlow {
    NSRect bounds = self.bounds;
    if (NSWidth(bounds) <= 0.0 || NSHeight(bounds) <= 0.0) {
        return;
    }

    NSColor *color = self.glowColor ?: CTGlowDefaultColor();
    NSGradient *gradient = [[NSGradient alloc] initWithColors:@[
        [color colorWithAlphaComponent:0.78],
        [color colorWithAlphaComponent:0.28],
        [color colorWithAlphaComponent:0.0],
    ]
                                                 atLocations:(const CGFloat[]){0.0, 0.40, 1.0}
                                                  colorSpace:[NSColorSpace sRGBColorSpace]];
    if (gradient == nil) {
        return;
    }

    NSPoint from = NSZeroPoint;
    NSPoint to = NSZeroPoint;
    switch (self.screenEdge) {
        case CTGlowEdgeTop:
            from = NSMakePoint(NSMidX(bounds), NSMaxY(bounds));
            to = NSMakePoint(NSMidX(bounds), NSMinY(bounds));
            break;
        case CTGlowEdgeBottom:
            from = NSMakePoint(NSMidX(bounds), NSMinY(bounds));
            to = NSMakePoint(NSMidX(bounds), NSMaxY(bounds));
            break;
        case CTGlowEdgeLeft:
            from = NSMakePoint(NSMinX(bounds), NSMidY(bounds));
            to = NSMakePoint(NSMaxX(bounds), NSMidY(bounds));
            break;
        case CTGlowEdgeRight:
            from = NSMakePoint(NSMaxX(bounds), NSMidY(bounds));
            to = NSMakePoint(NSMinX(bounds), NSMidY(bounds));
            break;
    }
    [gradient drawFromPoint:from toPoint:to options:0];
}

@end

#pragma mark - 屏幕四边光晕

/// 边条窗口：透明、无阴影、不接收鼠标事件、不能成为主/键窗口。
@interface CTScreenGlowWindow : NSWindow
@end

@implementation CTScreenGlowWindow

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeMainWindow {
    return NO;
}

@end

@implementation CTScreenGlow {
    NSArray<CTGlowView *> *_views;
    NSArray<NSWindow *> *_windows;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _glowColor = CTGlowDefaultColor();
    }
    return self;
}

- (void)setGlowColor:(NSColor *)glowColor {
    _glowColor = [glowColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: CTGlowDefaultColor();
    for (CTGlowView *view in _views) {
        view.glowColor = _glowColor;
    }
}

- (void)buildIfNeeded {
    if (_windows != nil) {
        return;
    }

    NSMutableArray<CTGlowView *> *views = [NSMutableArray arrayWithCapacity:4];
    NSMutableArray<NSWindow *> *windows = [NSMutableArray arrayWithCapacity:4];
    for (NSInteger edge = 0; edge < 4; edge++) {
        CTScreenGlowWindow *window = [[CTScreenGlowWindow alloc]
            initWithContentRect:NSMakeRect(0, 0, 10, 10)
                      styleMask:NSWindowStyleMaskBorderless
                        backing:NSBackingStoreBuffered
                          defer:NO];
        window.opaque = NO;
        window.backgroundColor = [NSColor clearColor];
        window.hasShadow = NO;
        window.ignoresMouseEvents = YES;
        // 略高于菜单栏（24），让屏幕顶边的光晕也能完整出现。
        window.level = NSStatusWindowLevel;
        window.animationBehavior = NSWindowAnimationBehaviorNone;
        window.collectionBehavior = NSWindowCollectionBehaviorFullScreenNone |
                                    NSWindowCollectionBehaviorIgnoresCycle;
        window.hidesOnDeactivate = NO;
        window.releasedWhenClosed = NO;

        CTGlowView *view = [[CTGlowView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        view.style = CTGlowStyleScreenEdge;
        view.screenEdge = (CTGlowEdge)edge;
        view.glowColor = self.glowColor;
        // 新建视图先标脏一次；之后只在颜色或尺寸变化时重绘。
        [view setNeedsDisplay:YES];
        window.contentView = view;

        [windows addObject:window];
        [views addObject:view];
    }

    _windows = windows;
    _views = views;
}

- (void)applyFramesForScreen:(nullable NSScreen *)screen {
    if (_windows.count == 0) {
        return;
    }
    NSScreen *target = screen ?: [NSScreen mainScreen];
    if (target == nil) {
        return;
    }

    NSRect frame = target.frame;
    CGFloat depth = MIN(kCTScreenGlowDepth, MIN(NSWidth(frame), NSHeight(frame)) / 2.0);
    NSRect edges[4] = {
        NSMakeRect(NSMinX(frame), NSMaxY(frame) - depth, NSWidth(frame), depth),
        NSMakeRect(NSMinX(frame), NSMinY(frame), NSWidth(frame), depth),
        NSMakeRect(NSMinX(frame), NSMinY(frame), depth, NSHeight(frame)),
        NSMakeRect(NSMaxX(frame) - depth, NSMinY(frame), depth, NSHeight(frame)),
    };
    for (NSUInteger index = 0; index < _windows.count; index++) {
        NSRect integral = NSIntegralRect(edges[index]);
        if (!NSEqualRects(integral, _windows[index].frame)) {
            [_windows[index] setFrame:integral display:NO];
        }
    }
}

- (void)showOnScreen:(nullable NSScreen *)screen {
    [self buildIfNeeded];
    [self applyFramesForScreen:screen];
    for (NSWindow *window in _windows) {
        [window orderFrontRegardless];
    }
}

- (void)updateForScreen:(nullable NSScreen *)screen {
    if (_windows.count == 0) {
        return;
    }
    BOOL visible = NO;
    for (NSWindow *window in _windows) {
        if (window.isVisible) {
            visible = YES;
            break;
        }
    }
    if (visible) {
        [self applyFramesForScreen:screen];
    }
}

- (void)hide {
    for (NSWindow *window in _windows) {
        if (window.isVisible) {
            [window orderOut:nil];
        }
    }
}

@end
