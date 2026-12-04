#import "CTClockView.h"
#import "CTZones.h"

// 配色：纯黑底 + 荧光黄绿主色 + 琥珀色强调
static const CGFloat kCTPadX = 24.0;
static const CGFloat kCTPadY = 18.0;
static const CGFloat kCTHeaderHeight = 22.0;
static const CGFloat kCTHeaderGap = 10.0;
static const CGFloat kCTRowHeight = 30.0;
static const CGFloat kCTBottomInset = 8.0;
static const CGFloat kCTDateOffset = 36.0;
static const CGFloat kCTDateGap = 26.0;
static const CGFloat kCTLabelGap = 18.0;
static const CGFloat kCTTimeFontSize = 24.0;
static const CGFloat kCTDateFontSize = 14.0;
static const CGFloat kCTLabelFontSize = 15.5;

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

static void CTDrawCenteredAtY(NSAttributedString *text, CGFloat x, CGFloat centerY) {
    [text drawAtPoint:NSMakePoint(x, centerY - text.size.height / 2.0)];
}

static void CTFillRect(NSRect rect, NSColor *color) {
    [color setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}

static void CTDrawRightAligned(NSAttributedString *text, CGFloat rightX, CGFloat centerY) {
    CTDrawCenteredAtY(text, rightX - text.size.width, centerY);
}

static NSDateFormatter *CTFormatter(NSString *format) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = format;
    return formatter;
}

@implementation CTClockView {
    NSDateFormatter *_dateFormatter;
    NSDateFormatter *_timeFormatter;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _dateFormatter = CTFormatter(@"yyyy-MM-dd");
        _timeFormatter = CTFormatter(@"HH:mm:ss");
    }
    return self;
}

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect bounds = self.bounds;

    CTFillRect(bounds, [NSColor blackColor]);

    [self drawScanlinesInRect:bounds];

    NSDate *now = [NSDate date];
    NSRect content = NSInsetRect(bounds, kCTPadX, kCTPadY);

    NSColor *timeColor = CTColor(0.84, 1.00, 0.25, 1.0);
    NSColor *dateColor = CTColor(0.40, 0.66, 0.34, 1.0);
    NSColor *labelColor = CTColor(1.00, 0.70, 0.16, 1.0);
    NSColor *dimColor = CTColor(0.34, 0.52, 0.32, 1.0);
    NSColor *lineColor = CTColor(0.32, 0.62, 0.30, 0.32);

    // 右上状态行
    CGFloat headerCenterY = NSMaxY(content) - 7.0;
    BOOL blinkOn = ((NSInteger)now.timeIntervalSince1970 % 2) == 0;

    NSAttributedString *matrix = CTText(@":: TIMEZONE MATRIX",
                                       @"Menlo-Bold", 10.5, dimColor, 2.0, nil);
    CTDrawCenteredAtY(matrix, NSMinX(content) + 12.0, headerCenterY);

    NSAttributedString *sync = CTText(@"SYNC 1s", @"Menlo-Regular", 10.0, dimColor, 1.4, nil);
    CTDrawRightAligned(sync, NSMaxX(content), headerCenterY);
    NSAttributedString *live = CTText(@"LIVE", @"Menlo-Bold", 10.0, labelColor, 1.6, nil);
    CTDrawRightAligned(live, NSMaxX(content) - sync.size.width - 14.0, headerCenterY);
    CGFloat liveLeft = NSMaxX(content) - sync.size.width - 14.0 - live.size.width;
    CTFillRect(NSMakeRect(liveLeft - 11.0, headerCenterY - 2.5, 5.0, 5.0),
               [labelColor colorWithAlphaComponent:blinkOn ? 0.95 : 0.25]);

    // 顶部与底部分隔线
    CGFloat hairlineY = NSMaxY(content) - kCTHeaderHeight;
    CTFillRect(NSMakeRect(NSMinX(content), hairlineY, content.size.width, 1.0), lineColor);

    // 时区行
    NSArray<CTZone *> *zones = self.zones ?: @[];
    CGFloat rowsTop = hairlineY - kCTHeaderGap;
    CGFloat rowsBottom = NSMinY(content) + kCTBottomInset;
    CGFloat rowHeight = zones.count > 0 ? (rowsTop - rowsBottom) / zones.count : 0.0;

    NSShadow *glow = [[NSShadow alloc] init];
    glow.shadowColor = CTColor(0.84, 1.00, 0.25, 0.45);
    glow.shadowBlurRadius = 7.0;
    glow.shadowOffset = NSMakeSize(0.0, 0.0);

    for (NSUInteger i = 0; i < zones.count; i++) {
        CTZone *zone = zones[i];
        NSTimeZone *timeZone = zone.timeZone;
        _dateFormatter.timeZone = timeZone;
        _timeFormatter.timeZone = timeZone;

        CGFloat centerY = rowsTop - rowHeight * ((CGFloat)i + 0.5);

        NSString *index = [NSString stringWithFormat:@"%02lu", (unsigned long)(i + 1)];
        CTDrawCenteredAtY(CTText(index, @"Menlo-Regular", 9.5, dimColor, 0.0, nil),
                          NSMinX(content), centerY);

        CGFloat dateX = NSMinX(content) + kCTDateOffset;
        NSAttributedString *date = CTText([_dateFormatter stringFromDate:now],
                                         @"Menlo-Regular", kCTDateFontSize, dateColor, 0.6, nil);
        CTDrawCenteredAtY(date, dateX, centerY);

        CGFloat timeX = dateX + date.size.width + kCTDateGap;
        NSAttributedString *time = CTText([_timeFormatter stringFromDate:now],
                                         @"Menlo-Bold", kCTTimeFontSize, timeColor, 1.0, glow);
        CTDrawCenteredAtY(time, timeX, centerY);

        NSAttributedString *label = CTText(zone.label, @"Menlo-Bold", kCTLabelFontSize, labelColor, 2.0, nil);
        CTDrawCenteredAtY(label, timeX + time.size.width + kCTLabelGap, centerY);
    }

    if (zones.count == 0) {
        NSAttributedString *empty = CTText(@"NO ZONES CONFIGURED",
                                          @"Menlo-Bold", 14.0, labelColor, 2.0, nil);
        CTDrawCenteredAtY(empty, NSMinX(content),
                          rowsTop - (rowsTop - rowsBottom) / 2.0);
    }

    // 四角取景框
    [self drawCornerBracketsInRect:content color:CTColor(0.32, 0.62, 0.30, 0.5)];
}

- (NSSize)preferredContentSize {
    NSDate *now = [NSDate date];
    NSArray<CTZone *> *zones = self.zones ?: @[];

    NSAttributedString *matrix = CTText(@":: TIMEZONE MATRIX",
                                       @"Menlo-Bold", 10.5, [NSColor blackColor], 2.0, nil);
    NSAttributedString *live = CTText(@"LIVE", @"Menlo-Bold", 10.0, [NSColor blackColor], 1.6, nil);
    NSAttributedString *sync = CTText(@"SYNC 1s", @"Menlo-Regular", 10.0, [NSColor blackColor], 1.4, nil);
    CGFloat headerWidth = 12.0 + matrix.size.width + 20.0 + 11.0 + live.size.width + 14.0 + sync.size.width;

    _dateFormatter.timeZone = [NSTimeZone localTimeZone];
    CGFloat dateWidth = CTText([_dateFormatter stringFromDate:now],
                               @"Menlo-Regular", kCTDateFontSize, [NSColor blackColor], 0.6, nil).size.width;
    CGFloat timeWidth = CTText(@"00:00:00", @"Menlo-Bold", kCTTimeFontSize,
                               [NSColor blackColor], 1.0, nil).size.width;

    CGFloat maxLabelWidth = 0.0;
    for (CTZone *zone in zones) {
        CGFloat width = CTText(zone.label, @"Menlo-Bold", kCTLabelFontSize,
                               [NSColor blackColor], 2.0, nil).size.width;
        maxLabelWidth = MAX(maxLabelWidth, width);
    }
    if (zones.count == 0) {
        NSAttributedString *empty = CTText(@"NO ZONES CONFIGURED", @"Menlo-Bold", 14.0,
                                           [NSColor blackColor], 2.0, nil);
        maxLabelWidth = MAX(maxLabelWidth, empty.size.width);
    }

    CGFloat rowWidth = kCTDateOffset + dateWidth + kCTDateGap + timeWidth + kCTLabelGap + maxLabelWidth;
    CGFloat width = ceil(2.0 * kCTPadX + MAX(headerWidth, rowWidth));

    NSUInteger rows = MAX((NSUInteger)1, zones.count);
    CGFloat height = ceil(2.0 * kCTPadY + kCTHeaderHeight + kCTHeaderGap +
                          rows * kCTRowHeight + kCTBottomInset);
    return NSMakeSize(width, height);
}

- (void)drawScanlinesInRect:(NSRect)rect {
    [[NSColor colorWithWhite:1.0 alpha:0.022] setFill];
    for (CGFloat y = NSMinY(rect); y < NSMaxY(rect); y += 3.0) {
        NSRectFillUsingOperation(NSMakeRect(NSMinX(rect), y, rect.size.width, 1.0),
                                 NSCompositingOperationSourceOver);
    }
}

- (void)drawCornerBracketsInRect:(NSRect)rect color:(NSColor *)color {
    const CGFloat len = 14.0;
    const CGFloat thickness = 1.0;

    // 左下 / 右下 / 左上 / 右上
    CTFillRect(NSMakeRect(NSMinX(rect), NSMinY(rect), len, thickness), color);
    CTFillRect(NSMakeRect(NSMinX(rect), NSMinY(rect), thickness, len), color);
    CTFillRect(NSMakeRect(NSMaxX(rect) - len, NSMinY(rect), len, thickness), color);
    CTFillRect(NSMakeRect(NSMaxX(rect) - thickness, NSMinY(rect), thickness, len), color);
    CTFillRect(NSMakeRect(NSMinX(rect), NSMaxY(rect) - thickness, len, thickness), color);
    CTFillRect(NSMakeRect(NSMinX(rect), NSMaxY(rect) - len, thickness, len), color);
    CTFillRect(NSMakeRect(NSMaxX(rect) - len, NSMaxY(rect) - thickness, len, thickness), color);
    CTFillRect(NSMakeRect(NSMaxX(rect) - thickness, NSMaxY(rect) - len, thickness, len), color);
}

@end
