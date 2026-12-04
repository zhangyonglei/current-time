#import "CTAboutView.h"

#import "CTBuildInfo.h"

static NSColor *CTColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}

static NSAttributedString *CTText(NSString *text,
                                  NSString *fontName,
                                  CGFloat size,
                                  NSColor *color,
                                  CGFloat kern,
                                  NSShadow *shadow) {
    NSFont *font = [NSFont fontWithName:fontName size:size];
    if (font == nil) {
        font = [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
    }
    NSMutableDictionary<NSAttributedStringKey, id> *attrs = [NSMutableDictionary dictionaryWithCapacity:4];
    attrs[NSFontAttributeName] = font;
    attrs[NSForegroundColorAttributeName] = color;
    if (kern != 0) {
        attrs[NSKernAttributeName] = @(kern);
    }
    if (shadow != nil) {
        attrs[NSShadowAttributeName] = shadow;
    }
    return [[NSAttributedString alloc] initWithString:text attributes:attrs];
}

static void CTDrawCenteredX(NSAttributedString *text, CGFloat centerX, CGFloat baselineCenterY) {
    [text drawAtPoint:NSMakePoint(centerX - text.size.width / 2.0,
                                  baselineCenterY - text.size.height / 2.0)];
}

static void CTFillRect(NSRect rect, NSColor *color) {
    [color setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}

static NSImage *CTBundleIcon(void) {
    NSImage *image = [NSImage imageNamed:@"AppIcon"];
    if (image == nil) {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"AppIcon" ofType:@"icns"];
        if (path != nil) {
            image = [[NSImage alloc] initWithContentsOfFile:path];
        }
    }
    return image;
}

@implementation CTAboutView

- (BOOL)isOpaque {
    return YES;
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (void)cancelOperation:(id)sender {
    (void)sender;
    [self.window performClose:nil];
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect bounds = self.bounds;

    CTFillRect(bounds, [NSColor blackColor]);

    for (CGFloat y = NSMinY(bounds); y < NSMaxY(bounds); y += 3.0) {
        CTFillRect(NSMakeRect(NSMinX(bounds), y, bounds.size.width, 1.0),
                   [NSColor colorWithWhite:1.0 alpha:0.022]);
    }

    NSColor *lime = CTColor(0.84, 1.00, 0.25, 1.0);
    NSColor *amber = CTColor(1.00, 0.70, 0.16, 1.0);
    NSColor *dim = CTColor(0.38, 0.56, 0.36, 1.0);
    NSColor *lineColor = CTColor(0.32, 0.62, 0.30, 0.32);

    NSRect content = NSInsetRect(bounds, 24.0, 18.0);
    CGFloat centerX = NSMidX(bounds);

    // 图标（复用 AppIcon.icns，带霓虹投影）
    NSImage *icon = CTBundleIcon();
    CGFloat iconSize = 88.0;
    CGFloat iconY = NSMaxY(content) - iconSize;
    if (icon != nil) {
        NSShadow *iconGlow = [[NSShadow alloc] init];
        iconGlow.shadowColor = CTColor(0.84, 1.00, 0.25, 0.35);
        iconGlow.shadowBlurRadius = 16.0;
        iconGlow.shadowOffset = NSMakeSize(0.0, 0.0);
        [NSGraphicsContext saveGraphicsState];
        [iconGlow set];
        [icon drawInRect:NSMakeRect(centerX - iconSize / 2.0, iconY, iconSize, iconSize)
                fromRect:NSZeroRect
               operation:NSCompositingOperationSourceOver
                fraction:1.0];
        [NSGraphicsContext restoreGraphicsState];
    }

    NSShadow *titleGlow = [[NSShadow alloc] init];
    titleGlow.shadowColor = CTColor(0.84, 1.00, 0.25, 0.45);
    titleGlow.shadowBlurRadius = 8.0;
    titleGlow.shadowOffset = NSMakeSize(0.0, 0.0);

    CTDrawCenteredX(CTText(@"CURRENT TIME", @"Menlo-Bold", 15.0, lime, 3.2, titleGlow),
                    centerX, iconY - 22.0);
    CTDrawCenteredX(CTText(@"TIMEZONE MONITOR", @"Menlo-Regular", 8.0, dim, 2.6, nil),
                    centerX, iconY - 40.0);
    CTDrawCenteredX(CTText([@"v" stringByAppendingString:CT_VERSION], @"Menlo-Bold", 12.0, amber, 1.2, nil),
                    centerX, iconY - 62.0);
    CTDrawCenteredX(CTText([@"BUILD " stringByAppendingString:CT_BUILD_TIME],
                           @"Menlo-Regular", 9.5, dim, 0.8, nil),
                    centerX, iconY - 80.0);

    CTFillRect(NSMakeRect(NSMinX(content), iconY - 100.0, content.size.width, 1.0), lineColor);

    CTDrawCenteredX(CTText([NSString stringWithFormat:@"作者 %@", CT_AUTHOR],
                           @"Menlo-Regular", 10.5, dim, 0.6, nil),
                    centerX, iconY - 120.0);
    CTDrawCenteredX(CTText(CT_COPYRIGHT, @"Menlo-Regular", 9.5, dim, 0.6, nil),
                    centerX, iconY - 140.0);

    CTDrawCenteredX(CTText(@"ESC / ⌘W TO CLOSE", @"Menlo-Regular", 7.5, CTColor(0.30, 0.45, 0.28, 1.0), 1.8, nil),
                    centerX, NSMinY(content) + 6.0);

    // 四角取景框
    const CGFloat len = 12.0;
    NSColor *bracketColor = CTColor(0.32, 0.62, 0.30, 0.5);
    CTFillRect(NSMakeRect(NSMinX(content), NSMinY(content), len, 1.0), bracketColor);
    CTFillRect(NSMakeRect(NSMinX(content), NSMinY(content), 1.0, len), bracketColor);
    CTFillRect(NSMakeRect(NSMaxX(content) - len, NSMinY(content), len, 1.0), bracketColor);
    CTFillRect(NSMakeRect(NSMaxX(content) - 1.0, NSMinY(content), 1.0, len), bracketColor);
    CTFillRect(NSMakeRect(NSMinX(content), NSMaxY(content) - 1.0, len, 1.0), bracketColor);
    CTFillRect(NSMakeRect(NSMinX(content), NSMaxY(content) - len, 1.0, len), bracketColor);
    CTFillRect(NSMakeRect(NSMaxX(content) - len, NSMaxY(content) - 1.0, len, 1.0), bracketColor);
    CTFillRect(NSMakeRect(NSMaxX(content) - 1.0, NSMaxY(content) - len, 1.0, len), bracketColor);
}

@end
