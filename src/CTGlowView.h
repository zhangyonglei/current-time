#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// 窗口外沿光晕：四周留出透明边距，围绕内部窗口轮廓画向外渐隐的彩色光带。
@interface CTGlowView : NSView

/// 光晕颜色，默认柔和暗绿（与默认闪烁底色一致）；赋值后立即重绘。
@property (nonatomic, strong) NSColor *glowColor;

/// 光晕在窗口外额外占据的边距（点）。
+ (CGFloat)glowMargin;

@end

NS_ASSUME_NONNULL_END
