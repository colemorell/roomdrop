import FirebaseFirestore
import FirebaseFunctions
import Foundation

enum RunnerStripeConnectService {
    struct ExternalAccountInfo {
        let id: String
        let objectType: String
        let last4: String
        let bankName: String?
        let brand: String?
    }

    struct IndividualPrefill {
        let firstName: String?
        let lastName: String?
        let dobDay: Int?
        let dobMonth: Int?
        let dobYear: Int?
        let addressLine1: String?
        let addressCity: String?
        let addressState: String?
        let addressZip: String?
    }

    struct AccountStatus {
        struct PayoutInfo: Identifiable {
            let id: String
            let amountCents: Int
            let currency: String
            let status: String
            let method: String
            let arrivalDate: Int?
            let created: Int?
            let description: String?
            let failureMessage: String?
        }

        let hasAccount: Bool
        let accountType: String?
        let payoutsEnabled: Bool
        let detailsSubmitted: Bool
        let currentlyDue: [String]
        let pastDue: [String]
        let disabledReason: String?
        let externalAccounts: [ExternalAccountInfo]
        let individualPrefill: IndividualPrefill?
        let recentPayouts: [PayoutInfo]
    }

    static func initCustomAccount() async throws {
        let fn = Functions.functions().httpsCallable("initStripeCustomAccount")
        _ = try await fn.call([:])
    }

    static func submitPersonalInfo(
        firstName: String,
        lastName: String,
        dobDay: Int,
        dobMonth: Int,
        dobYear: Int,
        addressLine1: String,
        addressCity: String,
        addressState: String,
        addressZip: String,
        ssnLast4: String
    ) async throws {
        let fn = Functions.functions().httpsCallable("submitStripePersonalInfo")
        _ = try await fn.call([
            "firstName": firstName,
            "lastName": lastName,
            "dobDay": dobDay,
            "dobMonth": dobMonth,
            "dobYear": dobYear,
            "addressLine1": addressLine1,
            "addressCity": addressCity,
            "addressState": addressState,
            "addressZip": addressZip,
            "ssnLast4": ssnLast4,
        ] as [String: Any])
    }

    static func attachBankAccount(routingNumber: String, accountNumber: String) async throws {
        let fn = Functions.functions().httpsCallable("attachStripeBankAccount")
        _ = try await fn.call([
            "routingNumber": routingNumber,
            "accountNumber": accountNumber,
        ])
    }

    static func attachDebitCard(stripeTokenId: String) async throws {
        guard stripeTokenId.hasPrefix("tok_") else {
            throw NSError(domain: "RoomDrop", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Invalid Stripe token."])
        }
        let fn = Functions.functions().httpsCallable("attachStripeDebitCard")
        _ = try await fn.call(["tokenId": stripeTokenId])
    }

    static func acceptTos() async throws {
        let fn = Functions.functions().httpsCallable("acceptStripeTos")
        _ = try await fn.call([:])
    }

    static func getAccountStatus() async throws -> AccountStatus {
        let fn = Functions.functions().httpsCallable("getStripeAccountStatus")
        let result = try await fn.call([:])
        guard let data = result.data as? [String: Any] else {
            throw NSError(domain: "RoomDrop", code: 2,
                userInfo: [NSLocalizedDescriptionKey: "Could not read account status."])
        }
        let hasAccount = data["hasAccount"] as? Bool ?? false
        let externalRaw = data["externalAccounts"] as? [[String: Any]] ?? []
        let external = externalRaw.map { ea in
            ExternalAccountInfo(
                id: ea["id"] as? String ?? "",
                objectType: ea["objectType"] as? String ?? "",
                last4: ea["last4"] as? String ?? "",
                bankName: ea["bankName"] as? String,
                brand: ea["brand"] as? String
            )
        }
        let payoutRaw = data["recentPayouts"] as? [[String: Any]] ?? []
        let recentPayouts = payoutRaw.map { row in
            let amount = (row["amountCents"] as? NSNumber)?.intValue ?? (row["amountCents"] as? Int) ?? 0
            return AccountStatus.PayoutInfo(
                id: row["id"] as? String ?? UUID().uuidString,
                amountCents: amount,
                currency: row["currency"] as? String ?? "usd",
                status: row["status"] as? String ?? "unknown",
                method: row["method"] as? String ?? "standard",
                arrivalDate: (row["arrivalDate"] as? NSNumber)?.intValue ?? (row["arrivalDate"] as? Int),
                created: (row["created"] as? NSNumber)?.intValue ?? (row["created"] as? Int),
                description: row["description"] as? String,
                failureMessage: row["failureMessage"] as? String
            )
        }
        let prefillRaw = data["individualPrefill"] as? [String: Any]
        let individualPrefill: IndividualPrefill? = prefillRaw.map { p in
            IndividualPrefill(
                firstName: p["firstName"] as? String,
                lastName: p["lastName"] as? String,
                dobDay: (p["dobDay"] as? NSNumber)?.intValue,
                dobMonth: (p["dobMonth"] as? NSNumber)?.intValue,
                dobYear: (p["dobYear"] as? NSNumber)?.intValue,
                addressLine1: p["addressLine1"] as? String,
                addressCity: p["addressCity"] as? String,
                addressState: p["addressState"] as? String,
                addressZip: p["addressZip"] as? String
            )
        }

        return AccountStatus(
            hasAccount: hasAccount,
            accountType: data["accountType"] as? String,
            payoutsEnabled: data["payoutsEnabled"] as? Bool ?? false,
            detailsSubmitted: data["detailsSubmitted"] as? Bool ?? false,
            currentlyDue: data["currentlyDue"] as? [String] ?? [],
            pastDue: data["pastDue"] as? [String] ?? [],
            disabledReason: data["disabledReason"] as? String,
            externalAccounts: external,
            individualPrefill: individualPrefill,
            recentPayouts: recentPayouts
        )
    }

    static func setPrimaryPayoutMethod(externalAccountId: String) async throws {
        let fn = Functions.functions().httpsCallable("setRunnerPayoutPrimaryMethod")
        _ = try await fn.call(["externalAccountId": externalAccountId])
    }
}
