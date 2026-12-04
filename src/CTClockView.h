#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@class CTZone;

@interface CTClockView : NSView

/// 时区列表；赋值后立即重绘。
@property (nonatomic, copy) NSArray<CTZone *> *zones;

/// 依据当前时区标签与字体计算出的紧凑窗口内容尺寸。
- (NSSize)preferredContentSize;

@end

NS_ASSUME_NONNULL_END
