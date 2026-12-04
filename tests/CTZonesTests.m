#import <Foundation/Foundation.h>

#import "CTZones.h"

static NSUInteger gFailures = 0;

static void Check(BOOL condition, NSString *message) {
    if (!condition) {
        gFailures++;
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
    } else {
        printf("ok: %s\n", message.UTF8String);
    }
}

int main(void) {
    @autoreleasepool {
        NSString *dir = NSTemporaryDirectory();
        NSString *path = [dir stringByAppendingPathComponent:@"ct-zones-test.conf"];
        NSString *sample =
            @"# 注释行应被忽略\n"
            @"\n"
            @"cst = Asia/Shanghai\n"
            @"  UTC   =   UTC  \n"
            @"BAD =\n"
            @"NOPE = Mars/Olympus\n"
            @"GMT = Europe/London\n";
        [sample writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];

        NSArray<CTZone *> *zones = [CTZone zonesFromFile:path];
        Check(zones.count == 3, @"忽略注释、空行、非法条目，仅保留 3 条有效配置");
        Check([zones[0].label isEqualToString:@"CST"], @"标签统一转大写（cst -> CST）");
        Check([zones[0].timeZone.name isEqualToString:@"Asia/Shanghai"], @"时区标识符映射正确");
        Check([zones[2].label isEqualToString:@"GMT"], @"保留配置顺序");

        Check([CTZone zonesFromFile:@"/nonexistent/zones.conf"].count == 0,
              @"配置文件缺失时返回空数组");

        NSArray<CTZone *> *defaults = [CTZone defaultZones];
        Check(defaults.count == 4, @"内置默认时区为 4 条");
        NSMutableArray<NSString *> *labels = [NSMutableArray array];
        for (CTZone *zone in defaults) {
            [labels addObject:zone.label];
        }
        Check([labels isEqualToArray:@[ @"CST", @"UTC", @"GMT", @"PST" ]],
              @"默认标签顺序为 CST/UTC/GMT/PST");

        NSString *written = [dir stringByAppendingPathComponent:@"ct-zones-default.conf"];
        Check([CTZone writeDefaultConfigToPath:written], @"可写出默认配置");
        Check([CTZone zonesFromFile:written].count == 4, @"写出的默认配置可被解析回 4 条");

        [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
        [[NSFileManager defaultManager] removeItemAtPath:written error:NULL];
    }

    if (gFailures > 0) {
        fprintf(stderr, "%lu checks failed\n", (unsigned long)gFailures);
        return 1;
    }
    printf("all checks passed\n");
    return 0;
}
