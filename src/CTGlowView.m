#import "CTGlowView.h"

#import <math.h>

static const CGFloat kCTGlowMargin = 24.0;
static const CGFloat kCTGlowCornerRadius = 12.0;
static const CGFloat kCTGlowRingStep = 2.0;
static const NSInteger kCTGlowRingCount = 12;

static NSColor *CTGlowDefaultColor(void) {
    return [NSColor colorWithSRGBRed:0.30 green:0.45 blue:0.20 alpha:1.0];
}

@implementation CTGlowView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _glowColor = CTGlowDefaultColor();
    }
    return self;
}

+ (CGFloat)glowMargin {
    return kCTGlowMargin;
}

- (BOOL)isOpaque {
    return NO;
}

- (void)setGlowColor:(NSColor *)glowColor {
    _glowColor = [glowColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: CTGlowDefaultColor();
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect plate = NSInsetRect(self.bounds, kCTGlowMargin, kCTGlowMargin);
    if (NSWidth(plate) <= 0.0 || NSHeight(plate) <= 0.0) {
        return;
    }

    NSColor *color = self.glowColor ?: CTGlowDefaultColor();

    // 由外向内叠画半透明描边：紧贴窗口最亮，越往外越淡。
    for (NSInteger ring = kCTGlowRingCount; ring >= 1; ring--) {
        CGFloat progress = (CGFloat)ring / (CGFloat)kCTGlowRingCount;
        CGFloat alpha = 0.62 * pow(1.0 - progress, 1.8);
        CGFloat expand = kCTGlowRingStep * (CGFloat)ring;
        NSRect ringRect = NSInsetRect(plate, -expand, -expand);
        NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:ringRect
                                                            xRadius:kCTGlowCornerRadius + expand
                                                            yRadius:kCTGlowCornerRadius + expand];
        path.lineWidth = kCTGlowRingStep * 1.4;
        [[color colorWithAlphaComponent:alpha] setStroke];
        [path stroke];
    }

    // 紧贴窗口轮廓的亮边，给光晕一个清晰的核心。
    NSRect rimRect = NSInsetRect(plate, 0.5, 0.5);
    NSBezierPath *rim = [NSBezierPath bezierPathWithRoundedRect:rimRect
                                                        xRadius:kCTGlowCornerRadius
                                                        yRadius:kCTGlowCornerRadius];
    rim.lineWidth = 1.6;
    [[color colorWithAlphaComponent:0.95] setStroke];
    [rim stroke];
}

@end
