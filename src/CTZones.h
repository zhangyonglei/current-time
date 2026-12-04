#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 一行时区配置：label 为界面显示标签（如 CST），timeZone 为系统时区对象。
@interface CTZone : NSObject

@property (nonatomic, copy, readonly) NSString *label;
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, strong, readonly) NSTimeZone *timeZone;

- (instancetype)initWithLabel:(NSString *)label
                   identifier:(NSString *)identifier
                     timeZone:(NSTimeZone *)timeZone NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// 解析 "标签 = 时区标识符" 配置；无有效条目时返回空数组。
+ (NSArray<CTZone *> *)zonesFromFile:(NSString *)path;

/// 内置默认配置：CST / UTC / GMT / PST。
+ (NSArray<CTZone *> *)defaultZones;

/// 写入带注释的默认配置文件，返回是否成功。
+ (BOOL)writeDefaultConfigToPath:(NSString *)path;

@end

NS_ASSUME_NONNULL_END
