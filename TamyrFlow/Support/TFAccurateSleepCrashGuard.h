#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Installs a runtime swizzle so Veepoo `VPAccurateSleepModel` parse crashes
/// (`-[__NSCFString year]`) are caught instead of killing the app on connect.
void TFInstallAccurateSleepCrashGuard(void);

/// YES only when every `NSString(Time)` selector is present via
/// `respondsToSelector` and `class_getInstanceMethod`. Does not invoke the methods.
BOOL TFNSStringTimeCategoryMethodsAvailable(void);

/// Opens the accurate-sleep parse path for one controlled DEBUG test.
/// Returns NO and leaves the stubs in place when any required method is missing
/// or the original implementations were not saved.
BOOL TFBeginControlledAccurateSleepParse(void);

/// Restores the drop stubs. Safe to call when the controlled parse is not active.
void TFEndControlledAccurateSleepParse(void);

BOOL TFIsControlledAccurateSleepParseActive(void);

NS_ASSUME_NONNULL_END
