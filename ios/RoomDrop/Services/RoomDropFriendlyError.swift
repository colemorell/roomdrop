import Foundation
import FirebaseFunctions

enum RoomDropFriendlyError {
    static func alertMessage(for error: Error) -> String {
        if let underlying = (error as NSError).userInfo[NSUnderlyingErrorKey] as? Error {
            return alertMessage(for: underlying)
        }

        if let url = error as? URLError, isConnectivity(url.code) {
            return connectivity
        }

        let ns = error as NSError
        if ns.domain == NSURLErrorDomain, Self.nsurlConnectivityCodes.contains(ns.code) {
            return connectivity
        }

        if ns.domain.contains("Firestore") {
            switch ns.code {
            case 14:
                return connectivity
            case 4:
                return connectivity
            default:
                break
            }
        }

        if ns.domain == "RoomDrop" {
            return ns.localizedDescription
        }

        if ns.domain == FunctionsErrorDomain {
            switch ns.code {
            case FunctionsErrorCode.unavailable.rawValue,
                 FunctionsErrorCode.deadlineExceeded.rawValue:
                return connectivity
            default:
                break
            }
            let msg = ns.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if msg.isEmpty { return generic }
            if msg.uppercased() == "UNAVAILABLE" { return connectivity }
            return msg
        }

        if ns.domain == "RoomDropFunctions" {
            let msg = ns.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            return msg.isEmpty ? generic : msg
        }

        return generic
    }

    private static let connectivity =
        "We couldn’t reach RoomDrop. Check your Wi‑Fi or cellular connection, then try again."

    private static let generic = "Something went wrong. Please try again."

    private static let nsurlConnectivityCodes: Set<Int> = [
        NSURLErrorNotConnectedToInternet,
        NSURLErrorNetworkConnectionLost,
        NSURLErrorCannotFindHost,
        NSURLErrorCannotConnectToHost,
        NSURLErrorDNSLookupFailed,
        NSURLErrorTimedOut,
        NSURLErrorSecureConnectionFailed,
        NSURLErrorInternationalRoamingOff,
        NSURLErrorCallIsActive,
        NSURLErrorDataNotAllowed,
    ]

    private static func isConnectivity(_ code: URLError.Code) -> Bool {
        switch code {
        case .notConnectedToInternet,
             .networkConnectionLost,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .timedOut,
             .secureConnectionFailed,
             .internationalRoamingOff,
             .callIsActive,
             .dataNotAllowed:
            return true
        default:
            return false
        }
    }
}
