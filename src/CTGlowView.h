#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, CTGlowStyle) {
    CTGlowStyleWindowEdge = 0,
    CTGlowStyleScreenEdge = 1,
};

typedef NS_ENUM(NSInteger, CTGlowEdge) {
    CTGlowEdgeTop = 0,
    CTGlowEdgeBottom = 1,
    CTGlowEdgeLeft = 2,
    CTGlowEdgeRight = 3,
};

/// 光晕视图：窗口外沿模式在四周留边距围绕窗口轮廓画光带；屏幕边缘模式在边条内由外向内渐隐。
@interface CTGlowView : NSView

/// 光晕颜色，默认柔和暗绿（与默认闪烁底色一致）；赋值后立即重绘。
@property (nonatomic, strong) NSColor *glowColor;

/// 绘制模式，默认窗口外沿。
@property (nonatomic) CTGlowStyle style;

/// 屏幕边缘模式下这条边条对应的屏幕边；其他模式忽略。
@property (nonatomic) CTGlowEdge screenEdge;

/// 窗口外沿模式在窗口外额外占据的边距（点）。
+ (CGFloat)glowMargin;

/// 屏幕边缘模式光晕向内延伸的深度（点）。
+ (CGFloat)screenGlowDepth;

@end

/// 屏幕四边向内的光晕：用四条透明边条窗口绘制，点击穿透，只在闪烁帧出现。
@interface CTScreenGlow : NSObject

/// 光晕颜色，默认柔和暗绿；赋值后立即更新已创建的边条。
@property (nonatomic, strong) NSColor *glowColor;

/// 在指定屏幕上显示（nil 时用主屏）。
- (void)showOnScreen:(nullable NSScreen *)screen;

/// 窗口移到别的屏幕时重排边条；未显示时忽略。
- (void)updateForScreen:(nullable NSScreen *)screen;

- (void)hide;

@end

NS_ASSUME_NONNULL_END
