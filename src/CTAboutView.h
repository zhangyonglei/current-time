#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// 自绘关于窗口：图标、版本、编译时间、作者与版权，风格与主界面一致。
@interface CTAboutView : NSView
- (void)cancelOperation:(nullable id)sender;
@end

NS_ASSUME_NONNULL_END
