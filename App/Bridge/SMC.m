//
//  SMC.m
//  MacFanCtrl
//
//  AppleSMC 用户态访问 (Apple Silicon 协议)。
//
//  和经典 Intel SMC 协议相比，关键差异：
//    1. 服务类是 "AppleSMCKeysEndpoint"，不是 "AppleSMC"
//    2. 命令字（data8）：
//         cmd=9  GET_KEYINFO    返回 dataSize / dataType / dataAttributes
//         cmd=7  READ_VALUE     返回实际数据（需要授权）
//         cmd=8  WRITE_VALUE
//    3. 在未取得 SMC 读特权的进程中，cmd=7 仍返回 result=0x00 但 bytes 全 0。
//       本工程通过 root 特权 Helper（M4）来真正取数；主 App 用本类做元数据探测、
//       以及在 Helper 不可用时给出降级显示。
//

#import "SMC.h"
#import <IOKit/IOKitLib.h>
#import <mach/mach.h>

#pragma mark - SMC Param Struct (80 字节)

typedef struct {
    char  major;
    char  minor;
    char  build;
    char  reserved[1];
    UInt16 release;
} SMCKeyData_vers_t;

typedef struct {
    UInt16 version;
    UInt16 length;
    UInt32 cpuPLimit;
    UInt32 gpuPLimit;
    UInt32 memPLimit;
} SMCKeyData_pLimitData_t;

typedef struct {
    UInt32 dataSize;
    UInt32 dataType;
    UInt8  dataAttributes;
} SMCKeyData_keyInfo_t;

typedef struct {
    UInt32                  key;
    SMCKeyData_vers_t       vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t    keyInfo;
    UInt8                   result;
    UInt8                   status;
    UInt8                   data8;
    UInt32                  data32;       // C 自然对齐会在此前后插入填充，整体恰好 80 字节
    UInt8                   bytes[32];
} SMCParamStruct;

_Static_assert(sizeof(SMCParamStruct) == 80, "SMCParamStruct must be exactly 80 bytes");

enum {
    kSMCHandleYPCEvent = 2,
};

enum {
    // Apple Silicon (macOS 26 / AppleSMCKeysEndpoint) 命令字。
    // 这些值在真机上枚举测试确认 —— Apple 在 Apple Silicon 上把 Intel 时代的
    // 命令字重新洗牌了：
    //
    //               Intel     Apple Silicon
    //   READ_VALUE    9   →        5
    //   WRITE_VALUE   8   →        6
    //   GET_KEYINFO   5   →        9
    //
    //   流程：先 cmd=9 取元数据 → 再 cmd=5 读值，或 cmd=6 写值
    kSMCCommandReadValue   = 5,
    kSMCCommandWriteValue  = 6,
    kSMCCommandGetKeyInfo  = 9,
};

NSString * const SMCErrorDomain = @"com.zhujun.macfanctrl.SMCErrorDomain";

#pragma mark - 工具

static UInt32 FourCCFromString(NSString *str) {
    char b[5] = {0};
    NSData *d = [str dataUsingEncoding:NSASCIIStringEncoding];
    NSUInteger n = MIN((NSUInteger)4, d.length);
    [d getBytes:b length:n];
    // 不足 4 字符补空格，避免内核拒绝
    for (NSUInteger i = n; i < 4; i++) b[i] = ' ';
    return ((UInt32)(UInt8)b[0] << 24)
         | ((UInt32)(UInt8)b[1] << 16)
         | ((UInt32)(UInt8)b[2] <<  8)
         | ((UInt32)(UInt8)b[3]);
}

static NSString *StringFromFourCC(UInt32 cc) {
    char b[5] = {
        (char)((cc >> 24) & 0xff),
        (char)((cc >> 16) & 0xff),
        (char)((cc >>  8) & 0xff),
        (char)((cc      ) & 0xff),
        0,
    };
    return [NSString stringWithUTF8String:b];
}

#pragma mark - SMCValue

@implementation SMCValue
- (instancetype)initWithType:(NSString *)type data:(NSData *)data {
    self = [super init];
    if (self) {
        _type = [type copy];
        _data = [data copy];
    }
    return self;
}

+ (instancetype)flt32:(float)value {
    NSData *d = [NSData dataWithBytes:&value length:sizeof(float)];   // 本机 LE
    return [[SMCValue alloc] initWithType:@"flt " data:d];
}

+ (instancetype)ui8:(uint8_t)value {
    NSData *d = [NSData dataWithBytes:&value length:1];
    return [[SMCValue alloc] initWithType:@"ui8 " data:d];
}

+ (instancetype)ui16BE:(uint16_t)value {
    uint8_t b[2] = { (uint8_t)((value >> 8) & 0xff), (uint8_t)(value & 0xff) };
    NSData *d = [NSData dataWithBytes:b length:2];
    return [[SMCValue alloc] initWithType:@"ui16" data:d];
}

- (double)asDouble {
    if (_data.length == 0) return NAN;
    const uint8_t *b = (const uint8_t *)_data.bytes;
    NSUInteger n = _data.length;

    // "flt " — 4 字节 Float32 (LE)
    if ([_type isEqualToString:@"flt "] && n >= 4) {
        float v;
        memcpy(&v, b, sizeof(float));
        return (double)v;
    }
    // "fpe2" — UInt16 BE，2 位小数（值 = raw / 4），用于 Intel 老协议
    if ([_type isEqualToString:@"fpe2"] && n >= 2) {
        uint16_t raw = ((uint16_t)b[0] << 8) | b[1];
        return (double)(raw >> 2) + (raw & 0x3) / 4.0;
    }
    // "fp78" — UInt16 BE，8 位小数
    if ([_type isEqualToString:@"fp78"] && n >= 2) {
        int16_t raw = (int16_t)(((uint16_t)b[0] << 8) | b[1]);
        return (double)raw / 256.0;
    }
    // 无符号整数
    if ([_type isEqualToString:@"ui8 "] && n >= 1) return (double)b[0];
    if ([_type isEqualToString:@"ui16"] && n >= 2) return (double)(((uint16_t)b[0] << 8) | b[1]);
    if ([_type isEqualToString:@"ui32"] && n >= 4)
        return (double)(((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16)
                      | ((uint32_t)b[2] <<  8) | ((uint32_t)b[3]));
    // 有符号
    if ([_type isEqualToString:@"si8 "] && n >= 1) return (double)(int8_t)b[0];
    if ([_type isEqualToString:@"si16"] && n >= 2) return (double)(int16_t)(((uint16_t)b[0] << 8) | b[1]);

    return NAN;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<SMCValue type=%@ size=%lu raw=%@>",
            _type, (unsigned long)_data.length, _data];
}
@end

#pragma mark - SMC

@implementation SMC {
    io_connect_t  _connection;
    dispatch_queue_t _queue;
}

+ (instancetype)shared {
    static SMC *sharedInstance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[SMC alloc] init];
    });
    return sharedInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _connection = 0;
        _queue = dispatch_queue_create("MacFanCtrl.SMC", DISPATCH_QUEUE_SERIAL);
    }
    return self;
}

- (BOOL)isConnected {
    return _connection != 0;
}

- (int)open {
    __block kern_return_t result = KERN_SUCCESS;
    dispatch_sync(_queue, ^{
        if (self->_connection != 0) {
            result = KERN_SUCCESS;
            return;
        }
        // Apple Silicon 的服务类名
        io_service_t service = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMCKeysEndpoint"));
        if (service == IO_OBJECT_NULL) {
            // 旧 Intel Mac 上回退到 "AppleSMC"
            service = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMC"));
        }
        if (service == IO_OBJECT_NULL) {
            result = kIOReturnNotFound;
            return;
        }
        result = IOServiceOpen(service, mach_task_self(), 0, &self->_connection);
        IOObjectRelease(service);
    });
    return (int)result;
}

- (void)close {
    dispatch_sync(_queue, ^{
        if (self->_connection != 0) {
            IOServiceClose(self->_connection);
            self->_connection = 0;
        }
    });
}

- (nullable SMCValue *)readKey:(NSString *)key error:(NSError * _Nullable * _Nullable)error {
    if (key.length < 1 || key.length > 4) {
        if (error) {
            *error = [NSError errorWithDomain:SMCErrorDomain code:-1
                userInfo:@{NSLocalizedDescriptionKey: @"SMC key must be 1-4 characters"}];
        }
        return nil;
    }

    __block SMCValue *result = nil;
    __block NSError *err = nil;

    dispatch_sync(_queue, ^{
        if (self->_connection == 0) {
            kern_return_t kr = [self _openLocked];
            if (kr != KERN_SUCCESS) {
                err = [self _errorFromKR:kr key:key stage:@"open"];
                return;
            }
        }

        UInt32 fourCC = FourCCFromString(key);

        // 阶段 1：GET_KEYINFO，拿到 dataSize / dataType
        SMCParamStruct input  = {0};
        SMCParamStruct output = {0};
        input.key   = fourCC;
        input.data8 = kSMCCommandGetKeyInfo;

        size_t outputSize = sizeof(output);
        kern_return_t kr = IOConnectCallStructMethod(self->_connection,
                                                     kSMCHandleYPCEvent,
                                                     &input,  sizeof(input),
                                                     &output, &outputSize);
        if (kr != KERN_SUCCESS) {
            err = [self _errorFromKR:kr key:key stage:@"keyinfo"];
            return;
        }
        if (output.result != 0) {
            err = [self _errorWithResult:output.result key:key stage:@"keyinfo"];
            return;
        }

        UInt32 dataSize = output.keyInfo.dataSize;
        UInt32 dataType = output.keyInfo.dataType;
        if (dataSize == 0 || dataSize > sizeof(output.bytes)) {
            err = [NSError errorWithDomain:SMCErrorDomain code:-2
                userInfo:@{NSLocalizedDescriptionKey:
                           [NSString stringWithFormat:@"Bad dataSize=%u for key %@", dataSize, key]}];
            return;
        }

        // 阶段 2：READ_VALUE，把数据读回
        memset(&input,  0, sizeof(input));
        memset(&output, 0, sizeof(output));
        input.key                   = fourCC;
        input.keyInfo.dataSize      = dataSize;
        input.keyInfo.dataType      = dataType;
        input.data8                 = kSMCCommandReadValue;

        outputSize = sizeof(output);
        kr = IOConnectCallStructMethod(self->_connection,
                                       kSMCHandleYPCEvent,
                                       &input,  sizeof(input),
                                       &output, &outputSize);
        if (kr != KERN_SUCCESS) {
            err = [self _errorFromKR:kr key:key stage:@"read"];
            return;
        }
        if (output.result != 0) {
            err = [self _errorWithResult:output.result key:key stage:@"read"];
            return;
        }

        NSData *data = [NSData dataWithBytes:output.bytes length:dataSize];
        NSString *type = StringFromFourCC(dataType);
        result = [[SMCValue alloc] initWithType:type data:data];
    });

    if (!result && error) {
        *error = err;
    }
    return result;
}

- (nullable SMCValue *)keyInfo:(NSString *)key error:(NSError * _Nullable * _Nullable)error {
    if (key.length < 1 || key.length > 4) {
        if (error) {
            *error = [NSError errorWithDomain:SMCErrorDomain code:-1
                userInfo:@{NSLocalizedDescriptionKey: @"SMC key must be 1-4 characters"}];
        }
        return nil;
    }

    __block SMCValue *result = nil;
    __block NSError *err = nil;

    dispatch_sync(_queue, ^{
        if (self->_connection == 0) {
            kern_return_t kr = [self _openLocked];
            if (kr != KERN_SUCCESS) {
                err = [self _errorFromKR:kr key:key stage:@"open"];
                return;
            }
        }

        SMCParamStruct input  = {0};
        SMCParamStruct output = {0};
        input.key   = FourCCFromString(key);
        input.data8 = kSMCCommandGetKeyInfo;

        size_t outputSize = sizeof(output);
        kern_return_t kr = IOConnectCallStructMethod(self->_connection,
                                                     kSMCHandleYPCEvent,
                                                     &input,  sizeof(input),
                                                     &output, &outputSize);
        if (kr != KERN_SUCCESS) {
            err = [self _errorFromKR:kr key:key stage:@"keyinfo"];
            return;
        }
        if (output.result != 0) {
            err = [self _errorWithResult:output.result key:key stage:@"keyinfo"];
            return;
        }
        NSString *type = StringFromFourCC(output.keyInfo.dataType);
        result = [[SMCValue alloc] initWithType:type data:[NSData data]];
    });

    if (!result && error) *error = err;
    return result;
}

- (BOOL)writeKey:(NSString *)key value:(SMCValue *)value error:(NSError * _Nullable * _Nullable)error {
    if (key.length < 1 || key.length > 4) {
        if (error) {
            *error = [NSError errorWithDomain:SMCErrorDomain code:-1
                userInfo:@{NSLocalizedDescriptionKey: @"SMC key must be 1-4 characters"}];
        }
        return NO;
    }
    if (value.data.length == 0 || value.data.length > 32) {
        if (error) {
            *error = [NSError errorWithDomain:SMCErrorDomain code:-2
                userInfo:@{NSLocalizedDescriptionKey:
                           [NSString stringWithFormat:@"Bad data size %lu for key %@",
                            (unsigned long)value.data.length, key]}];
        }
        return NO;
    }

    __block BOOL ok = NO;
    __block NSError *err = nil;

    dispatch_sync(_queue, ^{
        if (self->_connection == 0) {
            kern_return_t kr = [self _openLocked];
            if (kr != KERN_SUCCESS) {
                err = [self _errorFromKR:kr key:key stage:@"open"];
                return;
            }
        }

        SMCParamStruct input  = {0};
        SMCParamStruct output = {0};
        input.key                   = FourCCFromString(key);
        input.keyInfo.dataSize      = (UInt32)value.data.length;
        input.keyInfo.dataType      = FourCCFromString(value.type);
        input.data8                 = kSMCCommandWriteValue;
        memcpy(input.bytes, value.data.bytes, value.data.length);

        size_t outputSize = sizeof(output);
        kern_return_t kr = IOConnectCallStructMethod(self->_connection,
                                                     kSMCHandleYPCEvent,
                                                     &input,  sizeof(input),
                                                     &output, &outputSize);
        if (kr != KERN_SUCCESS) {
            err = [self _errorFromKR:kr key:key stage:@"write"];
            return;
        }
        if (output.result != 0) {
            err = [self _errorWithResult:output.result key:key stage:@"write"];
            return;
        }
        ok = YES;
    });

    if (!ok && error) *error = err;
    return ok;
}

// MARK: - 内部

- (kern_return_t)_openLocked {
    io_service_t service = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMCKeysEndpoint"));
    if (service == IO_OBJECT_NULL) {
        service = IOServiceGetMatchingService(0, IOServiceMatching("AppleSMC"));
    }
    if (service == IO_OBJECT_NULL) return kIOReturnNotFound;
    kern_return_t kr = IOServiceOpen(service, mach_task_self(), 0, &_connection);
    IOObjectRelease(service);
    return kr;
}

- (NSError *)_errorFromKR:(kern_return_t)kr key:(NSString *)key stage:(NSString *)stage {
    return [NSError errorWithDomain:SMCErrorDomain code:(NSInteger)kr userInfo:@{
        NSLocalizedDescriptionKey: [NSString stringWithFormat:
            @"SMC %@ for key %@ failed: kr=0x%x", stage, key, kr]
    }];
}

- (NSError *)_errorWithResult:(UInt8)resultCode key:(NSString *)key stage:(NSString *)stage {
    NSString *reason;
    switch (resultCode) {
        case 0x84: reason = @"key not found"; break;        // 比较常见：键名不存在
        case 0x85: reason = @"key not readable"; break;
        case 0x86: reason = @"key not writable"; break;
        default:   reason = [NSString stringWithFormat:@"smc result=0x%02x", resultCode]; break;
    }
    return [NSError errorWithDomain:SMCErrorDomain code:(NSInteger)resultCode userInfo:@{
        NSLocalizedDescriptionKey: [NSString stringWithFormat:
            @"SMC %@ for key %@: %@", stage, key, reason]
    }];
}

- (void)dealloc {
    if (_connection) {
        IOServiceClose(_connection);
        _connection = 0;
    }
}

@end
