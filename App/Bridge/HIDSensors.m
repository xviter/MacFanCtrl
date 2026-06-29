//
//  HIDSensors.m
//  MacFanCtrl
//
//  通过 IOHIDEventSystemClient 私有 API 读取 Apple Silicon 上的温度类传感器。
//
//  设计参考：
//    - asitop (Python) 使用同样的 PrimaryUsagePage=0xff00 / PrimaryUsage=0x5 匹配
//    - macOS HIDPage 0xff00 是 AppleVendor 私有页，0x0005 是温度
//
//  这些 API 是私有的：不能上架 Mac App Store；签名时不要开启 sandbox。
//

#import "HIDSensors.h"

#pragma mark - Private IOKit / HIDEventSystem declarations

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient     *IOHIDServiceClientRef;
typedef struct __IOHIDEvent             *IOHIDEventRef;

// 这些符号在 IOKit.framework 中以私有形式提供
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int  IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef matching);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);

extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service,
                                                 int64_t type,
                                                 int32_t options,
                                                 int64_t timestamp);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

// kIOHIDEventTypeTemperature = 15
// IOHIDEventFieldBase(type)  = (type << 16)
static const int64_t kHIDEventTypeTemperature        = 15;
static const int32_t kHIDEventFieldTemperatureValue  = 15 << 16;

// HID Usage Page / Usage 编码
static const int kAppleVendorUsagePage = 0xff00;
static const int kAppleUsageTemperature = 0x0005;

#pragma mark - HIDSensorReading

@implementation HIDSensorReading
@end

#pragma mark - HIDSensors

@implementation HIDSensors {
    IOHIDEventSystemClientRef _client;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    _client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (_client == NULL) {
        return self; // readAll 将返回空数组
    }

    NSDictionary *matching = @{
        @"PrimaryUsagePage": @(kAppleVendorUsagePage),
        @"PrimaryUsage":     @(kAppleUsageTemperature),
    };
    IOHIDEventSystemClientSetMatching(_client, (__bridge CFDictionaryRef)matching);
    return self;
}

- (void)dealloc {
    if (_client) {
        CFRelease(_client);
        _client = NULL;
    }
}

- (NSArray<HIDSensorReading *> *)readAll {
    if (_client == NULL) {
        return @[];
    }

    CFArrayRef services = IOHIDEventSystemClientCopyServices(_client);
    if (services == NULL) {
        return @[];
    }

    NSMutableArray<HIDSensorReading *> *results = [NSMutableArray array];
    CFIndex count = CFArrayGetCount(services);
    for (CFIndex i = 0; i < count; i++) {
        IOHIDServiceClientRef service = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        if (service == NULL) continue;

        CFStringRef nameRef = (CFStringRef)IOHIDServiceClientCopyProperty(service, CFSTR("Product"));
        if (nameRef == NULL) {
            continue;
        }

        IOHIDEventRef event = IOHIDServiceClientCopyEvent(service,
                                                          kHIDEventTypeTemperature,
                                                          0,
                                                          0);
        if (event != NULL) {
            double temp = IOHIDEventGetFloatValue(event, kHIDEventFieldTemperatureValue);
            // 过滤明显异常值：常温下温度多在 -40..200 之间，超出此范围视为无效
            if (temp > -40.0 && temp < 200.0) {
                HIDSensorReading *reading = [[HIDSensorReading alloc] init];
                reading.name = (__bridge NSString *)nameRef;
                reading.temperature = temp;
                [results addObject:reading];
            }
            CFRelease(event);
        }
        CFRelease(nameRef);
    }
    CFRelease(services);
    return results;
}

@end
