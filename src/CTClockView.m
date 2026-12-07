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
static const CGFloat kCTFlipTimeFontSize = 24.0;
static const CGFloat kCTSegmentTimeSize = 24.0;
static const CGFloat kCTSegmentLabelSize = 15.0;

static BOOL CTStyleUsesSevenSegment(CTClockFontStyle style) {
    return style == CTClockFontStyleSevenSegment || style == CTClockFontStyleSevenSegmentBar;
}

/// 时间 / AM/PM / 时区标签三处需要随 Set Font Style 切换的字型角色。
typedef NS_ENUM(NSInteger, CTTextRole) {
    CTTextRoleTime,
    CTTextRoleAmpm,
    CTTextRoleLabel,
};

typedef struct {
    CGFloat width;
    CGFloat height;
} CTTextMetrics;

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

/// 把文字栅格化成点阵：每个格子按覆盖率决定是否点亮，形成 LED 点矩阵效果。
static unsigned char *CTCreateLEDMask(NSAttributedString *text,
                                      CGFloat cell,
                                      NSInteger *outColumns,
                                      NSInteger *outRows) {
    NSSize textSize = text.size;
    NSInteger columns = MAX((NSInteger)1, (NSInteger)ceil(textSize.width / cell));
    NSInteger rows = MAX((NSInteger)1, (NSInteger)ceil(textSize.height / cell));
    const NSInteger sample = 4;
    NSInteger pxPerCell = MAX((NSInteger)1, (NSInteger)lround(cell * sample));
    NSInteger pxWide = columns * pxPerCell;
    NSInteger pxHigh = rows * pxPerCell;

    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:pxWide
                                                                    pixelsHigh:pxHigh
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    if (rep == nil || rep.bitmapData == NULL) {
        return NULL;
    }

    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = context;
    CGContextScaleCTM(context.CGContext, sample, sample);
    [[NSColor whiteColor] set];
    [text drawAtPoint:NSMakePoint(0.0, 0.0)];
    [NSGraphicsContext restoreGraphicsState];

    unsigned char *mask = calloc((size_t)(columns * rows), sizeof(unsigned char));
    if (mask == NULL) {
        return NULL;
    }

    NSInteger pixelsPerCell = pxPerCell * pxPerCell;
    for (NSInteger row = 0; row < rows; row++) {
        for (NSInteger column = 0; column < columns; column++) {
            NSInteger lit = 0;
            for (NSInteger y = 0; y < pxPerCell; y++) {
                // 位图内存自上而下，而点阵行号自下而上，与视图坐标保持一致。
                NSInteger py = pxHigh - 1 - (row * pxPerCell + y);
                const unsigned char *sourceRow = rep.bitmapData + py * rep.bytesPerRow;
                for (NSInteger x = 0; x < pxPerCell; x++) {
                    NSInteger px = column * pxPerCell + x;
                    if (sourceRow[px * 4 + 3] > 40) {
                        lit++;
                    }
                }
            }
            if ((double)lit / (double)pixelsPerCell > 0.28) {
                mask[row * columns + column] = 1;
            }
        }
    }

    *outColumns = columns;
    *outRows = rows;
    return mask;
}

@interface CTLEDMask : NSObject
@property (nonatomic, strong) NSData *data;
@property (nonatomic) NSInteger columns;
@property (nonatomic) NSInteger rows;
@end

@implementation CTLEDMask
@end

/// 十四段数码管：上下横、左右竖、中间横、左右斜与中央竖。
enum {
    CTSegA = 1 << 0,
    CTSegB = 1 << 1,
    CTSegC = 1 << 2,
    CTSegD = 1 << 3,
    CTSegE = 1 << 4,
    CTSegF = 1 << 5,
    CTSegG1 = 1 << 6,
    CTSegG2 = 1 << 7,
    CTSegH = 1 << 8,
    CTSegI = 1 << 9,
    CTSegJ = 1 << 10,
    CTSegK = 1 << 11,
    CTSegL = 1 << 12,
    CTSegM = 1 << 13,
};

static unsigned int CTSegmentMaskForCharacter(unichar ch) {
    switch (ch) {
        case '0': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegE | CTSegF;
        case '1': return CTSegB | CTSegC;
        case '2': return CTSegA | CTSegB | CTSegG1 | CTSegG2 | CTSegE | CTSegD;
        case '3': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegG1 | CTSegG2;
        case '4': return CTSegF | CTSegG1 | CTSegG2 | CTSegB | CTSegC;
        case '5': return CTSegA | CTSegF | CTSegG1 | CTSegG2 | CTSegC | CTSegD;
        case '6': return CTSegA | CTSegF | CTSegE | CTSegD | CTSegC | CTSegG1 | CTSegG2;
        case '7': return CTSegA | CTSegB | CTSegC;
        case '8': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegE | CTSegF | CTSegG1 | CTSegG2;
        case '9': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegF | CTSegG1 | CTSegG2;
        case 'A': return CTSegA | CTSegB | CTSegC | CTSegE | CTSegF | CTSegG1 | CTSegG2;
        case 'B': return CTSegF | CTSegE | CTSegD | CTSegC | CTSegG1 | CTSegG2;
        case 'C': return CTSegA | CTSegF | CTSegE | CTSegD;
        case 'D': return CTSegB | CTSegC | CTSegD | CTSegE | CTSegG1 | CTSegG2;
        case 'E': return CTSegA | CTSegF | CTSegE | CTSegD | CTSegG1 | CTSegG2;
        case 'F': return CTSegA | CTSegF | CTSegE | CTSegG1 | CTSegG2;
        case 'G': return CTSegA | CTSegF | CTSegE | CTSegD | CTSegC | CTSegG1;
        case 'H': return CTSegB | CTSegC | CTSegE | CTSegF | CTSegG1 | CTSegG2;
        case 'I': return CTSegI | CTSegL;
        case 'J': return CTSegB | CTSegC | CTSegD | CTSegE;
        case 'K': return CTSegF | CTSegE | CTSegH | CTSegM;
        case 'L': return CTSegD | CTSegE | CTSegF;
        case 'M': return CTSegB | CTSegC | CTSegE | CTSegF | CTSegH | CTSegJ;
        case 'N': return CTSegB | CTSegC | CTSegE | CTSegF | CTSegH | CTSegM;
        case 'O': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegE | CTSegF;
        case 'P': return CTSegA | CTSegB | CTSegE | CTSegF | CTSegG1 | CTSegG2;
        case 'Q': return CTSegA | CTSegB | CTSegC | CTSegD | CTSegE | CTSegF | CTSegM;
        case 'R': return CTSegA | CTSegB | CTSegE | CTSegF | CTSegG1 | CTSegG2 | CTSegM;
        case 'S': return CTSegA | CTSegF | CTSegG1 | CTSegG2 | CTSegC | CTSegD;
        case 'T': return CTSegA | CTSegI | CTSegL;
        case 'U': return CTSegB | CTSegC | CTSegD | CTSegE | CTSegF;
        case 'V': return CTSegE | CTSegF | CTSegK | CTSegM;
        case 'W': return CTSegB | CTSegC | CTSegE | CTSegF | CTSegK | CTSegM;
        case 'X': return CTSegH | CTSegJ | CTSegK | CTSegM;
        case 'Y': return CTSegH | CTSegJ | CTSegL;
        case 'Z': return CTSegA | CTSegB | CTSegG1 | CTSegG2 | CTSegE | CTSegD;
        case '-': return CTSegG1 | CTSegG2;
        case '_': return CTSegD;
        case '+': return CTSegG1 | CTSegG2 | CTSegI | CTSegL;
        default: return 0;
    }
}

static CGFloat CTSegmentBaseAdvance(unichar ch, CGFloat size) {
    if (ch == ':' || ch == '.' || ch == ',') {
        return size * 0.32;
    }
    if (ch == ' ') {
        return size * 0.42;
    }
    return size * 0.63;
}

static CGFloat CTSegmentGlyphHeight(CGFloat size) {
    return size * 0.82;
}

static CGFloat CTSegmentTextWidth(NSString *text, CGFloat size, CGFloat kern) {
    CGFloat width = 0.0;
    for (NSUInteger i = 0; i < text.length; i++) {
        width += CTSegmentBaseAdvance([text characterAtIndex:i], size);
        if (i + 1 < text.length) {
            width += kern;
        }
    }
    return width;
}

static void CTAddSegment(CGMutablePathRef path,
                         unsigned int segment,
                         CGFloat x,
                         CGFloat y,
                         CGFloat width,
                         CGFloat height) {
    CGFloat x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0;
    switch (segment) {
        case CTSegA: x1 = 0.15; x2 = 0.85; y1 = y2 = 0.92; break;
        case CTSegB: x1 = x2 = 0.90; y1 = 0.86; y2 = 0.56; break;
        case CTSegC: x1 = x2 = 0.90; y1 = 0.44; y2 = 0.14; break;
        case CTSegD: x1 = 0.15; x2 = 0.85; y1 = y2 = 0.08; break;
        case CTSegE: x1 = x2 = 0.10; y1 = 0.44; y2 = 0.14; break;
        case CTSegF: x1 = x2 = 0.10; y1 = 0.86; y2 = 0.56; break;
        case CTSegG1: x1 = 0.16; x2 = 0.47; y1 = y2 = 0.50; break;
        case CTSegG2: x1 = 0.53; x2 = 0.84; y1 = y2 = 0.50; break;
        case CTSegH: x1 = 0.11; y1 = 0.56; x2 = 0.47; y2 = 0.86; break;
        case CTSegI: x1 = x2 = 0.50; y1 = 0.86; y2 = 0.56; break;
        case CTSegJ: x1 = 0.89; y1 = 0.56; x2 = 0.53; y2 = 0.86; break;
        case CTSegK: x1 = 0.11; y1 = 0.44; x2 = 0.47; y2 = 0.14; break;
        case CTSegL: x1 = x2 = 0.50; y1 = 0.44; y2 = 0.14; break;
        case CTSegM: x1 = 0.89; y1 = 0.44; x2 = 0.53; y2 = 0.14; break;
        default: return;
    }
    CGPathMoveToPoint(path, NULL, x + x1 * width, y + y1 * height);
    CGPathAddLineToPoint(path, NULL, x + x2 * width, y + y2 * height);
}

static void CTAddSegmentGlyph(CGMutablePathRef segments,
                              CGMutablePathRef dots,
                              unichar ch,
                              CGFloat x,
                              CGFloat y,
                              CGFloat width,
                              CGFloat height,
                              CGFloat dotSize) {
    if (ch == ':') {
        CGFloat cx = x + width / 2.0;
        CGRect upper = CGRectMake(cx - dotSize / 2.0, y + height * 0.70 - dotSize / 2.0,
                                  dotSize, dotSize);
        CGRect lower = CGRectMake(cx - dotSize / 2.0, y + height * 0.30 - dotSize / 2.0,
                                  dotSize, dotSize);
        CGPathAddEllipseInRect(dots, NULL, upper);
        CGPathAddEllipseInRect(dots, NULL, lower);
        return;
    }
    if (ch == '.' || ch == ',') {
        CGRect dot = CGRectMake(x + width / 2.0 - dotSize / 2.0,
                                y + height * 0.08 - dotSize / 2.0,
                                dotSize, dotSize);
        CGPathAddEllipseInRect(dots, NULL, dot);
        return;
    }

    unsigned int mask = CTSegmentMaskForCharacter(ch);
    for (unsigned int segment = CTSegA; segment <= CTSegM; segment <<= 1) {
        if ((mask & segment) != 0) {
            CTAddSegment(segments, segment, x, y, width, height);
        }
    }
}

static void CTDrawSegmentTextAtY(NSString *text,
                                 CGFloat size,
                                 CGFloat kern,
                                 NSColor *color,
                                 CGFloat x,
                                 CGFloat originY) {
    if (text.length == 0) {
        return;
    }

    CGFloat glyphWidth = size * 0.52;
    CGFloat glyphHeight = CTSegmentGlyphHeight(size);
    CGFloat thickness = size * 0.105;
    CGFloat dotSize = thickness * 1.2;
    CGMutablePathRef segments = CGPathCreateMutable();
    CGMutablePathRef dots = CGPathCreateMutable();
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    CGRect clip = CGContextGetClipBoundingBox(cg);

    CGFloat cursor = x;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar ch = [text characterAtIndex:i];
        CGFloat advance = CTSegmentBaseAdvance(ch, size);
        CGFloat glyphX = cursor + (advance - glyphWidth) / 2.0;
        CGRect glyphBounds = CGRectMake(glyphX - thickness, originY - thickness,
                                        glyphWidth + thickness * 2.0, glyphHeight + thickness * 2.0);
        if (CGRectIntersectsRect(glyphBounds, clip)) {
            CTAddSegmentGlyph(segments, dots, ch, glyphX, originY, glyphWidth, glyphHeight, dotSize);
        }
        cursor += advance;
        if (i + 1 < text.length) {
            cursor += kern;
        }
    }

    CGContextSaveGState(cg);
    CGContextSetStrokeColorWithColor(cg, color.CGColor);
    CGContextSetFillColorWithColor(cg, color.CGColor);
    CGContextSetLineWidth(cg, thickness);
    CGContextSetLineCap(cg, kCGLineCapRound);
    CGContextSetLineJoin(cg, kCGLineJoinRound);
    CGContextAddPath(cg, segments);
    CGContextStrokePath(cg);
    if (!CGPathIsEmpty(dots)) {
        CGContextAddPath(cg, dots);
        CGContextFillPath(cg);
    }
    CGContextRestoreGState(cg);
    CGPathRelease(segments);
    CGPathRelease(dots);
}

/// 经典数码管造型：横条端部斜切，竖条上下斜切，相邻段之间留一条细缝。
static void CTAddHorizontalSegmentBar(CGMutablePathRef path,
                                      CGFloat xa,
                                      CGFloat xb,
                                      CGFloat yc,
                                      CGFloat thickness,
                                      CGFloat topChamfer,
                                      CGFloat bottomChamfer) {
    CGFloat half = thickness / 2.0;
    CGFloat tc = MIN(topChamfer, half);
    CGFloat bc = MIN(bottomChamfer, half);
    CGPathMoveToPoint(path, NULL, xa + tc, yc + half);
    CGPathAddLineToPoint(path, NULL, xb - tc, yc + half);
    CGPathAddLineToPoint(path, NULL, xb, yc + half - tc);
    CGPathAddLineToPoint(path, NULL, xb, yc - half + bc);
    CGPathAddLineToPoint(path, NULL, xb - bc, yc - half);
    CGPathAddLineToPoint(path, NULL, xa + bc, yc - half);
    CGPathAddLineToPoint(path, NULL, xa, yc - half + bc);
    CGPathAddLineToPoint(path, NULL, xa, yc + half - tc);
    CGPathCloseSubpath(path);
}

static void CTAddVerticalSegmentBar(CGMutablePathRef path,
                                    CGFloat xc,
                                    CGFloat ya,
                                    CGFloat yb,
                                    CGFloat thickness,
                                    CGFloat chamfer) {
    CGFloat half = thickness / 2.0;
    CGFloat c = MIN(chamfer, MIN(half, (yb - ya) / 2.0));
    CGPathMoveToPoint(path, NULL, xc - half, ya + c);
    CGPathAddLineToPoint(path, NULL, xc - half, yb - c);
    CGPathAddLineToPoint(path, NULL, xc - half + c, yb);
    CGPathAddLineToPoint(path, NULL, xc + half - c, yb);
    CGPathAddLineToPoint(path, NULL, xc + half, yb - c);
    CGPathAddLineToPoint(path, NULL, xc + half, ya + c);
    CGPathAddLineToPoint(path, NULL, xc + half - c, ya);
    CGPathAddLineToPoint(path, NULL, xc - half + c, ya);
    CGPathCloseSubpath(path);
}

static void CTAddChamferedBarBetweenPoints(CGMutablePathRef path,
                                           CGPoint a,
                                           CGPoint b,
                                           CGFloat thickness,
                                           CGFloat chamfer) {
    CGFloat dx = b.x - a.x;
    CGFloat dy = b.y - a.y;
    CGFloat length = hypot(dx, dy);
    if (length <= 0.0) {
        return;
    }
    CGFloat ux = dx / length;
    CGFloat uy = dy / length;
    CGFloat nx = -uy;
    CGFloat ny = ux;
    CGFloat half = thickness / 2.0;
    CGFloat c = MIN(chamfer, MIN(half, length / 2.0));
    CGPoint local[8] = {
        { c, -half }, { length - c, -half }, { length, -half + c }, { length, half - c },
        { length - c, half }, { c, half }, { 0.0, half - c }, { 0.0, -half + c },
    };
    for (NSInteger i = 0; i < 8; i++) {
        CGFloat px = a.x + ux * local[i].x + nx * local[i].y;
        CGFloat py = a.y + uy * local[i].x + ny * local[i].y;
        if (i == 0) {
            CGPathMoveToPoint(path, NULL, px, py);
        } else {
            CGPathAddLineToPoint(path, NULL, px, py);
        }
    }
    CGPathCloseSubpath(path);
}

static void CTAddBarSegmentGlyph(CGMutablePathRef bars,
                                 CGMutablePathRef dots,
                                 unichar ch,
                                 CGFloat x,
                                 CGFloat y,
                                 CGFloat width,
                                 CGFloat height,
                                 CGFloat thickness,
                                 CGFloat gap) {
    if (ch == ':') {
        CGFloat cx = x + width / 2.0;
        CGFloat barWidth = thickness * 0.95;
        CGFloat barHeight = thickness * 1.8;
        CGFloat chamfer = barWidth * 0.3;
        CTAddVerticalSegmentBar(bars, cx, y + height * 0.70 - barHeight / 2.0,
                                y + height * 0.70 + barHeight / 2.0, barWidth, chamfer);
        CTAddVerticalSegmentBar(bars, cx, y + height * 0.30 - barHeight / 2.0,
                                y + height * 0.30 + barHeight / 2.0, barWidth, chamfer);
        return;
    }
    if (ch == '.' || ch == ',') {
        CGFloat dotSize = thickness * 1.05;
        CGRect dot = CGRectMake(x + width / 2.0 - dotSize / 2.0,
                                y + height * 0.08 - dotSize / 2.0,
                                dotSize, dotSize);
        CGPathAddEllipseInRect(dots, NULL, dot);
        return;
    }

    unsigned int mask = CTSegmentMaskForCharacter(ch);
    if (mask == 0) {
        return;
    }
    BOOL digit = ch >= '0' && ch <= '9';
    BOOL hasMiddle = (mask & (CTSegG1 | CTSegG2)) != 0;
    CGFloat half = thickness / 2.0;
    CGFloat miterChamfer = half;
    CGFloat endChamfer = thickness * 0.22;
    CGFloat x0 = x + width * 0.03;
    CGFloat x1 = x + width * 0.97;
    CGFloat y0 = y + height * 0.03;
    CGFloat y1 = y + height * 0.97;
    CGFloat mid = y + height * 0.5;
    CGFloat leftX = x0 + half;
    CGFloat rightX = x1 - half;
    CGFloat bottomY = y0 + half;
    CGFloat topY = y1 - half;
    CGFloat centerX = x + width * 0.5;
    // 中间段不亮时（0/1/7、U/T/C 等），竖段端头向中线收拢，避免留下整段厚的空档。
    CGFloat innerClearance = hasMiddle ? half + gap : thickness * 0.28 + gap;
    CGFloat upStart = mid + innerClearance;
    // 顶/底横段不亮时（1、7、T、Y 等），竖段保持数字的正常高度，不额外缩短。
    CGFloat upEnd = (mask & CTSegA) != 0 ? topY - half - gap : y1;
    CGFloat downStart = (mask & CTSegD) != 0 ? bottomY + half + gap : y0;
    CGFloat downEnd = mid - innerClearance;

    if ((mask & CTSegA) != 0) {
        CTAddHorizontalSegmentBar(bars, x0, x1, topY, thickness, endChamfer, miterChamfer);
    }
    if ((mask & CTSegD) != 0) {
        CTAddHorizontalSegmentBar(bars, x0, x1, bottomY, thickness, miterChamfer, endChamfer);
    }
    if (hasMiddle) {
        if (digit) {
            // 数字中间横条保持完整；十四段字母仍拆成左右两段。
            CTAddHorizontalSegmentBar(bars, x0, x1, mid, thickness, miterChamfer, miterChamfer);
        } else {
            if ((mask & CTSegG1) != 0) {
                CTAddHorizontalSegmentBar(bars, x0, centerX - gap, mid, thickness,
                                          miterChamfer, miterChamfer);
            }
            if ((mask & CTSegG2) != 0) {
                CTAddHorizontalSegmentBar(bars, centerX + gap, x1, mid, thickness,
                                          miterChamfer, miterChamfer);
            }
        }
    }
    if ((mask & CTSegB) != 0) {
        CTAddVerticalSegmentBar(bars, rightX, upStart, upEnd, thickness, endChamfer);
    }
    if ((mask & CTSegC) != 0) {
        CTAddVerticalSegmentBar(bars, rightX, downStart, downEnd, thickness, endChamfer);
    }
    if ((mask & CTSegE) != 0) {
        CTAddVerticalSegmentBar(bars, leftX, downStart, downEnd, thickness, endChamfer);
    }
    if ((mask & CTSegF) != 0) {
        CTAddVerticalSegmentBar(bars, leftX, upStart, upEnd, thickness, endChamfer);
    }
    if ((mask & CTSegI) != 0) {
        CTAddVerticalSegmentBar(bars, centerX, upStart, upEnd, thickness, endChamfer);
    }
    if ((mask & CTSegL) != 0) {
        CTAddVerticalSegmentBar(bars, centerX, downStart, downEnd, thickness, endChamfer);
    }
    CGFloat diagonalStartX = x0 + thickness + gap;
    CGFloat diagonalEndX = centerX - gap;
    if ((mask & CTSegH) != 0) {
        CTAddChamferedBarBetweenPoints(bars,
                                       CGPointMake(diagonalStartX, upStart),
                                       CGPointMake(diagonalEndX, upEnd),
                                       thickness, endChamfer);
    }
    if ((mask & CTSegJ) != 0) {
        CTAddChamferedBarBetweenPoints(bars,
                                       CGPointMake(x1 - thickness - gap, upStart),
                                       CGPointMake(centerX + gap, upEnd),
                                       thickness, endChamfer);
    }
    if ((mask & CTSegK) != 0) {
        CTAddChamferedBarBetweenPoints(bars,
                                       CGPointMake(diagonalStartX, downEnd),
                                       CGPointMake(diagonalEndX, downStart),
                                       thickness, endChamfer);
    }
    if ((mask & CTSegM) != 0) {
        CTAddChamferedBarBetweenPoints(bars,
                                       CGPointMake(x1 - thickness - gap, downEnd),
                                       CGPointMake(centerX + gap, downStart),
                                       thickness, endChamfer);
    }
}

static void CTDrawBarSegmentTextAtY(NSString *text,
                                    CGFloat size,
                                    CGFloat kern,
                                    NSColor *color,
                                    CGFloat x,
                                    CGFloat originY) {
    if (text.length == 0) {
        return;
    }

    CGFloat glyphWidth = size * 0.52;
    CGFloat glyphHeight = CTSegmentGlyphHeight(size);
    CGFloat thickness = glyphWidth * 0.22;
    CGFloat gap = thickness * 0.06;
    CGMutablePathRef bars = CGPathCreateMutable();
    CGMutablePathRef dots = CGPathCreateMutable();
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    CGRect clip = CGContextGetClipBoundingBox(cg);

    CGFloat cursor = x;
    for (NSUInteger i = 0; i < text.length; i++) {
        unichar ch = [text characterAtIndex:i];
        CGFloat advance = CTSegmentBaseAdvance(ch, size);
        CGFloat glyphX = cursor + (advance - glyphWidth) / 2.0;
        CGRect glyphBounds = CGRectMake(glyphX - thickness, originY - thickness,
                                        glyphWidth + thickness * 2.0,
                                        glyphHeight + thickness * 2.0);
        if (CGRectIntersectsRect(glyphBounds, clip)) {
            CTAddBarSegmentGlyph(bars, dots, ch, glyphX, originY, glyphWidth, glyphHeight,
                                 thickness, gap);
        }
        cursor += advance;
        if (i + 1 < text.length) {
            cursor += kern;
        }
    }

    CGContextSaveGState(cg);
    CGContextSetFillColorWithColor(cg, color.CGColor);
    CGContextAddPath(cg, bars);
    CGContextFillPath(cg);
    if (!CGPathIsEmpty(dots)) {
        CGContextAddPath(cg, dots);
        CGContextFillPath(cg);
    }
    CGContextRestoreGState(cg);
    CGPathRelease(bars);
    CGPathRelease(dots);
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
    NSMutableDictionary<NSString *, CTLEDMask *> *_ledMaskCache;
    // 隐藏秒时冒号按秒闪烁：记下冒号包围盒与已绘制的分钟，把每秒刷新的重绘范围压到最小。
    NSRect _colonBlinkRect;
    NSInteger _blinkMinute;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _dateFormatter = CTFormatter(@"yyyy-MM-dd");
        _timeFormatter = CTFormatter(@"HH:mm:ss");
        _weekdayFormatter = CTFormatter(@"EEE");
        _ampmFormatter = CTFormatter(@"a");
        // 格式化器固定在 UTC，各时区按偏移量平移 NSDate 后再格式化；避免每帧重设时区触发 ICU 重建。
        NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
        _dateFormatter.timeZone = utc;
        _timeFormatter.timeZone = utc;
        _weekdayFormatter.timeZone = utc;
        _ampmFormatter.timeZone = utc;
        _backgroundColor = [NSColor blackColor];
        _fontStyle = CTClockFontStyleTerminal;
        _showsDateColumn = YES;
        _showsWeekday = YES;
        _showsSeconds = YES;
        _colonBlink = YES;
        _uses12HourClock = NO;
        _ampmAtRight = NO;
        _flashing = NO;
        _flashColor = nil;
        _colonBlinkRect = NSZeroRect;
        _blinkMinute = -1;
        // 秒针冒号只刷一小块：允许图层按脏矩形增量重绘，而不是整窗重画。
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
    }
    return self;
}

- (void)setFontStyle:(CTClockFontStyle)fontStyle {
    if (_fontStyle == fontStyle) {
        return;
    }
    _fontStyle = fontStyle;
    [self setNeedsDisplay:YES];
}

- (NSString *)clockFontName {
    if (self.fontStyle == CTClockFontStyleHelveticaNeue) {
        return @"HelveticaNeue-Bold";
    }
    return @"Menlo-Bold";
}

- (CGFloat)fontSizeForRole:(CTTextRole)role {
    switch (role) {
        case CTTextRoleTime:
            if (CTStyleUsesSevenSegment(self.fontStyle)) {
                return kCTSegmentTimeSize;
            }
            return self.fontStyle == CTClockFontStyleHelveticaNeue ? kCTFlipTimeFontSize
                                                                   : kCTTimeFontSize;
        case CTTextRoleAmpm:
            return kCTAmpmFontSize;
        case CTTextRoleLabel:
            return CTStyleUsesSevenSegment(self.fontStyle) ? kCTSegmentLabelSize
                                                           : kCTLabelFontSize;
    }
    return kCTTimeFontSize;
}

- (NSAttributedString *)styledText:(NSString *)string
                              role:(CTTextRole)role
                              kern:(CGFloat)kern
                             color:(NSColor *)color
                            shadow:(NSShadow *)shadow {
    return CTText(string, [self clockFontName], [self fontSizeForRole:role],
                  color, kern, shadow);
}

/// AM/PM 固定用 Default 的 Menlo-Bold，避免 LED / 数码管字型下难以辨认。
- (NSAttributedString *)ampmText:(NSString *)text color:(NSColor *)color {
    return CTText(text, @"Menlo-Bold", kCTAmpmFontSize, color, 0.6, nil);
}

- (CTTextMetrics)metricsForText:(NSString *)text role:(CTTextRole)role kern:(CGFloat)kern {
    if (role == CTTextRoleAmpm) {
        NSAttributedString *attributed = [self ampmText:text color:[NSColor blackColor]];
        return (CTTextMetrics){ attributed.size.width, attributed.size.height };
    }
    if (CTStyleUsesSevenSegment(self.fontStyle)) {
        CGFloat size = [self fontSizeForRole:role];
        return (CTTextMetrics){ CTSegmentTextWidth(text, size, kern), CTSegmentGlyphHeight(size) };
    }
    NSAttributedString *attributed = [self styledText:text
                                                role:role
                                                kern:kern
                                               color:[NSColor blackColor]
                                              shadow:nil];
    return (CTTextMetrics){ attributed.size.width, attributed.size.height };
}

- (void)drawDisplayText:(NSString *)text
                   role:(CTTextRole)role
                   kern:(CGFloat)kern
                  color:(NSColor *)color
                 shadow:(NSShadow *)shadow
                      x:(CGFloat)x
                bottomY:(CGFloat)bottomY {
    if (role == CTTextRoleAmpm) {
        [[self ampmText:text color:color] drawAtPoint:NSMakePoint(x, bottomY)];
        return;
    }
    if (CTStyleUsesSevenSegment(self.fontStyle)) {
        if (self.fontStyle == CTClockFontStyleSevenSegmentBar) {
            CTDrawBarSegmentTextAtY(text, [self fontSizeForRole:role], kern, color, x, bottomY);
        } else {
            CTDrawSegmentTextAtY(text, [self fontSizeForRole:role], kern, color, x, bottomY);
        }
        return;
    }

    NSAttributedString *attributed = [self styledText:text
                                                role:role
                                                kern:kern
                                               color:color
                                              shadow:shadow];
    if (self.fontStyle == CTClockFontStyleLED) {
        [self drawLEDText:attributed color:color x:x originY:bottomY
              skipsXRange:NO skipMinX:0.0 skipMaxX:0.0];
    } else {
        [attributed drawAtPoint:NSMakePoint(x, bottomY)];
    }
}

- (CTLEDMask *)ledMaskForText:(NSAttributedString *)text cell:(CGFloat)cell cache:(BOOL)cache {
    NSFont *font = [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    NSString *key = nil;
    if (cache && font != nil) {
        key = [NSString stringWithFormat:@"%@|%@|%.2f", text.string, font.fontName, font.pointSize];
        CTLEDMask *cached = _ledMaskCache[key];
        if (cached != nil) {
            return cached;
        }
    }

    NSInteger columns = 0;
    NSInteger rows = 0;
    unsigned char *bytes = CTCreateLEDMask(text, cell, &columns, &rows);
    if (bytes == NULL) {
        return nil;
    }
    CTLEDMask *mask = [[CTLEDMask alloc] init];
    mask.data = [NSData dataWithBytesNoCopy:bytes
                                     length:(NSUInteger)(columns * rows)
                               freeWhenDone:YES];
    mask.columns = columns;
    mask.rows = rows;

    if (key != nil) {
        if (_ledMaskCache == nil) {
            _ledMaskCache = [NSMutableDictionary dictionary];
        } else if (_ledMaskCache.count >= 64) {
            // 时间字符串每分钟换一批，缓存满了直接重建，避免无限增长。
            [_ledMaskCache removeAllObjects];
        }
        _ledMaskCache[key] = mask;
    }
    return mask;
}

- (void)drawLEDText:(NSAttributedString *)text
              color:(NSColor *)color
                  x:(CGFloat)x
            originY:(CGFloat)originY
        skipsXRange:(BOOL)skipsXRange
          skipMinX:(CGFloat)skipMinX
          skipMaxX:(CGFloat)skipMaxX {
    if (text.length == 0) {
        return;
    }
    NSFont *font = [text attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
    if (font == nil) {
        return;
    }

    CGFloat cell = MAX(1.4, font.pointSize / 11.0);
    // 隐藏秒时时间字符串一分钟内不变，缓存点阵掩码可省掉每秒的栅格化。
    CTLEDMask *mask = [self ledMaskForText:text cell:cell cache:!self.showsSeconds];
    if (mask == nil) {
        return;
    }
    const unsigned char *bits = mask.data.bytes;

    CGFloat diameter = cell * 0.82;
    CGFloat inset = (cell - diameter) / 2.0;
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    CGRect clip = CGContextGetClipBoundingBox(cg);
    CGContextSaveGState(cg);
    CGContextSetFillColorWithColor(cg, color.CGColor);
    for (NSInteger row = 0; row < mask.rows; row++) {
        for (NSInteger column = 0; column < mask.columns; column++) {
            if (bits[row * mask.columns + column] == 0) {
                continue;
            }
            CGRect dot = CGRectMake(x + column * cell + inset,
                                    originY + row * cell + inset,
                                    diameter,
                                    diameter);
            if (!CGRectIntersectsRect(dot, clip)) {
                continue;
            }
            if (skipsXRange) {
                CGFloat centerX = CGRectGetMidX(dot);
                if (centerX >= skipMinX && centerX < skipMaxX) {
                    continue;
                }
            }
            CGContextFillEllipseInRect(cg, dot);
        }
    }
    CGContextRestoreGState(cg);
}

/// 绘制整行时间。hideColon 为 YES 时只把时与分之间的冒号遮掉（其余像素保持整串排版），
/// 让冒号按秒闪烁而不产生任何字距 / 点阵相位漂移。
- (void)drawTimeText:(NSString *)text
               color:(NSColor *)color
              shadow:(NSShadow *)shadow
                   x:(CGFloat)x
             bottomY:(CGFloat)bottomY
           hideColon:(BOOL)hideColon
        blinkRectOut:(NSRect *)blinkRectOut {
    CGFloat colonX = 0.0;
    CGFloat colonWidth = 0.0;
    CGFloat timeHeight = 0.0;
    if (hideColon || blinkRectOut != NULL) {
        NSRange colonRange = [text rangeOfString:@":"];
        CTTextMetrics timeMetrics = [self metricsForText:text role:CTTextRoleTime kern:1.0];
        timeHeight = timeMetrics.height;
        colonWidth = [self metricsForText:@":" role:CTTextRoleTime kern:1.0].width;
        colonX = x + [self metricsForText:[text substringToIndex:colonRange.location]
                                     role:CTTextRoleTime
                                     kern:1.0].width;
        if (CTStyleUsesSevenSegment(self.fontStyle)) {
            // 数码管按字符逐个推进，度量里不含末字符之后的字距，这里补上。
            colonX += 1.0;
        }
        if (blinkRectOut != NULL) {
            *blinkRectOut = NSMakeRect(colonX, bottomY, colonWidth, timeHeight);
        }
    }

    if (!hideColon) {
        [self drawDisplayText:text
                         role:CTTextRoleTime
                         kern:1.0
                        color:color
                       shadow:shadow
                            x:x
                      bottomY:bottomY];
        return;
    }

    if (self.fontStyle == CTClockFontStyleLED) {
        NSAttributedString *attributed = [self styledText:text
                                                    role:CTTextRoleTime
                                                    kern:1.0
                                                   color:color
                                                  shadow:shadow];
        [self drawLEDText:attributed color:color x:x originY:bottomY
              skipsXRange:YES skipMinX:colonX skipMaxX:colonX + colonWidth];
        return;
    }

    // 文字与数码管都按整串绘制，只把冒号所在的竖直窄条从裁剪区里挖掉。
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(cg);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathAddRect(path, NULL, self.bounds);
    CGPathAddRect(path, NULL, CGRectMake(colonX - 0.5, bottomY - 1.0,
                                         colonWidth + 1.0, timeHeight + 2.0));
    CGContextAddPath(cg, path);
    CGContextEOClip(cg);
    CGPathRelease(path);
    [self drawDisplayText:text
                     role:CTTextRoleTime
                     kern:1.0
                    color:color
                   shadow:shadow
                        x:x
                  bottomY:bottomY];
    CGContextRestoreGState(cg);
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

- (void)setColonBlink:(BOOL)colonBlink {
    if (_colonBlink == colonBlink) {
        return;
    }
    _colonBlink = colonBlink;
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
    BOOL secondIsEven = ((NSInteger)now.timeIntervalSince1970 % 2) == 0;
    BOOL blinkOn = !self.showsSeconds || secondIsEven;
    BOOL colonBlinkActive = !self.showsSeconds && self.colonBlink;

    NSString *syncText = self.showsSeconds ? @"SYNC 1s" : @"SYNC 60s";
    NSAttributedString *sync = CTText(syncText, @"Menlo-Regular", 10.0, dimColor, 1.4, nil);
    NSAttributedString *live = CTText(@"LIVE", @"Menlo-Bold", 10.0, labelColor, 1.6, nil);
    CGFloat statusWidth = 11.0 + live.size.width + 14.0 + sync.size.width;

    // 页眉文案是次要信息：宽度不够时只保留 "::"，让窗口宽度由时间行决定。
    BOOL showMatrixTitle = NO;
    if (self.showsDateColumn) {
        NSAttributedString *fullMatrix = CTText(@":: TIMEZONE MATRIX", @"Menlo-Bold", 10.5,
                                                dimColor, 2.0, nil);
        showMatrixTitle = (12.0 + fullMatrix.size.width + 20.0 + statusWidth) <= content.size.width;
    }
    NSString *matrixText = showMatrixTitle ? @":: TIMEZONE MATRIX" : @"::";
    NSAttributedString *matrix = CTText(matrixText, @"Menlo-Bold", 10.5, dimColor, 2.0, nil);
    CTDrawCenteredAtY(matrix, NSMinX(content) + 12.0, headerCenterY);

    CTDrawRightAligned(sync, NSMaxX(content), headerCenterY);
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

    NSRect colonBlinkRect = NSZeroRect;
    for (NSUInteger i = 0; i < zones.count; i++) {
        CTZone *zone = zones[i];
        NSDate *zoneNow = [now dateByAddingTimeInterval:[zone.timeZone secondsFromGMTForDate:now]];

        CGFloat centerY = rowsTop - rowHeight * ((CGFloat)i + 0.5);

        NSString *index = [NSString stringWithFormat:@"%02lu", (unsigned long)(i + 1)];
        CTDrawCenteredAtY(CTText(index, @"Menlo-Regular", 9.0, dimColor, 0.0, nil),
                          NSMinX(content), centerY);

        CGFloat dateX = NSMinX(content) + kCTDateOffset;
        CGFloat timeX = dateX;
        if (self.showsDateColumn) {
            NSAttributedString *date = CTText([_dateFormatter stringFromDate:zoneNow],
                                             @"Menlo-Regular", kCTDateFontSize, dateColor, 0.6, nil);
            CTDrawCenteredAtY(date, dateX, centerY);
            timeX = dateX + date.size.width + kCTDateGap;
        }
        NSString *timeText = [_timeFormatter stringFromDate:zoneNow];
        CTTextMetrics timeMetrics = [self metricsForText:timeText role:CTTextRoleTime kern:1.0];
        CGFloat ampmColumn = 0.0;
        CTTextMetrics ampmMetrics = { 0.0, 0.0 };
        if (self.uses12HourClock) {
            ampmMetrics = [self metricsForText:@"AM" role:CTTextRoleAmpm kern:0.6];
            ampmColumn = ampmMetrics.width + kCTAmpmGap;
            if (!self.ampmAtRight) {
                timeX += ampmColumn;
            }
        }
        CGFloat timeBottomY = centerY - timeMetrics.height / 2.0;
        NSRect colonRect = NSZeroRect;
        [self drawTimeText:timeText
                     color:timeColor
                    shadow:glow
                         x:timeX
                   bottomY:timeBottomY
                 hideColon:(colonBlinkActive && !secondIsEven)
              blinkRectOut:(colonBlinkActive ? &colonRect : NULL)];
        if (!NSIsEmptyRect(colonRect)) {
            colonBlinkRect = NSIsEmptyRect(colonBlinkRect) ? colonRect
                                                           : NSUnionRect(colonBlinkRect, colonRect);
        }
        CGFloat cursorX = timeX + timeMetrics.width;

        if (self.uses12HourClock) {
            NSString *ampmText = [_ampmFormatter stringFromDate:zoneNow];
            ampmMetrics = [self metricsForText:ampmText role:CTTextRoleAmpm kern:0.6];
            CGFloat ampmX = self.ampmAtRight ? cursorX + kCTAmpmGap : timeX - ampmColumn;
            // 贴在时间文字框的左上 / 右上角，像上标一样浮在大字号上方。
            CGFloat ampmY = centerY + timeMetrics.height / 2.0 - ampmMetrics.height;
            [self drawDisplayText:ampmText
                             role:CTTextRoleAmpm
                             kern:0.6
                            color:dateColor
                           shadow:nil
                                x:ampmX
                          bottomY:ampmY];
            if (self.ampmAtRight) {
                cursorX += ampmColumn;
            }
        }

        if (self.showsWeekday) {
            NSAttributedString *weekday = CTText([_weekdayFormatter stringFromDate:zoneNow],
                                                @"Menlo-Regular", kCTDateFontSize, dateColor, 0.6, nil);
            cursorX += kCTWeekdayGap;
            CTDrawCenteredAtY(weekday, cursorX, centerY);
            cursorX += weekday.size.width;
        }

        CTTextMetrics labelMetrics = [self metricsForText:zone.label
                                                     role:CTTextRoleLabel
                                                     kern:2.0];
        [self drawDisplayText:zone.label
                         role:CTTextRoleLabel
                         kern:2.0
                        color:labelColor
                       shadow:nil
                            x:cursorX + kCTLabelGap
                      bottomY:centerY - labelMetrics.height / 2.0];
    }

    if (zones.count == 0) {
        NSAttributedString *empty = CTText(@"NO ZONES CONFIGURED",
                                          @"Menlo-Bold", 14.0, labelColor, 2.0, nil);
        CTDrawCenteredAtY(empty, NSMinX(content),
                          rowsTop - (rowsTop - rowsBottom) / 2.0);
    }

    _colonBlinkRect = colonBlinkActive ? colonBlinkRect : NSZeroRect;
    _blinkMinute = (NSInteger)floor(now.timeIntervalSince1970 / 60.0);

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

- (void)refreshForSecondTick {
    if (self.showsSeconds || !self.colonBlink) {
        [self setNeedsDisplay:YES];
        return;
    }
    NSInteger minute = (NSInteger)floor([NSDate date].timeIntervalSince1970 / 60.0);
    if (minute != _blinkMinute || NSIsEmptyRect(_colonBlinkRect)) {
        [self setNeedsDisplay:YES];
        return;
    }
    // 冒号之外的画面没变，只把冒号区域标脏，避免整窗重绘。
    [self setNeedsDisplayInRect:NSInsetRect(_colonBlinkRect, -8.0, -8.0)];
}

- (NSSize)preferredContentSize {
    NSDate *now = [NSDate date];
    NSArray<CTZone *> *zones = self.zones ?: @[];

    NSAttributedString *live = CTText(@"LIVE", @"Menlo-Bold", 10.0, [NSColor blackColor], 1.6, nil);
    NSString *syncText = self.showsSeconds ? @"SYNC 1s" : @"SYNC 60s";
    NSAttributedString *sync = CTText(syncText, @"Menlo-Regular", 10.0, [NSColor blackColor], 1.4, nil);
    NSAttributedString *fullMatrix = CTText(@":: TIMEZONE MATRIX", @"Menlo-Bold", 10.5,
                                            [NSColor blackColor], 2.0, nil);
    NSAttributedString *compactMatrix = CTText(@"::", @"Menlo-Bold", 10.5,
                                               [NSColor blackColor], 2.0, nil);
    CGFloat statusWidth = 11.0 + live.size.width + 14.0 + sync.size.width;
    CGFloat fullHeaderWidth = 12.0 + fullMatrix.size.width + 20.0 + statusWidth;
    CGFloat compactHeaderWidth = 12.0 + compactMatrix.size.width + 20.0 + statusWidth;

    CGFloat dateWidth = 0.0;
    if (self.showsDateColumn) {
        dateWidth = CTText([_dateFormatter stringFromDate:now],
                           @"Menlo-Regular", kCTDateFontSize, [NSColor blackColor], 0.6, nil).size.width;
    }
    CGFloat timeWidth = [self metricsForText:(self.showsSeconds ? @"00:00:00" : @"00:00")
                                        role:CTTextRoleTime
                                        kern:1.0].width;
    CGFloat ampmColumn = 0.0;
    if (self.uses12HourClock) {
        ampmColumn = [self metricsForText:@"AM"
                                     role:CTTextRoleAmpm
                                     kern:0.6].width + kCTAmpmGap;
    }
    CGFloat weekdayWidth = 0.0;
    if (self.showsWeekday) {
        weekdayWidth = kCTWeekdayGap + CTText(@"Mon", @"Menlo-Regular", kCTDateFontSize,
                                              [NSColor blackColor], 0.6, nil).size.width;
    }

    CGFloat maxLabelWidth = 0.0;
    for (CTZone *zone in zones) {
        CGFloat width = [self metricsForText:zone.label role:CTTextRoleLabel kern:2.0].width;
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
    CGFloat headerWidth = self.showsDateColumn ? fullHeaderWidth : compactHeaderWidth;
    if (headerWidth > rowWidth) {
        headerWidth = compactHeaderWidth;
    }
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
