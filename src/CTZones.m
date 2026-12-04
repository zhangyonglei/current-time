#import "CTZones.h"

static NSString *CTTrim(NSString *s) {
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@implementation CTZone

- (instancetype)initWithLabel:(NSString *)label
                   identifier:(NSString *)identifier
                     timeZone:(NSTimeZone *)timeZone {
    self = [super init];
    if (self) {
        _label = [label copy];
        _identifier = [identifier copy];
        _timeZone = timeZone;
    }
    return self;
}

+ (NSArray<CTZone *> *)zonesFromFile:(NSString *)path {
    NSString *text = [NSString stringWithContentsOfFile:path
                                               encoding:NSUTF8StringEncoding
                                                  error:NULL];
    if (text.length == 0) {
        return @[];
    }

    NSMutableArray<CTZone *> *zones = [NSMutableArray array];
    for (NSString *rawLine in [text componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]]) {
        NSString *line = CTTrim(rawLine);
        if (line.length == 0 || [line hasPrefix:@"#"]) {
            continue;
        }

        NSRange eq = [line rangeOfString:@"="];
        if (eq.location == NSNotFound) {
            continue;
        }

        NSString *label = CTTrim([line substringToIndex:eq.location]);
        NSString *identifier = CTTrim([line substringFromIndex:eq.location + 1]);
        if (label.length == 0 || identifier.length == 0) {
            continue;
        }

        NSTimeZone *tz = [NSTimeZone timeZoneWithName:identifier];
        if (tz == nil) {
            continue;
        }
        [zones addObject:[[CTZone alloc] initWithLabel:[label uppercaseString]
                                            identifier:identifier
                                              timeZone:tz]];
    }
    return zones;
}

+ (NSArray<CTZone *> *)defaultZones {
    NSArray<NSArray<NSString *> *> *specs = @[
        @[ @"CST", @"Asia/Shanghai" ],
        @[ @"UTC", @"UTC" ],
        @[ @"GMT", @"Europe/London" ],
        @[ @"PST", @"America/Los_Angeles" ],
    ];

    NSMutableArray<CTZone *> *zones = [NSMutableArray arrayWithCapacity:specs.count];
    for (NSArray<NSString *> *spec in specs) {
        NSTimeZone *tz = [NSTimeZone timeZoneWithName:spec[1]];
        if (tz) {
            [zones addObject:[[CTZone alloc] initWithLabel:spec[0]
                                                identifier:spec[1]
                                                  timeZone:tz]];
        }
    }
    return zones;
}

+ (BOOL)writeDefaultConfigToPath:(NSString *)path {
    NSString *body =
        @"# Current Time 时区配置\n"
        @"# 格式：显示标签 = 时区标识符（标识符列表见 /usr/share/zoneinfo）\n"
        @"# 支持以 # 开头的注释行；保存后程序会在 1 秒内自动重载。\n"
        @"\n"
        @"CST = Asia/Shanghai\n"
        @"UTC = UTC\n"
        @"GMT = Europe/London\n"
        @"PST = America/Los_Angeles\n";
    return [body writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

@end
