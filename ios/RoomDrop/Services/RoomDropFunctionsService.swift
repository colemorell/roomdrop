import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions

struct CreateOrderSessionResult: Equatable, Identifiable {
    var sessionId: String
    var orderId: String
    var twilioNumberE164: String
    var reservedUntil: String

    var id: String { sessionId }
}

struct PrepareDropPaymentIntentResult: Equatable {
    var clientSecret: String
    var paymentIntentId: String
    var publishableKey: String
    var amountCents: Int
    var baseFeeAmountCents: Int
    var currency: String
}

struct RunnerConnectAccountSessionResult: Equatable {
    var clientSecret: String
    var publishableKey: String
}

struct LoyaltyStatusResult: Equatable {
    var points: Int
    var lifetimePoints: Int
    var vipStatus: Bool
    var vipExpiresAtMs: Double?
    var freeOrdersAvailable: Int

    var vipExpiresAt: Date? {
        guard let ms = vipExpiresAtMs else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}

enum RoomDropFunctionsService {
    static let region = "us-central1"

    private static func functionsInstance() throws -> Functions {
        guard let app = FirebaseApp.app() else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Firebase isn’t configured."]
            )
        }
        return Functions.functions(app: app, region: region)
    }

    private static func fn(_ name: String) throws -> HTTPSCallable {
        try functionsInstance().httpsCallable(name)
    }

    private static func prepareCallableAuth(requireNonAnonymous: Bool, forcingRefresh: Bool) async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 401,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in. Sign in with your phone number to try again."]
            )
        }
        if requireNonAnonymous, user.isAnonymous {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 401,
                userInfo: [NSLocalizedDescriptionKey: "Sign in with your phone number to request a drop."]
            )
        }
        _ = try await user.getIDToken(forcingRefresh: forcingRefresh)
    }

    private static func isUnauthenticated(_ error: Error) -> Bool {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.unauthenticated.rawValue {
            return true
        }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == FunctionsErrorDomain,
           underlying.code == FunctionsErrorCode.unauthenticated.rawValue {
            return true
        }
        return false
    }

    private static let dropStartConnectivityHint =
        "Couldn’t reach RoomDrop. Check your connection and try again."

    private static let dropStartUnauthenticatedHint =
        "We couldn’t verify your sign-in. Sign out and back in, then try again."

    private static let phoneLinesBusyHint =
        "All pickup lines are in use right now. Try again in a few minutes."

    private static let genericFailureHint = "Something went wrong. Try again."

    private static func shouldPassThroughFunctionsError(_ ns: NSError) -> Bool {
        guard ns.domain == FunctionsErrorDomain else { return false }
        switch ns.code {
        case FunctionsErrorCode.permissionDenied.rawValue,
             FunctionsErrorCode.invalidArgument.rawValue,
             FunctionsErrorCode.failedPrecondition.rawValue,
             FunctionsErrorCode.notFound.rawValue,
             FunctionsErrorCode.alreadyExists.rawValue:
            return true
        default:
            return false
        }
    }

    private static func isLikelyConnectivityFailure(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        for _ in 0 ..< 10 {
            guard let c = current else { break }
            if c.domain == NSURLErrorDomain { return true }
            if c.domain == NSPOSIXErrorDomain, c.code == 50 { return true }
            current = c.userInfo[NSUnderlyingErrorKey] as? NSError
        }

        let ns = error as NSError
        guard ns.domain == FunctionsErrorDomain else { return false }
        switch ns.code {
        case FunctionsErrorCode.unavailable.rawValue,
             FunctionsErrorCode.deadlineExceeded.rawValue:
            return true
        default:
            return false
        }
    }

    private static func friendlyDropStartError(_ error: Error) -> Error {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.resourceExhausted.rawValue {
            return NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.resourceExhausted.rawValue,
                userInfo: [NSLocalizedDescriptionKey: phoneLinesBusyHint]
            )
        }
        if shouldPassThroughFunctionsError(ns) { return error }
        if isLikelyConnectivityFailure(error) {
            return NSError(domain: "RoomDropFunctions", code: 0, userInfo: [NSLocalizedDescriptionKey: dropStartConnectivityHint])
        }
        if isUnauthenticated(error) {
            return NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.unauthenticated.rawValue,
                userInfo: [NSLocalizedDescriptionKey: dropStartUnauthenticatedHint]
            )
        }
        return error
    }

    private static let roomDropAuthDomain = "RoomDropFunctions"
    private static let roomDropAuthNotSignedInCode = 401

    static func prepareDropPaymentIntent() async throws -> PrepareDropPaymentIntentResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performPrepareDropPaymentIntentCall()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performPrepareDropPaymentIntentCall()
            }
            throw friendlyDropStartError(error)
        }
    }

    static func cancelAbandonedDropPaymentIntentIfNeeded(paymentIntentId: String) async {
        guard paymentIntentId.hasPrefix("pi_") else { return }
        do {
            try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
            _ = try await performCancelDropPaymentIntentCall(paymentIntentId: paymentIntentId)
        } catch {
            if isUnauthenticated(error) {
                do {
                    try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                    _ = try await performCancelDropPaymentIntentCall(paymentIntentId: paymentIntentId)
                } catch {
                }
            }
        }
    }

    static func createOrderSession(
        deliveryBuildingLabel: String?,
        campusId: String? = nil,
        dropBuildingId: String? = nil,
        paymentIntentId: String?
    ) async throws -> CreateOrderSessionResult {
        RoomDropDropStartDiagnostics.logBegin(deliveryBuildingLabel: deliveryBuildingLabel)

        do {
            try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
            RoomDropDropStartDiagnostics.logPrepareCallableAuthComplete(forcingRefresh: false)
        } catch let e as NSError where e.domain == roomDropAuthDomain && e.code == roomDropAuthNotSignedInCode {
            RoomDropDropStartDiagnostics.logError(e, step: "prepareCallableAuth (not signed in)")
            throw e
        } catch {
            RoomDropDropStartDiagnostics.logError(error, step: "prepareCallableAuth (getIDToken / network)")
            throw friendlyDropStartError(error)
        }

        do {
            let out = try await performCreateOrderSessionCall(
                deliveryBuildingLabel: deliveryBuildingLabel,
                campusId: campusId,
                dropBuildingId: dropBuildingId,
                paymentIntentId: paymentIntentId
            )
            RoomDropDropStartDiagnostics.logSuccess(sessionId: out.sessionId, orderId: out.orderId)
            return out
        } catch {
            RoomDropDropStartDiagnostics.logError(error, step: "performCreateOrderSession (first call)")
            if isUnauthenticated(error) {
                do {
                    try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                    RoomDropDropStartDiagnostics.logPrepareCallableAuthComplete(forcingRefresh: true)
                } catch let e as NSError where e.domain == roomDropAuthDomain && e.code == roomDropAuthNotSignedInCode {
                    RoomDropDropStartDiagnostics.logError(e, step: "prepareCallableAuth retry (not signed in)")
                    throw e
                } catch {
                    RoomDropDropStartDiagnostics.logError(error, step: "prepareCallableAuth retry (getIDToken)")
                    throw friendlyDropStartError(error)
                }
                do {
                    let out = try await performCreateOrderSessionCall(
                        deliveryBuildingLabel: deliveryBuildingLabel,
                        campusId: campusId,
                        dropBuildingId: dropBuildingId,
                        paymentIntentId: paymentIntentId
                    )
                    RoomDropDropStartDiagnostics.logSuccess(sessionId: out.sessionId, orderId: out.orderId)
                    return out
                } catch {
                    RoomDropDropStartDiagnostics.logError(error, step: "performCreateOrderSession (retry after unauthenticated)")
                    throw friendlyDropStartError(error)
                }
            }
            throw friendlyDropStartError(error)
        }
    }

    private static func performPrepareDropPaymentIntentCall() async throws -> PrepareDropPaymentIntentResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: roomDropAuthDomain,
                code: roomDropAuthNotSignedInCode,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in."]
            )
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let projectId = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(projectId).cloudfunctions.net/prepareDropPaymentIntent"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        let envelope: [String: Any] = ["data": [:] as [String: Any]]
        let body = try JSONSerialization.data(withJSONObject: envelope)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 120
        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: genericFailureHint])
        }
        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        if !(200 ... 299).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw NSError(
                    domain: FunctionsErrorDomain,
                    code: FunctionsErrorCode.unauthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: dropStartUnauthenticatedHint]
                )
            }
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }
        let result = (json["result"] ?? json["data"]) as? [String: Any]
        guard let payload = result,
              let clientSecret = payload["clientSecret"] as? String,
              let paymentIntentId = payload["paymentIntentId"] as? String,
              let publishableKey = payload["publishableKey"] as? String,
              let amountCents = payload["amountCents"] as? Int ?? (payload["amountCents"] as? NSNumber)?.intValue,
              let currency = payload["currency"] as? String else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid prepareDropPaymentIntent response"])
        }
        let baseFeeAmountCents = payload["baseFeeAmountCents"] as? Int
            ?? (payload["baseFeeAmountCents"] as? NSNumber)?.intValue
            ?? 399
        return PrepareDropPaymentIntentResult(
            clientSecret: clientSecret,
            paymentIntentId: paymentIntentId,
            publishableKey: publishableKey,
            amountCents: amountCents,
            baseFeeAmountCents: baseFeeAmountCents,
            currency: currency
        )
    }

    private static func performCancelDropPaymentIntentCall(paymentIntentId: String) async throws -> Bool {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: roomDropAuthDomain,
                code: roomDropAuthNotSignedInCode,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in."]
            )
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let projectId = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(projectId).cloudfunctions.net/cancelDropPaymentIntent"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        let envelope: [String: Any] = ["data": ["paymentIntentId": paymentIntentId]]
        let body = try JSONSerialization.data(withJSONObject: envelope)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 60
        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: genericFailureHint])
        }
        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }
        let result = (json["result"] ?? json["data"]) as? [String: Any]
        return (result?["ok"] as? Bool) == true
    }

    private static func performCreateOrderSessionCall(
        deliveryBuildingLabel: String?,
        campusId: String?,
        dropBuildingId: String?,
        paymentIntentId: String?
    ) async throws -> CreateOrderSessionResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: roomDropAuthDomain,
                code: roomDropAuthNotSignedInCode,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in."]
            )
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/createOrderSession"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }

        var dataPayload: [String: Any] = [:]
        if let deliveryBuildingLabel, !deliveryBuildingLabel.isEmpty {
            dataPayload["deliveryBuildingLabel"] = deliveryBuildingLabel
        }
        if let campusId, !campusId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dataPayload["campusId"] = campusId
        }
        if let dropBuildingId, !dropBuildingId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dataPayload["dropBuildingId"] = dropBuildingId
        }
        if let paymentIntentId, !paymentIntentId.isEmpty {
            dataPayload["paymentIntentId"] = paymentIntentId
        }
        let envelope: [String: Any] = ["data": dataPayload]
        let body = try JSONSerialization.data(withJSONObject: envelope)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 120

        RoomDropDropStartDiagnostics.logCallableRequest()

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: genericFailureHint])
        }
        RoomDropDropStartDiagnostics.logRESTRequest(url: urlString, httpStatus: http.statusCode, idTokenLength: token.count)

        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }

        if !(200 ... 299).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw NSError(
                    domain: FunctionsErrorDomain,
                    code: FunctionsErrorCode.unauthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: dropStartUnauthenticatedHint]
                )
            }
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        let result = (json["result"] ?? json["data"]) as? [String: Any]
        guard let payload = result,
              let sessionId = payload["sessionId"] as? String,
              let orderId = payload["orderId"] as? String,
              let twilio = payload["twilioNumberE164"] as? String,
              let reserved = payload["reservedUntil"] as? String else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid createOrderSession response"])
        }
        return CreateOrderSessionResult(sessionId: sessionId, orderId: orderId, twilioNumberE164: twilio, reservedUntil: reserved)
    }

    private static func functionsErrorCode(fromCallableStatus status: String) -> Int {
        switch status.uppercased() {
        case "UNAUTHENTICATED": return FunctionsErrorCode.unauthenticated.rawValue
        case "PERMISSION_DENIED": return FunctionsErrorCode.permissionDenied.rawValue
        case "NOT_FOUND": return FunctionsErrorCode.notFound.rawValue
        case "RESOURCE_EXHAUSTED": return FunctionsErrorCode.resourceExhausted.rawValue
        case "INVALID_ARGUMENT": return FunctionsErrorCode.invalidArgument.rawValue
        case "FAILED_PRECONDITION": return FunctionsErrorCode.failedPrecondition.rawValue
        case "ALREADY_EXISTS": return FunctionsErrorCode.alreadyExists.rawValue
        default: return FunctionsErrorCode.internal.rawValue
        }
    }

    static func registerFcmToken(_ token: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: false, forcingRefresh: false)
        let callable = try fn("registerFcmToken")
        _ = try await callable.call(["token": token])
    }

    struct CustomerDropSettings: Equatable {
        var newDropRequestsPaused: Bool
        var welcomeOfferEnabled: Bool
    }

    static func getCustomerDropSettings() async throws -> CustomerDropSettings {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetCustomerDropSettingsCall()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetCustomerDropSettingsCall()
            }
            throw error
        }
    }

    private static func performGetCustomerDropSettingsCall() async throws -> CustomerDropSettings {
        guard let user = Auth.auth().currentUser else {
            throw NSError(domain: roomDropAuthDomain, code: roomDropAuthNotSignedInCode, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/getNewDropRequestsPaused"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["data": [:] as [String: Any]])
        req.timeoutInterval = 30
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.internal.rawValue, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard (200 ... 299).contains(http.statusCode),
              let payload = (json["result"] ?? json["data"]) as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid getNewDropRequestsPaused response"])
        }
        return CustomerDropSettings(
            newDropRequestsPaused: payload["newDropRequestsPaused"] as? Bool ?? false,
            welcomeOfferEnabled: payload["welcomeOfferEnabled"] as? Bool ?? false
        )
    }

    static func getNewDropRequestsPaused() async throws -> Bool {
        try await getCustomerDropSettings().newDropRequestsPaused
    }

    @discardableResult
    static func setNewDropRequestsPaused(_ paused: Bool) async throws -> Bool {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let db = Firestore.firestore()
        let ref = db.collection("adminSettings").document("config")
        try await ref.updateData([
            "features.newDropRequestsPaused": paused,
            "updatedAt": FieldValue.serverTimestamp(),
        ] as [String: Any])
        return paused
    }

    static func acceptOrderForCourier(orderId: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("acceptOrderForCourier")
        _ = try await callable.call(["orderId": orderId])
    }

    @discardableResult
    static func cancelRunnerOrder(
        orderId: String,
        reason: String,
        message: String
    ) async throws -> Int {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("cancelRunnerOrder")
        let payload: [String: Any] = ["orderId": orderId, "reason": reason, "message": message]
        let result = try await callable.call(payload)
        let dict = result.data as? [String: Any] ?? [:]
        return dict["activeStrikes"] as? Int ?? 0
    }

    static func getLoyaltyStatus() async throws -> LoyaltyStatusResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetLoyaltyStatusCall()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetLoyaltyStatusCall()
            }
            throw error
        }
    }

    private static func performGetLoyaltyStatusCall() async throws -> LoyaltyStatusResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(domain: roomDropAuthDomain, code: roomDropAuthNotSignedInCode, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/getLoyaltyStatus"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["data": [:] as [String: Any]])
        req.timeoutInterval = 30
        let (respData, _) = try await URLSession.shared.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let payload = (json["result"] ?? json["data"]) as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid getLoyaltyStatus response"])
        }
        return LoyaltyStatusResult(
            points: payload["points"] as? Int ?? 0,
            lifetimePoints: payload["lifetimePoints"] as? Int ?? 0,
            vipStatus: payload["vipStatus"] as? Bool ?? false,
            vipExpiresAtMs: payload["vipExpiresAtMs"] as? Double,
            freeOrdersAvailable: payload["freeOrdersAvailable"] as? Int ?? 0
        )
    }

    static func exchangeLoyaltyPointsForFreeOrder() async throws -> LoyaltyStatusResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performExchangeLoyaltyPointsForFreeOrderCall()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performExchangeLoyaltyPointsForFreeOrderCall()
            }
            throw error
        }
    }

    private static func performExchangeLoyaltyPointsForFreeOrderCall() async throws -> LoyaltyStatusResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(domain: roomDropAuthDomain, code: roomDropAuthNotSignedInCode, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/exchangeLoyaltyPointsForFreeOrder"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["data": [:] as [String: Any]])
        req.timeoutInterval = 30
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.internal.rawValue, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard (200 ... 299).contains(http.statusCode),
              let payload = (json["result"] ?? json["data"]) as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid exchangeLoyaltyPointsForFreeOrder response"])
        }
        return LoyaltyStatusResult(
            points: payload["points"] as? Int ?? 0,
            lifetimePoints: payload["lifetimePoints"] as? Int ?? 0,
            vipStatus: payload["vipStatus"] as? Bool ?? false,
            vipExpiresAtMs: payload["vipExpiresAtMs"] as? Double,
            freeOrdersAvailable: payload["freeOrdersAvailable"] as? Int ?? 0
        )
    }

    static func createLoyaltyOrder(
        deliveryBuildingLabel: String?,
        campusId: String? = nil,
        dropBuildingId: String? = nil
    ) async throws -> CreateOrderSessionResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performCreateLoyaltyOrderCall(
                deliveryBuildingLabel: deliveryBuildingLabel,
                campusId: campusId,
                dropBuildingId: dropBuildingId
            )
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performCreateLoyaltyOrderCall(
                    deliveryBuildingLabel: deliveryBuildingLabel,
                    campusId: campusId,
                    dropBuildingId: dropBuildingId
                )
            }
            throw friendlyDropStartError(error)
        }
    }

    private static func performCreateLoyaltyOrderCall(
        deliveryBuildingLabel: String?,
        campusId: String?,
        dropBuildingId: String?
    ) async throws -> CreateOrderSessionResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(domain: roomDropAuthDomain, code: roomDropAuthNotSignedInCode, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/createLoyaltyOrder"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        var dataPayload: [String: Any] = [:]
        if let v = deliveryBuildingLabel, !v.isEmpty { dataPayload["deliveryBuildingLabel"] = v }
        if let v = campusId, !v.isEmpty { dataPayload["campusId"] = v }
        if let v = dropBuildingId, !v.isEmpty { dataPayload["dropBuildingId"] = v }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["data": dataPayload])
        req.timeoutInterval = 120
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.internal.rawValue, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard (200 ... 299).contains(http.statusCode),
              let payload = (json["result"] ?? json["data"]) as? [String: Any],
              let sessionId = payload["sessionId"] as? String,
              let orderId = payload["orderId"] as? String,
              let twilio = payload["twilioNumberE164"] as? String,
              let reserved = payload["reservedUntil"] as? String else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid createLoyaltyOrder response"])
        }
        return CreateOrderSessionResult(sessionId: sessionId, orderId: orderId, twilioNumberE164: twilio, reservedUntil: reserved)
    }

    static func createWelcomeCompedOrder(
        deliveryBuildingLabel: String?,
        campusId: String? = nil,
        dropBuildingId: String? = nil
    ) async throws -> CreateOrderSessionResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performCreateWelcomeCompedOrderCall(
                deliveryBuildingLabel: deliveryBuildingLabel,
                campusId: campusId,
                dropBuildingId: dropBuildingId
            )
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performCreateWelcomeCompedOrderCall(
                    deliveryBuildingLabel: deliveryBuildingLabel,
                    campusId: campusId,
                    dropBuildingId: dropBuildingId
                )
            }
            throw friendlyDropStartError(error)
        }
    }

    private static func performCreateWelcomeCompedOrderCall(
        deliveryBuildingLabel: String?,
        campusId: String?,
        dropBuildingId: String?
    ) async throws -> CreateOrderSessionResult {
        guard let user = Auth.auth().currentUser else {
            throw NSError(domain: roomDropAuthDomain, code: roomDropAuthNotSignedInCode, userInfo: [NSLocalizedDescriptionKey: "Not signed in."])
        }
        let token = try await user.getIDToken(forcingRefresh: false)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/createWelcomeCompedOrder"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }
        var dataPayload: [String: Any] = [:]
        if let v = deliveryBuildingLabel, !v.isEmpty { dataPayload["deliveryBuildingLabel"] = v }
        if let v = campusId, !v.isEmpty { dataPayload["campusId"] = v }
        if let v = dropBuildingId, !v.isEmpty { dataPayload["dropBuildingId"] = v }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["data": dataPayload])
        req.timeoutInterval = 120
        let (respData, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse,
              let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.internal.rawValue, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard (200 ... 299).contains(http.statusCode),
              let payload = (json["result"] ?? json["data"]) as? [String: Any],
              let sessionId = payload["sessionId"] as? String,
              let orderId = payload["orderId"] as? String,
              let twilio = payload["twilioNumberE164"] as? String,
              let reserved = payload["reservedUntil"] as? String else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid createWelcomeCompedOrder response"])
        }
        return CreateOrderSessionResult(sessionId: sessionId, orderId: orderId, twilioNumberE164: twilio, reservedUntil: reserved)
    }

    static func submitInterceptedCheckResponse(orderId: String, message: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("submitInterceptedCheckResponse")
        _ = try await callable.call(["orderId": orderId, "message": message])
    }

    static func loadActiveStrikeCount(courierDocId: String) async throws -> Int {
        let db = FirebaseFirestore.Firestore.firestore()
        let now = FirebaseFirestore.Timestamp(date: Date())
        let snap = try await db
            .collection("couriers").document(courierDocId)
            .collection("runner-strikes")
            .whereField("expiresAt", isGreaterThan: now)
            .getDocuments()
        return snap.documents.count
    }

    static func getRunnerConnectOnboardingLink() async throws -> URL {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetRunnerConnectOnboardingLink()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetRunnerConnectOnboardingLink()
            }
            throw error
        }
    }

    static func getRunnerConnectDashboardLink() async throws -> URL {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetRunnerConnectDashboardLink()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetRunnerConnectDashboardLink()
            }
            throw error
        }
    }

    private static func performGetRunnerConnectOnboardingLink() async throws -> URL {
        RoomDropConnectDiagnostics.logRequestingHostedLink(kind: "getRunnerConnectOnboardingLink")
        let callable = try fn("getRunnerConnectOnboardingLink")
        let result = try await callable.call([:] as [String: Any])
        guard let urlString = extractCallableURLString(from: result.data),
              let url = urlFromStripeCallableString(urlString) else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Invalid payout onboarding response."]
            )
        }
        RoomDropConnectDiagnostics.logOpenedHostedURL(kind: "account_onboarding_link", url: url)
        return url
    }

    private static func performGetRunnerConnectDashboardLink() async throws -> URL {
        RoomDropConnectDiagnostics.logRequestingHostedLink(kind: "getRunnerConnectDashboardLink")
        let callable = try fn("getRunnerConnectDashboardLink")
        let result = try await callable.call([:] as [String: Any])
        guard let urlString = extractCallableURLString(from: result.data),
              let url = urlFromStripeCallableString(urlString) else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Invalid payout dashboard response."]
            )
        }
        RoomDropConnectDiagnostics.logOpenedHostedURL(kind: "express_dashboard_login_link", url: url)
        return url
    }

    static func getRunnerConnectAccountSession() async throws -> RunnerConnectAccountSessionResult {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetRunnerConnectAccountSession()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetRunnerConnectAccountSession()
            }
            throw error
        }
    }

    private static func performGetRunnerConnectAccountSession() async throws -> RunnerConnectAccountSessionResult {
        let callable = try fn("getRunnerConnectAccountSession")
        let result = try await callable.call([:] as [String: Any])
        guard let top = result.data as? [String: Any] else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Invalid Connect account session response."]
            )
        }
        let cs =
            (top["clientSecret"] as? String)
            ?? (top["client_secret"] as? String)
        let pk =
            (top["publishableKey"] as? String)
            ?? (top["publishable_key"] as? String)
        guard let clientSecret = cs, !clientSecret.isEmpty,
              let publishableKey = pk, !publishableKey.isEmpty else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Invalid Connect account session response."]
            )
        }
        return RunnerConnectAccountSessionResult(clientSecret: clientSecret, publishableKey: publishableKey)
    }

    private static func extractCallableURLString(from data: Any?) -> String? {
        if let s = data as? String, !s.isEmpty { return s }
        guard let dict = data as? [String: Any] else { return nil }
        if let s = dict["url"] as? String, !s.isEmpty { return s }
        if let s = dict["url"] as? NSString, s.length > 0 { return s as String }
        if let nested = dict["data"] as? [String: Any] {
            if let s = nested["url"] as? String, !s.isEmpty { return s }
            if let s = nested["url"] as? NSString, s.length > 0 { return s as String }
        }
        return nil
    }

    private static func urlFromStripeCallableString(_ raw: String) -> URL? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if let u = URL(string: s), u.scheme != nil, !u.absoluteString.isEmpty { return u }
        var allowed = CharacterSet.urlFragmentAllowed
        allowed.insert(charactersIn: "?=&%")
        if let encoded = s.addingPercentEncoding(withAllowedCharacters: allowed) {
            return URL(string: encoded)
        }
        return nil
    }

    struct RunnerConnectPayoutRow: Equatable, Identifiable {
        var id: String
        var amountCents: Int
        var currency: String
        var status: String
        var arrivalDate: Int?
    }

    struct RunnerConnectEarningsSummary: Equatable {
        var hasConnectAccount: Bool
        var stripePayoutsEnabled: Bool
        var stripeBalanceSnapshotOk: Bool
        var earnedFromDeliveriesCents: Int
        var pendingStripeQueueCents: Int
        var runnerPendingReleaseCents: Int
        var runnerWithdrawableCents: Int
        var availableBalanceCents: Int
        var pendingBalanceCents: Int
        var lifetimeEarningsCents: Int
        var recentPayouts: [RunnerConnectPayoutRow]
    }

    static func getRunnerConnectEarningsSummary() async throws -> RunnerConnectEarningsSummary {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performGetRunnerConnectEarningsSummary()
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performGetRunnerConnectEarningsSummary()
            }
            throw error
        }
    }

    private static func performGetRunnerConnectEarningsSummary() async throws -> RunnerConnectEarningsSummary {
        let callable = try fn("getRunnerConnectEarningsSummary")
        let result = try await callable.call([:] as [String: Any])
        guard let top = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid earnings response."])
        }
        let hasConnect = top["hasConnectAccount"] as? Bool ?? false
        let stripePayoutsEnabled = top["stripePayoutsEnabled"] as? Bool ?? false
        let stripeBalanceSnapshotOk = top["stripeBalanceSnapshotOk"] as? Bool ?? true
        let available = (top["availableBalanceCents"] as? NSNumber)?.intValue ?? (top["availableBalanceCents"] as? Int) ?? 0
        let pending = (top["pendingBalanceCents"] as? NSNumber)?.intValue ?? (top["pendingBalanceCents"] as? Int) ?? 0
        let lifetime = (top["lifetimeEarningsCents"] as? NSNumber)?.intValue ?? (top["lifetimeEarningsCents"] as? Int) ?? 0
        let earnedFrom: Int = {
            if top["earnedFromDeliveriesCents"] != nil {
                return (top["earnedFromDeliveriesCents"] as? NSNumber)?.intValue ?? (top["earnedFromDeliveriesCents"] as? Int) ?? 0
            }
            return lifetime
        }()
        let queueCents = (top["pendingStripeQueueCents"] as? NSNumber)?.intValue ?? (top["pendingStripeQueueCents"] as? Int) ?? 0
        let pendingRelease =
            (top["runnerPendingReleaseCents"] as? NSNumber)?.intValue ?? (top["runnerPendingReleaseCents"] as? Int) ?? 0
        let withdrawable =
            (top["runnerWithdrawableCents"] as? NSNumber)?.intValue ?? (top["runnerWithdrawableCents"] as? Int) ?? 0
        let rawPayouts = top["recentPayouts"] as? [[String: Any]] ?? []
        let payouts: [RunnerConnectPayoutRow] = rawPayouts.compactMap { row in
            guard let id = row["id"] as? String else { return nil }
            let amount = (row["amountCents"] as? NSNumber)?.intValue ?? (row["amountCents"] as? Int) ?? 0
            let cur = (row["currency"] as? String) ?? "usd"
            let st = (row["status"] as? String) ?? ""
            let arr = row["arrivalDate"] as? Int
            return RunnerConnectPayoutRow(id: id, amountCents: amount, currency: cur, status: st, arrivalDate: arr)
        }
        return RunnerConnectEarningsSummary(
            hasConnectAccount: hasConnect,
            stripePayoutsEnabled: stripePayoutsEnabled,
            stripeBalanceSnapshotOk: stripeBalanceSnapshotOk,
            earnedFromDeliveriesCents: earnedFrom,
            pendingStripeQueueCents: queueCents,
            runnerPendingReleaseCents: pendingRelease,
            runnerWithdrawableCents: withdrawable,
            availableBalanceCents: available,
            pendingBalanceCents: pending,
            lifetimeEarningsCents: lifetime,
            recentPayouts: payouts
        )
    }

    struct InitiateRunnerPayoutResult: Equatable {
        var stripePayoutId: String
        var status: String
        var method: String
    }

    static func initiateRunnerPayout(amountCents: Int, clientRequestId: String, instant: Bool = false) async throws
        -> InitiateRunnerPayoutResult
    {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            return try await performInitiateRunnerPayout(amountCents: amountCents, clientRequestId: clientRequestId, instant: instant)
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                return try await performInitiateRunnerPayout(amountCents: amountCents, clientRequestId: clientRequestId, instant: instant)
            }
            throw error
        }
    }

    private static func performInitiateRunnerPayout(amountCents: Int, clientRequestId: String, instant: Bool) async throws
        -> InitiateRunnerPayoutResult
    {
        let callable = try fn("initiateRunnerPayout")
        let result = try await callable.call([
            "amountCents": amountCents,
            "clientRequestId": clientRequestId,
            "instant": instant,
        ] as [String: Any])
        guard let top = result.data as? [String: Any],
              let id = top["stripePayoutId"] as? String else {
            throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid payout response."])
        }
        let status = top["status"] as? String ?? ""
        let method = top["method"] as? String ?? "standard"
        return InitiateRunnerPayoutResult(stripePayoutId: id, status: status, method: method)
    }

    static func getCourierOrderDetail(orderId: String) async throws -> [String: Any] {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getCourierOrderDetail")
        let result = try await callable.call(["orderId": orderId])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        return data
    }

    static func notifyRunnerCanHeadOut(orderId: String, customerFirstName: String?) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("notifyRunnerCanHeadOut")
        var payload: [String: Any] = ["orderId": orderId]
        if let name = customerFirstName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            payload["customerFirstName"] = name
        }
        _ = try await callable.call(payload)
    }

    static func markRunnerArrived(orderId: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            let callable = try fn("markRunnerArrived")
            _ = try await callable.call(["orderId": orderId] as [String: Any])
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                let callable = try fn("markRunnerArrived")
                _ = try await callable.call(["orderId": orderId] as [String: Any])
                return
            }
            throw error
        }
    }

    static func listCourierOrdersPayload() async throws -> [[String: Any]] {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            let callable = try fn("listCourierOrders")
            let result = try await callable.call([:] as [String: Any])
            guard let top = result.data as? [String: Any] else {
                throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
            }
            let orders = top["orders"] as? [[String: Any]] ?? []
            RoomDropFunctionsDiagnostics.logCallableSuccess(
                function: "listCourierOrders",
                detail: "orders=\(orders.count)"
            )
            return orders
        } catch {
            RoomDropFunctionsDiagnostics.logCallableError(error, function: "listCourierOrders")
            throw error
        }
    }

    static func listAvailableCourierOrdersPayload() async throws -> [[String: Any]] {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            let callable = try fn("listAvailableCourierOrders")
            let result = try await callable.call([:] as [String: Any])
            guard let top = result.data as? [String: Any] else {
                throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
            }
            let orders = top["orders"] as? [[String: Any]] ?? []
            RoomDropFunctionsDiagnostics.logCallableSuccess(
                function: "listAvailableCourierOrders",
                detail: "orders=\(orders.count)"
            )
            return orders
        } catch {
            RoomDropFunctionsDiagnostics.logCallableError(error, function: "listAvailableCourierOrders")
            throw error
        }
    }

    static func listPendingDropsForRunnerPayload() async throws -> [[String: Any]] {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            let callable = try fn("listPendingDropsForRunner")
            let result = try await callable.call([:] as [String: Any])
            guard let top = result.data as? [String: Any] else {
                throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
            }
            let orders = top["orders"] as? [[String: Any]] ?? []
            RoomDropFunctionsDiagnostics.logCallableSuccess(
                function: "listPendingDropsForRunner",
                detail: "orders=\(orders.count)"
            )
            return orders
        } catch {
            RoomDropFunctionsDiagnostics.logCallableError(error, function: "listPendingDropsForRunner")
            throw error
        }
    }

    static func commitToPendingDrop(orderId: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            let callable = try fn("commitToPendingDrop")
            _ = try await callable.call(["orderId": orderId] as [String: Any])
            RoomDropFunctionsDiagnostics.logCallableSuccess(
                function: "commitToPendingDrop",
                detail: "orderId=\(orderId)"
            )
        } catch {
            RoomDropFunctionsDiagnostics.logCallableError(error, function: "commitToPendingDrop")
            throw error
        }
    }

    static func ensureOrderChatMeta(orderId: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("ensureOrderChatMeta")
        _ = try await callable.call(["orderId": orderId] as [String: Any])
    }

    static func getOrderRunnerPreview(orderId: String) async throws -> (firstName: String, selfieUrl: String?) {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getOrderRunnerPreview")
        let result = try await callable.call(["orderId": orderId] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        let first = data["firstName"] as? String ?? "Runner"
        let url = data["selfieUrl"] as? String
        return (first, url)
    }

    struct PostDeliveryRatingPrompt: Equatable {
        var shouldPrompt: Bool
        var firstName: String
        var selfieUrl: String?
    }

    static func getPostDeliveryRatingPrompt(orderId: String) async throws -> PostDeliveryRatingPrompt {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getPostDeliveryRatingPrompt")
        let result = try await callable.call(["orderId": orderId] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        let should = data["shouldPrompt"] as? Bool ?? false
        let first = data["firstName"] as? String ?? ""
        let selfie = data["selfieUrl"] as? String
        return PostDeliveryRatingPrompt(shouldPrompt: should, firstName: first, selfieUrl: selfie)
    }

    struct HomePendingRunnerRating: Equatable {
        var show: Bool
        var orderId: String?
        var firstName: String
        var selfieUrl: String?
    }

    static func getHomePendingRunnerRating() async throws -> HomePendingRunnerRating {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getHomePendingRunnerRating")
        let result = try await callable.call([:] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        let show = data["show"] as? Bool ?? false
        let orderId = data["orderId"] as? String
        let first = data["firstName"] as? String ?? ""
        let selfie = data["selfieUrl"] as? String
        return HomePendingRunnerRating(show: show, orderId: orderId, firstName: first, selfieUrl: selfie)
    }

    struct RunnerProfileForCustomer: Equatable {
        var firstName: String
        var selfieUrl: String?
        var phoneE164: String
        var averageRating: Double
        var ratingCount: Int
        var runningSinceMs: Double?
        var completedDropsCount: Int
        var campusId: String?
        var heldKeyBuildingIds: [String]
    }

    static func getRunnerProfileForCustomer(orderId: String) async throws -> RunnerProfileForCustomer {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getRunnerProfileForCustomer")
        let result = try await callable.call(["orderId": orderId] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        return runnerProfileFromCallableData(data)
    }

    static func getRunnerOwnProfile() async throws -> RunnerProfileForCustomer {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getRunnerOwnProfile")
        let result = try await callable.call([:] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        return runnerProfileFromCallableData(data)
    }

    struct RunnerAccessibleBuildings: Equatable {
        struct Building: Equatable, Hashable {
            var buildingId: String
            var title: String
        }

        var campusId: String?
        var buildings: [Building]
    }

    static func getRunnerAccessibleBuildings() async throws -> RunnerAccessibleBuildings {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getRunnerAccessibleBuildings")
        let result = try await callable.call([:] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }

        let campusRaw = (data["campusId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let campusId = (campusRaw?.isEmpty == false) ? campusRaw : nil

        let buildingsRaw = data["buildings"] as? [[String: Any]] ?? []
        let buildings: [RunnerAccessibleBuildings.Building] = buildingsRaw.compactMap { row in
            let bid = (row["buildingId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if bid.isEmpty { return nil }
            let titleRaw = (row["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = titleRaw.isEmpty ? bid : titleRaw
            return .init(buildingId: bid, title: title)
        }

        return RunnerAccessibleBuildings(campusId: campusId, buildings: buildings)
    }

    static func resignAsRunner() async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("resignAsRunner")
        _ = try await callable.call([:] as [String: Any])
    }

    static func setRunnerHeldKeys(campusId: String, heldKeyBuildingIds: [String]) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("setRunnerHeldKeys")
        let result = try await callable.call([
            "campusId": campusId,
            "heldKeyBuildingIds": heldKeyBuildingIds,
        ] as [String: Any])
        guard let data = result.data as? [String: Any], (data["ok"] as? Bool) == true else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid setRunnerHeldKeys response"]
            )
        }
    }

    struct OrderRunnerRatingContext: Equatable {
        var delivered: Bool
        var hasRunner: Bool
        var firstName: String
        var selfieUrl: String?
        var stars: Int?
    }

    static func getOrderRunnerRatingContext(orderId: String) async throws -> OrderRunnerRatingContext {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("getOrderRunnerRatingContext")
        let result = try await callable.call(["orderId": orderId] as [String: Any])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid response"])
        }
        let delivered = data["delivered"] as? Bool ?? false
        let hasRunner = data["hasRunner"] as? Bool ?? false
        let first = data["firstName"] as? String ?? ""
        let selfie = data["selfieUrl"] as? String
        let stars: Int?
        if let s = data["stars"] as? Int {
            stars = s
        } else if let n = data["stars"] as? NSNumber {
            stars = n.intValue
        } else {
            stars = nil
        }
        return OrderRunnerRatingContext(
            delivered: delivered,
            hasRunner: hasRunner,
            firstName: first,
            selfieUrl: selfie,
            stars: stars
        )
    }

    private static func runnerProfileFromCallableData(_ data: [String: Any]) -> RunnerProfileForCustomer {
        let first = data["firstName"] as? String ?? "Runner"
        let selfie = data["selfieUrl"] as? String
        let phone = data["phoneE164"] as? String ?? ""
        let avg: Double
        if let d = data["averageRating"] as? Double {
            avg = d
        } else if let n = data["averageRating"] as? NSNumber {
            avg = n.doubleValue
        } else {
            avg = 0
        }
        let count: Int
        if let c = data["ratingCount"] as? Int {
            count = c
        } else if let n = data["ratingCount"] as? NSNumber {
            count = n.intValue
        } else {
            count = 0
        }
        let runningMs: Double?
        if let d = data["runningSinceMs"] as? Double {
            runningMs = d
        } else if let n = data["runningSinceMs"] as? NSNumber {
            runningMs = n.doubleValue
        } else {
            runningMs = nil
        }
        let drops: Int
        if let c = data["completedDropsCount"] as? Int {
            drops = c
        } else if let n = data["completedDropsCount"] as? NSNumber {
            drops = n.intValue
        } else {
            drops = 0
        }
        let campusId = (data["campusId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let campusParsed: String? = (campusId?.isEmpty == false) ? campusId : nil
        let held: [String]
        if let arr = data["heldKeyBuildingIds"] as? [String] {
            held = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        } else if let arr = data["heldKeyBuildingIds"] as? [Any] {
            held = arr.compactMap { $0 as? String }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        } else {
            held = []
        }

        return RunnerProfileForCustomer(
            firstName: first,
            selfieUrl: selfie,
            phoneE164: phone,
            averageRating: avg,
            ratingCount: count,
            runningSinceMs: runningMs,
            completedDropsCount: drops,
            campusId: campusParsed,
            heldKeyBuildingIds: held
        )
    }

    static func submitRunnerRating(orderId: String, stars: Int) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("submitRunnerRating")
        _ = try await callable.call(["orderId": orderId, "stars": stars] as [String: Any])
    }

    @discardableResult
    static func recordTip(orderId: String, tipAmountCents: Int) async throws -> Bool {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("recordTip")
        let result = try await callable.call(["orderId": orderId, "tipAmountCents": tipAmountCents] as [String: Any])
        let data = result.data as? [String: Any]
        return data?["success"] as? Bool ?? false
    }

    static func updateOrderStatusManual(orderId: String, nextStatus: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            try await performUpdateOrderStatusManualREST(orderId: orderId, nextStatus: nextStatus, forcingRefresh: false)
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                try await performUpdateOrderStatusManualREST(orderId: orderId, nextStatus: nextStatus, forcingRefresh: true)
            } else {
                throw error
            }
        }
    }

    private static func performUpdateOrderStatusManualREST(
        orderId: String,
        nextStatus: String,
        forcingRefresh: Bool
    ) async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: roomDropAuthDomain,
                code: roomDropAuthNotSignedInCode,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in."]
            )
        }
        let token = try await user.getIDToken(forcingRefresh: forcingRefresh)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/updateOrderStatusManual"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }

        let dataPayload: [String: Any] = [
            "orderId": orderId,
            "nextStatus": nextStatus,
        ]
        let envelope: [String: Any] = ["data": dataPayload]
        let body = try JSONSerialization.data(withJSONObject: envelope)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 60

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: genericFailureHint])
        }

        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }

        if !(200 ... 299).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw NSError(
                    domain: FunctionsErrorDomain,
                    code: FunctionsErrorCode.unauthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: dropStartUnauthenticatedHint]
                )
            }
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        let payload = (json["result"] ?? json["data"]) as? [String: Any]
        if let payload, (payload["ok"] as? Bool) == true {
            return
        }
        throw NSError(domain: "RoomDropFunctions", code: 2, userInfo: [NSLocalizedDescriptionKey: "Invalid updateOrderStatusManual response"])
    }

    static func setCourierDeliveryPhotoUrl(orderId: String, downloadUrl: String) async throws {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        do {
            try await performSetCourierDeliveryPhotoUrlREST(
                orderId: orderId,
                downloadUrl: downloadUrl,
                forcingRefresh: false
            )
        } catch {
            if isUnauthenticated(error) {
                try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: true)
                try await performSetCourierDeliveryPhotoUrlREST(
                    orderId: orderId,
                    downloadUrl: downloadUrl,
                    forcingRefresh: true
                )
            } else {
                throw error
            }
        }
    }

    private static func performSetCourierDeliveryPhotoUrlREST(
        orderId: String,
        downloadUrl: String,
        forcingRefresh: Bool
    ) async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: roomDropAuthDomain,
                code: roomDropAuthNotSignedInCode,
                userInfo: [NSLocalizedDescriptionKey: "Not signed in."]
            )
        }
        let token = try await user.getIDToken(forcingRefresh: forcingRefresh)
        guard let pid = FirebaseApp.app()?.options.projectID else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing Firebase project ID"])
        }
        let urlString = "https://\(region)-\(pid).cloudfunctions.net/setCourierDeliveryPhotoUrl"
        guard let url = URL(string: urlString) else {
            throw NSError(domain: "RoomDropFunctions", code: 1, userInfo: [NSLocalizedDescriptionKey: "Bad function URL"])
        }

        let dataPayload: [String: Any] = [
            "orderId": orderId,
            "downloadUrl": downloadUrl,
        ]
        let envelope: [String: Any] = ["data": dataPayload]
        let body = try JSONSerialization.data(withJSONObject: envelope)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 60

        let (respData, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: FunctionsErrorDomain, code: FunctionsErrorCode.unknown.rawValue, userInfo: [NSLocalizedDescriptionKey: genericFailureHint])
        }

        guard let json = try? JSONSerialization.jsonObject(with: respData) as? [String: Any] else {
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        if let err = json["error"] as? [String: Any] {
            let statusName = (err["status"] as? String) ?? "UNKNOWN"
            let message = (err["message"] as? String) ?? statusName
            let code = functionsErrorCode(fromCallableStatus: statusName)
            throw NSError(domain: FunctionsErrorDomain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
        }

        if !(200 ... 299).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw NSError(
                    domain: FunctionsErrorDomain,
                    code: FunctionsErrorCode.unauthenticated.rawValue,
                    userInfo: [NSLocalizedDescriptionKey: dropStartUnauthenticatedHint]
                )
            }
            throw NSError(
                domain: FunctionsErrorDomain,
                code: FunctionsErrorCode.internal.rawValue,
                userInfo: [NSLocalizedDescriptionKey: genericFailureHint]
            )
        }

        let payload = (json["result"] ?? json["data"]) as? [String: Any]
        if let payload, (payload["ok"] as? Bool) == true {
            return
        }
        throw NSError(
            domain: "RoomDropFunctions",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "Invalid setCourierDeliveryPhotoUrl response"]
        )
    }

    static func checkRunnerStudentIdAvailable(studentIdNumber: String) async throws -> Bool {
        try await prepareCallableAuth(requireNonAnonymous: true, forcingRefresh: false)
        let callable = try fn("checkRunnerStudentIdAvailable")
        let result = try await callable.call([
            "studentIdNumber": studentIdNumber,
        ] as [String: Any])
        guard let data = result.data as? [String: Any],
              let available = data["available"] as? Bool else {
            throw NSError(
                domain: "RoomDropFunctions",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid checkRunnerStudentIdAvailable response"]
            )
        }
        return available
    }

    static func checkBuildingAvailability(campusId: String, buildingId: String) async -> Bool {
        do {
            try await prepareCallableAuth(requireNonAnonymous: false, forcingRefresh: false)
            let callable = try fn("checkBuildingAvailability")
            let result = try await callable.call([
                "campusId": campusId,
                "buildingId": buildingId,
            ] as [String: Any])
            guard let data = result.data as? [String: Any],
                  let available = data["available"] as? Bool else {
                return true
            }
            return available
        } catch {
            return true
        }
    }
}
