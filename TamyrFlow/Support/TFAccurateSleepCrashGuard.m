#import "TFAccurateSleepCrashGuard.h"

#import <objc/runtime.h>
#import <stdatomic.h>
#import <string.h>
#import <VeepooBleSDK/VPAccurateSleepModel.h>
#import <VeepooBleSDK/VPPeripheralManage.h>

/*
 Client crashes after connect while Veepoo parses inbound BLE day dumps:

 - build 3/4: -[__NSCFString year] in VPAccurateSleepModel
 - build 5:   EXC_BAD_ACCESS inside characteristic callback
 - build 6:   -[NSTaggedPointerString hour] (same BLE path — sleep drop was not enough)

 Strategy:
 1) Drop all known one-day dump handlers (sleep / HRV / oxygen / daily / 5-min / temperature).
 2) Wrap peripheral:didUpdateValueForCharacteristic:error: in @try/@catch so any remaining
    NSException from Veepoo parsers is swallowed instead of aborting the app.
 3) A controlled DEBUG test may temporarily forward only the accurate-sleep path,
    and only while every NSString(Time) method is present. HRV and the other
    day-dump handlers stay dropped. The gate is closed again when the test ends.

 Live tests (heart / SpO2 / temp / BP) and realtime GetStepData stay intact — they use
 other SDK entry points, not these day-dump handlers.
*/

typedef void (*TFDidUpdateValueIMP)(id, SEL, id, id, id);
typedef id (*TFAccurateSleepFactoryIMP)(id, SEL, NSData *, NSInteger, NSInteger);
/// SDK encoding of +handleAccurateSleepData:sleepTimes:dayNumber:deviceMac:sleepType:
/// is v56@0:8@16q24q32@40q48. sleepTimes is NSInteger, not an object.
typedef void (*TFAccurateSleepDataIMP)(id, SEL, id, NSInteger, NSInteger, id, NSInteger);
typedef void (*TFAccurateModelIMP)(id, SEL, id, NSInteger);
typedef void (*TFOneDaySleepIMP)(id, SEL, id);

static TFDidUpdateValueIMP TFOriginalDidUpdateManage = NULL;
static TFDidUpdateValueIMP TFOriginalDidUpdateAdd = NULL;
static TFDidUpdateValueIMP TFOriginalDidUpdateBase = NULL;

#if !TAMYRFLOW_BETA
static TFAccurateSleepFactoryIMP TFOriginalAccurateSleepModelFactory = NULL;
static TFAccurateSleepDataIMP TFOriginalAccurateSleepData = NULL;
static TFAccurateModelIMP TFOriginalAccurateModel = NULL;
static TFOneDaySleepIMP TFOriginalHandleOneDayAllSleepData = NULL;
#endif
static TFOneDaySleepIMP TFOriginalHandleOneDayAllFiveMinuteData = NULL;
static TFOneDaySleepIMP TFOriginalHandleOneDayDailyData = NULL;

static atomic_bool TFControlledParseActive = false;

/// Counts which day handlers the SDK really called. Updated on the BLE queue, read on the main thread.
typedef NS_ENUM(NSUInteger, TFDayHandler) {
    TFDayHandlerDaily = 0,
    TFDayHandlerFiveMinute,
    TFDayHandlerTemperature,
    TFDayHandlerOxygen,
    TFDayHandlerHRV,
    TFDayHandlerOther,
    TFDayHandlerCount
};
static atomic_int TFForwardedPackets[TFDayHandlerCount];
static atomic_int TFDroppedPackets[TFDayHandlerCount];
static atomic_int TFParserExceptions[TFDayHandlerCount];

static TFDayHandler TFDayHandlerForSelector(SEL selector) {
    const char *name = sel_getName(selector);
    if (strcmp(name, "handleOneDayDailyData:") == 0) { return TFDayHandlerDaily; }
    if (strcmp(name, "handleOneDayAllFiveMinuteData:") == 0) { return TFDayHandlerFiveMinute; }
    if (strcmp(name, "handleOneDayTemperatureData:") == 0) { return TFDayHandlerTemperature; }
    if (strcmp(name, "handleOneDayOxygenData:") == 0) { return TFDayHandlerOxygen; }
    if (strcmp(name, "handleOneDayHRVData:") == 0) { return TFDayHandlerHRV; }
    return TFDayHandlerOther;
}

#pragma mark - NSString(Time) presence

static BOOL TFSelectorPresentOnNSString(NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSString *probe = @"";
    if (![probe respondsToSelector:selector]) {
        return NO;
    }
    return class_getInstanceMethod([NSString class], selector) != NULL;
}

BOOL TFNSStringTimeCategoryMethodsAvailable(void) {
    NSArray<NSString *> *names = @[
        @"year",
        @"month",
        @"day",
        @"hour",
        @"minute",
        @"changeTimeToMinute",
        @"differentValueWithOtherTime:",
        @"convertHexData"
    ];
    for (NSString *name in names) {
        if (!TFSelectorPresentOnNSString(name)) {
            return NO;
        }
    }
    return YES;
}

static BOOL TFShouldForwardAccurateSleepParse(void) {
    return atomic_load(&TFControlledParseActive) && TFNSStringTimeCategoryMethodsAvailable();
}

BOOL TFBeginControlledAccurateSleepParse(void) {
    if (!TFNSStringTimeCategoryMethodsAvailable()) {
        NSLog(@"[TamyrFlow] controlled sleep parse refused: NSString(Time) methods missing");
        return NO;
    }
#if TAMYRFLOW_BETA
    // Beta leaves the original sleep parser unswizzled. The gate only opens
    // the five-minute AllData handlers so the SDK can finish after sleep.
    if (TFOriginalHandleOneDayAllFiveMinuteData == NULL ||
        TFOriginalHandleOneDayDailyData == NULL) {
        NSLog(@"[TamyrFlow] controlled sleep parse refused: original AllData stage implementations missing");
        return NO;
    }
#else
    if (TFOriginalAccurateSleepModelFactory == NULL ||
        TFOriginalAccurateSleepData == NULL ||
        TFOriginalAccurateModel == NULL ||
        TFOriginalHandleOneDayAllSleepData == NULL ||
        TFOriginalHandleOneDayAllFiveMinuteData == NULL ||
        TFOriginalHandleOneDayDailyData == NULL) {
        NSLog(@"[TamyrFlow] controlled sleep parse refused: original AllData stage implementations missing");
        return NO;
    }
#endif
    atomic_store(&TFControlledParseActive, true);
    NSLog(@"[TamyrFlow] controlled sleep parse opened");
    return YES;
}

void TFEndControlledAccurateSleepParse(void) {
    if (atomic_exchange(&TFControlledParseActive, false)) {
        NSLog(@"[TamyrFlow] controlled sleep parse closed");
    }
}

BOOL TFIsControlledAccurateSleepParseActive(void) {
    return atomic_load(&TFControlledParseActive) ? YES : NO;
}

/// `void (id, SEL, id)`. An NSInteger argument declared as `id` crashes in objc_retain,
/// so the runtime encoding is compared before any handler is opened.
static BOOL TFTakesOneObject(Class cls, NSString *selectorName) {
    Method method = class_getInstanceMethod(cls, NSSelectorFromString(selectorName));
    if (method == NULL || method_getNumberOfArguments(method) != 3) {
        return NO;
    }
    char returnType[8] = {0};
    char argumentType[8] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    method_getArgumentType(method, 2, argumentType, sizeof(argumentType));
    return returnType[0] == 'v' && argumentType[0] == '@';
}

BOOL TFAllDataHandlerSignaturesMatch(void) {
    Class manageClass = [VPPeripheralManage class];
    for (NSString *name in @[@"handleOneDayAllSleepData:", @"handleOneDayAllFiveMinuteData:", @"handleOneDayDailyData:"]) {
        if (!TFTakesOneObject(manageClass, name)) {
            return NO;
        }
    }
    Method parser = class_getInstanceMethod(
        NSClassFromString(@"VPHandleDeviceDailyData"),
        NSSelectorFromString(@"handleOneDayDailyData:dayNumber:isCorver:protocolType:")
    );
    return parser != NULL && method_getNumberOfArguments(parser) == 6;
}

void TFResetDayHandlerCounters(void) {
    for (NSUInteger index = 0; index < TFDayHandlerCount; index++) {
        atomic_store(&TFForwardedPackets[index], 0);
        atomic_store(&TFDroppedPackets[index], 0);
        atomic_store(&TFParserExceptions[index], 0);
    }
}

NSString *TFDayHandlerReport(void) {
    NSArray<NSString *> *names = @[@"daily", @"fiveMinute", @"temperature", @"oxygen", @"hrv", @"other"];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSUInteger index = 0; index < TFDayHandlerCount; index++) {
        [parts addObject:[NSString stringWithFormat:@"%@=%d/%d/%d",
            names[index],
            atomic_load(&TFForwardedPackets[index]),
            atomic_load(&TFDroppedPackets[index]),
            atomic_load(&TFParserExceptions[index])]];
    }
    return [parts componentsJoinedByString:@" "];
}

NSInteger TFDayHandlerExceptionCount(void) {
    NSInteger total = 0;
    for (NSUInteger index = 0; index < TFDayHandlerCount; index++) {
        total += atomic_load(&TFParserExceptions[index]);
    }
    return total;
}

#pragma mark - Sleep stubs / gated forward

#if !TAMYRFLOW_BETA
static id TFDropAccurateSleepModelFactory(id self, SEL _cmd, NSData *data, NSInteger day, NSInteger type) {
    if (TFShouldForwardAccurateSleepParse() && TFOriginalAccurateSleepModelFactory) {
        @try {
            return TFOriginalAccurateSleepModelFactory(self, _cmd, data, day, type);
        } @catch (NSException *exception) {
            NSLog(
                @"[TamyrFlow] controlled sleep factory exception: %@ — %@",
                exception.name,
                exception.reason ?: @""
            );
            return nil;
        }
    }
    return nil;
}
#endif

static void TFDropPacket(id self, SEL _cmd, id arg) {
    (void)arg;
    atomic_fetch_add(&TFDroppedPackets[TFDayHandlerForSelector(_cmd)], 1);
    NSLog(@"[TamyrFlow] dropped Veepoo day-dump (%@) on %@", NSStringFromSelector(_cmd), NSStringFromClass([self class]));
}

static void TFForwardOneDayPacket(id self, SEL _cmd, id arg, TFOneDaySleepIMP original, NSString *label) {
    if (TFShouldForwardAccurateSleepParse() && original) {
        TFDayHandler handler = TFDayHandlerForSelector(_cmd);
        atomic_fetch_add(&TFForwardedPackets[handler], 1);
        @try {
            original(self, _cmd, arg);
        } @catch (NSException *exception) {
            atomic_fetch_add(&TFParserExceptions[handler], 1);
            NSLog(
                @"[TamyrFlow] controlled %@ exception: %@ — %@",
                label,
                exception.name,
                exception.reason ?: @""
            );
        }
        return;
    }
    TFDropPacket(self, _cmd, arg);
}

#if !TAMYRFLOW_BETA
static void TFGateOneDayAllSleepData(id self, SEL _cmd, id arg) {
    TFForwardOneDayPacket(self, _cmd, arg, TFOriginalHandleOneDayAllSleepData, @"handleOneDayAllSleepData");
}
#endif

/// Dropping these handlers stops AllData after sleep: the SDK advances only from
/// handleOneDayAllFiveMinuteData / handleOneDayDailyData to readDeviceFiveDataComplete.
/// Forward them only while the controlled parse gate is open. HRV stays dropped.
static void TFGateOneDayAllFiveMinuteData(id self, SEL _cmd, id arg) {
    TFForwardOneDayPacket(self, _cmd, arg, TFOriginalHandleOneDayAllFiveMinuteData, @"handleOneDayAllFiveMinuteData");
}

static void TFGateOneDayDailyData(id self, SEL _cmd, id arg) {
    TFForwardOneDayPacket(self, _cmd, arg, TFOriginalHandleOneDayDailyData, @"handleOneDayDailyData");
}

#if !TAMYRFLOW_BETA
static void TFDropAccurateSleepData(id self, SEL _cmd, id data, NSInteger sleepTimes, NSInteger dayNumber, id deviceMac, NSInteger sleepType) {
    if (TFShouldForwardAccurateSleepParse() && TFOriginalAccurateSleepData) {
        @try {
            TFOriginalAccurateSleepData(self, _cmd, data, sleepTimes, dayNumber, deviceMac, sleepType);
        } @catch (NSException *exception) {
            NSLog(
                @"[TamyrFlow] controlled handleAccurateSleepData exception: %@ — %@",
                exception.name,
                exception.reason ?: @""
            );
        }
        return;
    }
    (void)self; (void)_cmd; (void)data; (void)sleepTimes; (void)dayNumber; (void)deviceMac; (void)sleepType;
}

static void TFDropAccurateModel(id self, SEL _cmd, id model, NSInteger day) {
    if (TFShouldForwardAccurateSleepParse() && TFOriginalAccurateModel) {
        @try {
            TFOriginalAccurateModel(self, _cmd, model, day);
        } @catch (NSException *exception) {
            NSLog(
                @"[TamyrFlow] controlled handleAccurateModle exception: %@ — %@",
                exception.name,
                exception.reason ?: @""
            );
        }
        return;
    }
    (void)self; (void)_cmd; (void)model; (void)day;
}
#endif

#pragma mark - didUpdateValue wrappers

static void TFSafeDidUpdateManage(id self, SEL _cmd, id peripheral, id characteristic, id error) {
    @try {
        if (TFOriginalDidUpdateManage) {
            TFOriginalDidUpdateManage(self, _cmd, peripheral, characteristic, error);
        }
    } @catch (NSException *exception) {
        NSLog(
            @"[TamyrFlow] swallowed VPPeripheralManage characteristic exception: %@ — %@",
            exception.name,
            exception.reason ?: @""
        );
    }
}

static void TFSafeDidUpdateAdd(id self, SEL _cmd, id peripheral, id characteristic, id error) {
    @try {
        if (TFOriginalDidUpdateAdd) {
            TFOriginalDidUpdateAdd(self, _cmd, peripheral, characteristic, error);
        }
    } @catch (NSException *exception) {
        NSLog(
            @"[TamyrFlow] swallowed VPPeripheralAddManage characteristic exception: %@ — %@",
            exception.name,
            exception.reason ?: @""
        );
    }
}

static void TFSafeDidUpdateBase(id self, SEL _cmd, id peripheral, id characteristic, id error) {
    @try {
        if (TFOriginalDidUpdateBase) {
            TFOriginalDidUpdateBase(self, _cmd, peripheral, characteristic, error);
        }
    } @catch (NSException *exception) {
        NSLog(
            @"[TamyrFlow] swallowed VPPeripheralBaseManage characteristic exception: %@ — %@",
            exception.name,
            exception.reason ?: @""
        );
    }
}

#pragma mark - Install helpers

static BOOL TFReplaceInstanceIMP(Class cls, SEL sel, IMP newIMP, IMP *outOriginal) {
    if (cls == Nil || newIMP == NULL) { return NO; }
    Method method = class_getInstanceMethod(cls, sel);
    if (method == NULL) {
        NSLog(@"[TamyrFlow] instance method missing %@ / %@", NSStringFromSelector(sel), NSStringFromClass(cls));
        return NO;
    }
    IMP previous = method_setImplementation(method, newIMP);
    if (outOriginal) {
        *outOriginal = previous;
    }
    return YES;
}

static BOOL TFReplaceClassIMP(Class cls, SEL sel, IMP newIMP, IMP *outOriginal) {
    if (cls == Nil || newIMP == NULL) { return NO; }
    Class meta = object_getClass(cls);
    Method method = class_getInstanceMethod(meta, sel);
    if (method == NULL) {
        method = class_getClassMethod(cls, sel);
    }
    if (method == NULL) {
        NSLog(@"[TamyrFlow] class method missing %@ / %@", NSStringFromSelector(sel), NSStringFromClass(cls));
        return NO;
    }
    IMP previous = method_setImplementation(method, newIMP);
    if (outOriginal) {
        *outOriginal = previous;
    }
    return YES;
}

static void TFDropInstanceSelector(Class cls, SEL sel) {
    TFReplaceInstanceIMP(cls, sel, (IMP)TFDropPacket, NULL);
}

void TFInstallAccurateSleepCrashGuard(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        IMP previous = NULL;
#if TAMYRFLOW_BETA
        // Beta links NSString(Time) with -ObjC. Calling the original sleep parser
        // is the safe path. Do not swizzle these methods in Beta.
        NSLog(@"[TamyrFlow] Beta uses original Veepoo sleep parser");
#else
        // 1) Factory / private accurate-sleep handlers. Originals are kept for the gated DEBUG test.
        if (TFReplaceClassIMP(
            [VPAccurateSleepModel class],
            @selector(modelWithAccurateSleepData:dayNumber:sleepType:),
            (IMP)TFDropAccurateSleepModelFactory,
            &previous
        )) {
            TFOriginalAccurateSleepModelFactory = (TFAccurateSleepFactoryIMP)previous;
        }

        Class accurateHandler = NSClassFromString(@"VPHandleDeviceAccurateSleepData");
        previous = NULL;
        if (TFReplaceClassIMP(
            accurateHandler,
            NSSelectorFromString(@"handleAccurateSleepData:sleepTimes:dayNumber:deviceMac:sleepType:"),
            (IMP)TFDropAccurateSleepData,
            &previous
        )) {
            TFOriginalAccurateSleepData = (TFAccurateSleepDataIMP)previous;
        }
        previous = NULL;
        if (TFReplaceClassIMP(
            accurateHandler,
            NSSelectorFromString(@"handleAccurateModle:dayNumber:"),
            (IMP)TFDropAccurateModel,
            &previous
        )) {
            TFOriginalAccurateModel = (TFAccurateModelIMP)previous;
        }
#endif

        // 2) Sleep day-dump can be forwarded only during the controlled test.
        //    HRV and the other day-dump handlers stay dropped.
        Class manageClass = [VPPeripheralManage class];
#if !TAMYRFLOW_BETA
        previous = NULL;
        if (TFReplaceInstanceIMP(
            manageClass,
            NSSelectorFromString(@"handleOneDayAllSleepData:"),
            (IMP)TFGateOneDayAllSleepData,
            &previous
        )) {
            TFOriginalHandleOneDayAllSleepData = (TFOneDaySleepIMP)previous;
        }
#endif
        TFDropInstanceSelector(manageClass, NSSelectorFromString(@"handleOneDayHRVData:"));
        TFDropInstanceSelector(manageClass, NSSelectorFromString(@"handleOneDayOxygenData:"));
        previous = NULL;
        if (TFReplaceInstanceIMP(
            manageClass,
            NSSelectorFromString(@"handleOneDayDailyData:"),
            (IMP)TFGateOneDayDailyData,
            &previous
        )) {
            TFOriginalHandleOneDayDailyData = (TFOneDaySleepIMP)previous;
        }
        previous = NULL;
        if (TFReplaceInstanceIMP(
            manageClass,
            NSSelectorFromString(@"handleOneDayAllFiveMinuteData:"),
            (IMP)TFGateOneDayAllFiveMinuteData,
            &previous
        )) {
            TFOriginalHandleOneDayAllFiveMinuteData = (TFOneDaySleepIMP)previous;
        }
        TFDropInstanceSelector(manageClass, NSSelectorFromString(@"handleOneDayTemperatureData:"));

        Class addManageClass = NSClassFromString(@"VPPeripheralAddManage");
        TFDropInstanceSelector(addManageClass, NSSelectorFromString(@"sdk_handleOneDayAllSleepData:"));

        // 3) Top-level characteristic callback — last line of defense for NSException
        SEL didUpdateSEL = @selector(peripheral:didUpdateValueForCharacteristic:error:);
        previous = NULL;

        if (TFReplaceInstanceIMP(manageClass, didUpdateSEL, (IMP)TFSafeDidUpdateManage, &previous)) {
            TFOriginalDidUpdateManage = (TFDidUpdateValueIMP)previous;
        }
        if (TFReplaceInstanceIMP(addManageClass, didUpdateSEL, (IMP)TFSafeDidUpdateAdd, &previous)) {
            TFOriginalDidUpdateAdd = (TFDidUpdateValueIMP)previous;
        }

        Class baseManageClass = NSClassFromString(@"VPPeripheralBaseManage");
        if (TFReplaceInstanceIMP(baseManageClass, didUpdateSEL, (IMP)TFSafeDidUpdateBase, &previous)) {
            TFOriginalDidUpdateBase = (TFDidUpdateValueIMP)previous;
        }

        NSLog(@"[TamyrFlow] Veepoo BLE crash guard installed (drop day-dumps + catch didUpdateValue)");
    });
}
