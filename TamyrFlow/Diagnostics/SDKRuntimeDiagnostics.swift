#if DEBUG || TAMYRFLOW_BETA
import Foundation
import ObjectiveC

/// Runtime probe for Veepoo `NSString(Time)`.
/// Checks selector presence only. Does not invoke `year` / `hour` or other category methods.
enum SDKRuntimeDiagnostics {
    struct MethodCheck: Equatable {
        let selector: String
        let respondsToSelector: Bool
        let classGetInstanceMethod: Bool
    }

    struct Report: Equatable {
        let buildConfiguration: String
        let objcFlagCompiled: Bool
        let methods: [MethodCheck]

        var allPresent: Bool {
            methods.allSatisfy { $0.respondsToSelector && $0.classGetInstanceMethod }
        }
    }

    /// Selectors confirmed in `NSString+Time.o` of linked VeepooBleSDK 2.2.69.15.
    static let timeCategorySelectors = [
        "year",
        "month",
        "day",
        "hour",
        "minute",
        "changeTimeToMinute",
        "differentValueWithOtherTime:",
        "convertHexData"
    ]

    static func probe() -> Report {
        let probe = "" as NSString
        let methods = timeCategorySelectors.map { name -> MethodCheck in
            let selector = NSSelectorFromString(name)
            return MethodCheck(
                selector: name,
                respondsToSelector: probe.responds(to: selector),
                classGetInstanceMethod: class_getInstanceMethod(NSString.self, selector) != nil
            )
        }
        #if TAMYRFLOW_BETA
        let objc = true
        let config = "Beta"
        #elseif TAMYRFLOW_OBJC
        let objc = true
        let config = "DebugObjC"
        #else
        let objc = false
        let config = "Debug"
        #endif
        return Report(buildConfiguration: config, objcFlagCompiled: objc, methods: methods)
    }

    static func reportLines(_ report: Report = probe()) -> [String] {
        var lines = [
            "sdkRuntime buildConfiguration=\(report.buildConfiguration)",
            "sdkRuntime objcFlagCompiled=\(report.objcFlagCompiled)",
            "sdkRuntime allNSStringTimeMethodsPresent=\(report.allPresent)"
        ]
        for method in report.methods {
            lines.append(
                "sdkRuntime selector=\(method.selector) respondsToSelector=\(method.respondsToSelector) class_getInstanceMethod=\(method.classGetInstanceMethod)"
            )
        }
        return lines
    }

    static func log(_ report: Report = probe()) {
        for line in reportLines(report) {
            print("[TAMYRFLOW_DIAGNOSTICS] \(line)")
        }
    }
}
#endif
