import Foundation
import OSLog

enum RoomDropConnectDiagnostics {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "RoomDrop",
        category: "connect.payoutUI"
    )

    static func maskAcctSuffix(_ full: String?) -> String {
        guard let full, full.hasPrefix("acct_"), full.count > 6 else { return full ?? "nil" }
        return "…\(full.suffix(6))"
    }

    static func logFirestoreMirror(
        courierDocId: String?,
        stripeAccountType: String?,
        stripeConnectAccountId: String?,
        stripePayoutsEnabled: Bool,
        stripeRequirementsPastDue: Bool
    ) {
        let isLegacyExpress = stripeAccountType == "express"
        let nativeDefault = !isLegacyExpress
        logger.info(
            """
            courier=\(courierDocId ?? "?") \
            stripeAccountType=\(stripeAccountType ?? "nil") \
            nativeInAppDefault=\(String(nativeDefault)) \
            payoutsEnabled=\(String(stripePayoutsEnabled)) \
            requirementsPastDue=\(String(stripeRequirementsPastDue)) \
            acct=\(maskAcctSuffix(stripeConnectAccountId))
            """
        )
    }

    static func logPayoutCardBranch(isNativeInAppBranch: Bool, expressButtonTitle: String) {
        if isNativeInAppBranch {
            logger.info("payout card: native onboarding")
        } else {
            logger.info("payout card: hosted onboarding, button=\(expressButtonTitle)")
        }
    }

    static func logRequestingHostedLink(kind: String) {
        logger.notice("requesting hosted link: \(kind)")
    }

    static func logOpenedHostedURL(kind: String, url: URL) {
        let host = url.host ?? "(no host)"
        logger.info(
            "opened hosted link: \(kind) host=\(host)"
        )
    }

    static func logPresentingNativeOnboarding(reason: String) {
        logger.info("presenting native onboarding: \(reason)")
    }

    static func logExpressHostedButtonTapped(buttonTitle: String) {
        logger.notice("hosted payout button tapped: \(buttonTitle)")
    }
}
