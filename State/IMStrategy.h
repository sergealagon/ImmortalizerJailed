#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, IMStrategy) {
    IMStrategyAuto = 0,
    IMStrategyAppAudio,
    IMStrategySilentAudio,
    IMStrategyPiP,
    IMStrategyLocation,
    // Value 5 was Bluetooth. Keep the saved values for the remaining strategies.
    IMStrategyBackgroundTask = 6,
    IMStrategyNone,
};

static inline IMStrategy IMPreferredStrategyFromStoredValue(NSInteger value) {
    if ((value >= IMStrategyAuto && value <= IMStrategyLocation) || value == IMStrategyBackgroundTask) {
        return (IMStrategy)value;
    }
    return IMStrategyAuto;
}

