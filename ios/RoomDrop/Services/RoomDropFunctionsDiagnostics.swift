import Foundation
import OSLog
import FirebaseFunctions

enum RoomDropFunctionsDiagnostics {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "RoomDrop"

    private static func logger(function: String) -> Logger {
        Logger(subsystem: subsystem, category: "callable.\(function)")
    }

    static func logCallableError(_ error: Error, function: String) {
        let log = logger(function: function)
        log.error("\(function) FAILED — \(error.localizedDescription)")
        var current: NSError? = error as NSError
        var depth = 0
        while let c = current, depth < 16 {
            log.error("  [\(String(depth))] domain=\(c.domain) code=\(c.code) desc=\(c.localizedDescription)")
            let info = c.userInfo
            let priorityKeys: [String] = [
                FunctionsErrorDetailsKey,
                NSUnderlyingErrorKey,
                NSLocalizedFailureReasonErrorKey,
                "NSDebugDescription",
                "NSErrorFailingURLStringKey",
                "gRPC_status",
            ]
            for key in priorityKeys {
                if let v = info[key] {
                    log.error("    \(key) = \(String(describing: v))")
                }
            }
            if info.count <= 12 {
                for (k, v) in info where !priorityKeys.contains(k) && k != NSLocalizedDescriptionKey {
                    log.error("    \(String(describing: k)) = \(String(describing: v))")
                }
            }
            current = info[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
    }

    static func logCallableSuccess(function: String, detail: String) {
        logger(function: function).info("\(function) OK — \(detail)")
    }

    static func technicalSummary(for error: Error) -> String {
        var parts: [String] = []
        var cur: NSError? = error as NSError
        var depth = 0
        while let c = cur, depth < 6 {
            parts.append("\(c.domain) \(c.code)")
            if c.domain == FunctionsErrorDomain, let d = c.userInfo[FunctionsErrorDetailsKey] {
                parts.append(String(describing: d))
            }
            if let r = c.userInfo[NSLocalizedFailureReasonErrorKey] as? String, !r.isEmpty {
                parts.append(r)
            }
            cur = c.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return parts.joined(separator: " · ")
    }
}
