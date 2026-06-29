//
//  SMC.h
//  MacFanCtrl
//
//  AppleSMC 用户态封装。M3 只用读接口；M5 加写接口。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 单个 SMC 键的取值。type 是 4 字符 FourCC（如 "flt "、"fpe2"、"ui8 "）。
@interface SMCValue : NSObject
@property (nonatomic, copy)   NSString *type;      ///< FourCC，如 "flt " / "fpe2" / "ui8 "
@property (nonatomic, copy)   NSData   *data;      ///< 原始字节
- (instancetype)initWithType:(NSString *)type data:(NSData *)data;

/// 把 data 解码为 double。仅支持 SMC 常见类型；不识别时返回 NaN。
- (double)asDouble;

/// 便捷构造：把 float32 编码为 "flt " 类型（小端）。
+ (instancetype)flt32:(float)value;
/// 便捷构造：把 ui8 编码为 "ui8 " 类型。
+ (instancetype)ui8:(uint8_t)value;
/// 便捷构造：把 ui16 编码为 "ui16" 类型（大端，与 SMC 旧协议一致）。
+ (instancetype)ui16BE:(uint16_t)value;
@end

/// AppleSMC 客户端单例。所有方法线程安全（内部用 dispatch_queue 串行化）。
@interface SMC : NSObject

/// 全局单例。
+ (instancetype)shared;

/// 是否已连接到 AppleSMC。
@property (nonatomic, readonly) BOOL isConnected;

/// 打开连接（懒加载也会调用）。返回 0 成功，否则为 IOKit kern_return_t。
- (int)open;

/// 关闭连接（一般无需手动调用）。
- (void)close;

/// 读取一个 4 字符 SMC 键。失败返回 nil，error 包含 kern_return_t 与错误码。
- (nullable SMCValue *)readKey:(NSString *)key error:(NSError * _Nullable * _Nullable)error;

/// 仅获取 SMC 键的元数据（dataSize / dataType / attributes），不需要数值读权限。
/// 用于探测某个键是否存在（如 F0Ac 表示风扇 0 存在）。
/// 返回的 SMCValue 的 type 有效但 data 为空。
- (nullable SMCValue *)keyInfo:(NSString *)key error:(NSError * _Nullable * _Nullable)error;

/// 写入一个 4 字符 SMC 键。需要 root 特权（普通用户态写入会被内核拒绝）。
/// 调用方应保证 `value.data.length` 与该键内核期望的 dataSize 一致。
- (BOOL)writeKey:(NSString *)key value:(SMCValue *)value error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
