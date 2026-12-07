#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class CTZone;

typedef NS_ENUM(NSInteger, CTClockFontStyle) {
    CTClockFontStyleTerminal = 0,
    CTClockFontStyleHelveticaNeue = 1,
    CTClockFontStyleLED = 2,
    CTClockFontStyleSevenSegment = 3,
    CTClockFontStyleSevenSegmentBar = 4,
};

@interface CTClockView : NSView

/// 时间、AM/PM 与时区标签的字型，默认跟随终端等宽字体；赋值后立即重绘。
@property (nonatomic) CTClockFontStyle fontStyle;

/// 时区列表；赋值后立即重绘。
@property (nonatomic, copy) NSArray<CTZone *> *zones;

/// 窗口背景色，默认纯黑；赋值后立即重绘。
@property (nonatomic, strong) NSColor *backgroundColor;

/// 是否显示日期列，默认 YES；赋值后立即重绘，尺寸由 preferredContentSize 反映。
@property (nonatomic) BOOL showsDateColumn;

/// 是否在时间后显示周几（Mon / Tue …），默认 YES；不随日期列开关联动。
@property (nonatomic) BOOL showsWeekday;

/// 时间是否显示秒（HH:mm:ss / HH:mm），默认 YES；赋值后立即重绘，尺寸由 preferredContentSize 反映。
@property (nonatomic) BOOL showsSeconds;

/// 隐藏秒时是否让时与分之间的冒号按秒闪烁，默认 YES；关闭后冒号常亮，刷新回到每分钟一次。
@property (nonatomic) BOOL colonBlink;

/// 是否使用 12 小时制（hh:mm:ss + AM/PM），默认 NO（24 小时制）；赋值后立即重绘。
@property (nonatomic) BOOL uses12HourClock;

/// 12 小时制下 AM / PM 贴时间的左上角还是右上角，默认 NO（左上角）；赋值后立即重绘。
@property (nonatomic) BOOL ampmAtRight;

/// 提醒闪烁帧：YES 时整窗反相配色，默认 NO；赋值后立即重绘。
@property (nonatomic) BOOL flashing;

/// 自定义闪烁背景色；nil 时使用柔和的默认色。赋值后立即重绘。
@property (nonatomic, strong, nullable) NSColor *flashColor;

/// 背景亮度高于 WCAG 分界（0.179）时，窗口改用浅色外观与深色文字。
+ (BOOL)isLightBackgroundColor:(NSColor *)color;

/// 默认闪烁背景色（柔和暗绿）。
+ (NSColor *)defaultFlashColor;

/// 依据当前时区标签与字体计算出的紧凑窗口内容尺寸。
- (NSSize)preferredContentSize;

/// 每秒调用：显示秒时整体重绘；隐藏秒时只重绘冒号区域使其按秒闪烁（跨分钟时整体重绘）。
- (void)refreshForSecondTick;

@end

NS_ASSUME_NONNULL_END
