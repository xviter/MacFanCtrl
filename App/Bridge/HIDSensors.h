//
//  HIDSensors.h
//  MacFanCtrl
//
//  Apple Silicon 温度传感器读取封装。
//  使用 IOKit 的 IOHIDEventSystemClient 私有接口枚举温度类传感器。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 单次温度采样结果。
@interface HIDSensorReading : NSObject
@property (nonatomic, copy)   NSString *name;        ///< 系统报告的传感器名（如 "pACC MTR Temp Sensor0"）
@property (nonatomic, assign) double   temperature;  ///< 摄氏度
@end

/// 包装 IOHIDEventSystemClient 的传感器读取器。
/// 线程不安全；建议在固定串行队列上调用。
@interface HIDSensors : NSObject

/// 默认匹配「温度类」传感器（PrimaryUsagePage=0xff00, PrimaryUsage=0x0005）。
- (instancetype)init;

/// 读取一次所有温度传感器；连接异常时返回空数组。
- (NSArray<HIDSensorReading *> *)readAll;

@end

NS_ASSUME_NONNULL_END
