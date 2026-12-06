#import "CTClockView.h"
#import "CTZones.h"

// 配色：纯黑底 + 荧光黄绿主色 + 琥珀色强调
static const CGFloat kCTPadX = 18.0;
static const CGFloat kCTPadY = 14.0;
static const CGFloat kCTHeaderHeight = 20.0;
static const CGFloat kCTHeaderGap = 7.0;
static const CGFloat kCTRowHeight = 27.0;
static const CGFloat kCTBottomInset = 6.0;
static const CGFloat kCTDateOffset = 28.0;
static const CGFloat kCTDateGap = 16.0;
static const CGFloat kCTWeekdayGap = 10.0;
static const CGFloat kCTLabelGap = 14.0;
static const CGFloat kCTTimeFontSize = 22.0;
static const CGFloat kCTDateFontSize = 12.5;
static const CGFloat kCTLabelFontSize = 14.0;
static const CGFloat kCTAmpmFontSize = 8.5;
static const CGFloat kCTAmpmGap = 3.5;

static NSColor *CTColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}

static CGFloat CTLinearComponent(CGFloat component) {
    return component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4);
}

static CGFloat CTRelativeLuminance(NSColor *color) {
    NSColor *srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (srgb == nil) {
        return 0.0;
    }
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 0.0;
    [srgb getRed:&r green:&g blue:&b alpha:&a];
    return 0.2126 * CTLinearComponent(r) +
           0.7152 * CTLinearComponent(g) +
           0.0722 * CTLinearComponent(b);
}

static CGFloat CTContrastRatio(CGFloat luminance1, CGFloat luminance2) {
    CGFloat brighter = MAX(luminance1, luminance2);
    CGFloat darker = MIN(luminance1, luminance2);
    return (brighter + 0.05) / (darker + 0.05);
}

/// 保持色相，向黑或白逐步靠拢，直到与背景达到目标对比度。
static NSColor *CTReadableColor(NSColor *color, CGFloat backgroundLuminance, CGFloat targetContrast) {
    NSColor *srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (srgb == nil) {
        return color;
    }
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    [srgb getRed:&r green:&g blue:&b alpha:&a];
    if (CTContrastRatio(CTRelativeLuminance(srgb), backgroundLuminance) >= targetContrast) {
        return srgb;
    }

    BOOL darken = backgroundLuminance > 0.179;
    for (int step = 1; step <= 20; step++) {
        CGFloat t = (CGFloat)step / 20.0;
        CGFloat nr = darken ? r * (1.0 - t) : r + (1.0 - r) * t;
        CGFloat ng = darken ? g * (1.0 - t) : g + (1.0 - g) * t;
        CGFloat nb = darken ? b * (1.0 - t) : b + (1.0 - b) * t;
        NSColor *candidate = CTColor(nr, ng, nb, a);
        if (CTContrastRatio(CTRelativeLuminance(candidate), backgroundLuminance) >= targetContrast) {
            return candidate;
        }
    }
    return darken ? [NSColor blackColor] : [NSColor whiteColor];
}

/// 默认闪烁背景：柔和的暗绿，比纯黑/荧光绿反相更不刺眼；文字沿用同一套自适应对比度。
static NSColor *CTDefaultFlashBackgroundColor(void) {
    return CTColor(0.30, 0.45, 0.20, 1.0);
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
    NSDateFormatter *_weekdayFormatter;
    NSDateFormatter *_ampmFormatter;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _dateFormatter = CTFormatter(@"yyyy-MM-dd");
        _timeFormatter = CTFormatter(@"HH:mm:ss");
        _weekdayFormatter = CTFormatter(@"EEE");
        _ampmFormatter = CTFormatter(@"a");
        _backgroundColor = [NSColor blackColor];
        _showsDateColumn = YES;
        _showsWeekday = YES;
        _showsSeconds = YES;
        _uses12HourClock = NO;
        _ampmAtRight = NO;
        _flashing = NO;
        _flashColor = nil;
    }
    return self;
}

- (void)setShowsDateColumn:(BOOL)showsDateColumn {
    if (_showsDateColumn == showsDateColumn) {
        return;
    }
    _showsDateColumn = showsDateColumn;
    [self setNeedsDisplay:YES];
}

- (void)setShowsWeekday:(BOOL)showsWeekday {
    if (_showsWeekday == showsWeekday) {
        return;
    }
    _showsWeekday = showsWeekday;
    [self setNeedsDisplay:YES];
}

- (void)setShowsSeconds:(BOOL)showsSeconds {
    if (_showsSeconds == showsSeconds) {
        return;
    }
    _showsSeconds = showsSeconds;
    _timeFormatter.dateFormat = [self timeFormatString];
    [self setNeedsDisplay:YES];
}

- (void)setUses12HourClock:(BOOL)uses12HourClock {
    if (_uses12HourClock == uses12HourClock) {
        return;
    }
    _uses12HourClock = uses12HourClock;
    _timeFormatter.dateFormat = [self timeFormatString];
    [self setNeedsDisplay:YES];
}

- (void)setAmpmAtRight:(BOOL)ampmAtRight {
    if (_ampmAtRight == ampmAtRight) {
        return;
    }
    _ampmAtRight = ampmAtRight;
    [self setNeedsDisplay:YES];
}

- (void)setFlashing:(BOOL)flashing {
    if (_flashing == flashing) {
        return;
    }
    _flashing = flashing;
    [self setNeedsDisplay:YES];
}

- (void)setFlashColor:(NSColor *)flashColor {
    _flashColor = [flashColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    [self setNeedsDisplay:YES];
}

- (NSString *)timeFormatString {
    if (self.uses12HourClock) {
        return self.showsSeconds ? @"hh:mm:ss" : @"hh:mm";
    }
    return self.showsSeconds ? @"HH:mm:ss" : @"HH:mm";
}

- (BOOL)isOpaque {
    return YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    (void)dirtyRect;
    NSRect bounds = self.bounds;

    NSColor *background = self.backgroundColor ?: [NSColor blackColor];
    if (self.flashing) {
        background = self.flashColor ?: CTDefaultFlashBackgroundColor();
    }
    CGFloat backgroundLuminance = CTRelativeLuminance(background);
    CTFillRect(bounds, background);

    [self drawScanlinesInRect:bounds backgroundLuminance:backgroundLuminance];

    NSDate *now = [NSDate date];
    NSRect content = NSInsetRect(bounds, kCTPadX, kCTPadY);

    NSColor *timeColor = CTReadableColor(CTColor(0.84, 1.00, 0.25, 1.0), backgroundLuminance, 4.5);
    NSColor *dateColor = CTReadableColor(CTColor(0.40, 0.66, 0.34, 1.0), backgroundLuminance, 4.5);
    NSColor *labelColor = CTReadableColor(CTColor(1.00, 0.70, 0.16, 1.0), backgroundLuminance, 4.5);
    NSColor *dimColor = CTReadableColor(CTColor(0.34, 0.52, 0.32, 1.0), backgroundLuminance, 3.5);
    NSColor *lineBase = CTReadableColor(CTColor(0.32, 0.62, 0.30, 1.0), backgroundLuminance, 3.0);
    NSColor *lineColor = [lineBase colorWithAlphaComponent:0.40];

    // 右上状态行
    CGFloat headerCenterY = NSMaxY(content) - 7.0;
    // 隐藏秒时按分钟刷新，LIVE 圆点常亮；显示秒时按秒闪烁。
    BOOL blinkOn = !self.showsSeconds || ((NSInteger)now.timeIntervalSince1970 % 2) == 0;

    NSString *matrixText = self.showsDateColumn ? @":: TIMEZONE MATRIX" : @"::";
    NSAttributedString *matrix = CTText(matrixText, @"Menlo-Bold", 10.5, dimColor, 2.0, nil);
    CTDrawCenteredAtY(matrix, NSMinX(content) + 12.0, headerCenterY);

    NSString *syncText = self.showsSeconds ? @"SYNC 1s" : @"SYNC 60s";
    NSAttributedString *sync = CTText(syncText, @"Menlo-Regular", 10.0, dimColor, 1.4, nil);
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

    NSShadow *glow = nil;
    if (backgroundLuminance < 0.3) {
        glow = [[NSShadow alloc] init];
        glow.shadowColor = [timeColor colorWithAlphaComponent:0.45];
        glow.shadowBlurRadius = 6.0;
        glow.shadowOffset = NSMakeSize(0.0, 0.0);
    }

    for (NSUInteger i = 0; i < zones.count; i++) {
        CTZone *zone = zones[i];
        NSTimeZone *timeZone = zone.timeZone;
        _dateFormatter.timeZone = timeZone;
        _timeFormatter.timeZone = timeZone;
        _weekdayFormatter.timeZone = timeZone;
        _ampmFormatter.timeZone = timeZone;

        CGFloat centerY = rowsTop - rowHeight * ((CGFloat)i + 0.5);

        NSString *index = [NSString stringWithFormat:@"%02lu", (unsigned long)(i + 1)];
        CTDrawCenteredAtY(CTText(index, @"Menlo-Regular", 9.0, dimColor, 0.0, nil),
                          NSMinX(content), centerY);

        CGFloat dateX = NSMinX(content) + kCTDateOffset;
        CGFloat timeX = dateX;
        if (self.showsDateColumn) {
            NSAttributedString *date = CTText([_dateFormatter stringFromDate:now],
                                             @"Menlo-Regular", kCTDateFontSize, dateColor, 0.6, nil);
            CTDrawCenteredAtY(date, dateX, centerY);
            timeX = dateX + date.size.width + kCTDateGap;
        }
        NSAttributedString *time = CTText([_timeFormatter stringFromDate:now],
                                         @"Menlo-Bold", kCTTimeFontSize, timeColor, 1.0, glow);
        CGFloat ampmColumn = 0.0;
        if (self.uses12HourClock) {
            ampmColumn = CTText(@"AM", @"Menlo-Bold", kCTAmpmFontSize,
                                timeColor, 0.6, nil).size.width + kCTAmpmGap;
            if (!self.ampmAtRight) {
                timeX += ampmColumn;
            }
        }
        CTDrawCenteredAtY(time, timeX, centerY);
        CGFloat cursorX = timeX + time.size.width;

        if (self.uses12HourClock) {
            NSAttributedString *ampm = CTText([_ampmFormatter stringFromDate:now],
                                             @"Menlo-Bold", kCTAmpmFontSize, dateColor, 0.6, nil);
            CGFloat ampmX = self.ampmAtRight ? cursorX + kCTAmpmGap : timeX - ampmColumn;
            // 贴在时间文字框的左上 / 右上角，像上标一样浮在大字号上方。
            CGFloat ampmY = centerY + time.size.height / 2.0 - ampm.size.height;
            [ampm drawAtPoint:NSMakePoint(ampmX, ampmY)];
            if (self.ampmAtRight) {
                cursorX += ampmColumn;
            }
        }

        if (self.showsWeekday) {
            NSAttributedString *weekday = CTText([_weekdayFormatter stringFromDate:now],
                                                @"Menlo-Regular", kCTDateFontSize, dateColor, 0.6, nil);
            cursorX += kCTWeekdayGap;
            CTDrawCenteredAtY(weekday, cursorX, centerY);
            cursorX += weekday.size.width;
        }

        NSAttributedString *label = CTText(zone.label, @"Menlo-Bold", kCTLabelFontSize, labelColor, 2.0, nil);
        CTDrawCenteredAtY(label, cursorX + kCTLabelGap, centerY);
    }

    if (zones.count == 0) {
        NSAttributedString *empty = CTText(@"NO ZONES CONFIGURED",
                                          @"Menlo-Bold", 14.0, labelColor, 2.0, nil);
        CTDrawCenteredAtY(empty, NSMinX(content),
                          rowsTop - (rowsTop - rowsBottom) / 2.0);
    }

    // 四角取景框
    [self drawCornerBracketsInRect:content color:[lineBase colorWithAlphaComponent:0.5]];
}

+ (BOOL)isLightBackgroundColor:(NSColor *)color {
    // WCAG 的黑白分界亮度：高于此值改用深色文字/浅色窗口外观。
    return CTRelativeLuminance(color) > 0.179;
}

+ (NSColor *)defaultFlashColor {
    return CTDefaultFlashBackgroundColor();
}

- (NSSize)preferredContentSize {
    NSDate *now = [NSDate date];
    NSArray<CTZone *> *zones = self.zones ?: @[];

    NSAttributedString *live = CTText(@"LIVE", @"Menlo-Bold", 10.0, [NSColor blackColor], 1.6, nil);
    NSString *syncText = self.showsSeconds ? @"SYNC 1s" : @"SYNC 60s";
    NSAttributedString *sync = CTText(syncText, @"Menlo-Regular", 10.0, [NSColor blackColor], 1.4, nil);
    NSString *matrixText = self.showsDateColumn ? @":: TIMEZONE MATRIX" : @"::";
    NSAttributedString *matrix = CTText(matrixText, @"Menlo-Bold", 10.5, [NSColor blackColor], 2.0, nil);
    CGFloat headerWidth = 12.0 + matrix.size.width + 20.0 + 11.0 + live.size.width + 14.0 + sync.size.width;

    _dateFormatter.timeZone = [NSTimeZone localTimeZone];
    CGFloat dateWidth = 0.0;
    if (self.showsDateColumn) {
        dateWidth = CTText([_dateFormatter stringFromDate:now],
                           @"Menlo-Regular", kCTDateFontSize, [NSColor blackColor], 0.6, nil).size.width;
    }
    CGFloat timeWidth = CTText(self.showsSeconds ? @"00:00:00" : @"00:00",
                               @"Menlo-Bold", kCTTimeFontSize,
                               [NSColor blackColor], 1.0, nil).size.width;
    CGFloat ampmColumn = 0.0;
    if (self.uses12HourClock) {
        ampmColumn = CTText(@"AM", @"Menlo-Bold", kCTAmpmFontSize,
                            [NSColor blackColor], 0.6, nil).size.width + kCTAmpmGap;
    }
    CGFloat weekdayWidth = 0.0;
    if (self.showsWeekday) {
        weekdayWidth = kCTWeekdayGap + CTText(@"Mon", @"Menlo-Regular", kCTDateFontSize,
                                              [NSColor blackColor], 0.6, nil).size.width;
    }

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

    CGFloat dateColumnWidth = self.showsDateColumn ? dateWidth + kCTDateGap : 0.0;
    CGFloat rowWidth = kCTDateOffset + dateColumnWidth + timeWidth + ampmColumn + weekdayWidth +
                       kCTLabelGap + maxLabelWidth;
    CGFloat width = ceil(2.0 * kCTPadX + MAX(headerWidth, rowWidth));

    NSUInteger rows = MAX((NSUInteger)1, zones.count);
    CGFloat height = ceil(2.0 * kCTPadY + kCTHeaderHeight + kCTHeaderGap +
                          rows * kCTRowHeight + kCTBottomInset);
    return NSMakeSize(width, height);
}

- (void)drawScanlinesInRect:(NSRect)rect backgroundLuminance:(CGFloat)backgroundLuminance {
    BOOL light = backgroundLuminance > 0.179;
    [[NSColor colorWithWhite:(light ? 0.0 : 1.0) alpha:(light ? 0.03 : 0.022)] setFill];
    for (CGFloat y = NSMinY(rect); y < NSMaxY(rect); y += 3.0) {
        NSRectFillUsingOperation(NSMakeRect(NSMinX(rect), y, rect.size.width, 1.0),
                                 NSCompositingOperationSourceOver);
    }
}

- (void)drawCornerBracketsInRect:(NSRect)rect color:(NSColor *)color {
    const CGFloat len = 12.0;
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
