import PassKit
import StripeApplePay
import StripeCore
import UIKit

enum RoomDropApplePayMerchant {
    static let identifier = "merchant.com.example.roomdrop"
}

enum RoomDropPaymentSheetError: LocalizedError, Equatable {
    case noKeyWindow
    case applePayUnavailable
    case canceled

    var errorDescription: String? {
        switch self {
        case .noKeyWindow:
            return "Couldn’t open Apple Pay. Try again."
        case .applePayUnavailable:
            return "Apple Pay isn’t available on this device. Add a card in Wallet or try again."
        case .canceled:
            return "Payment canceled."
        }
    }
}

private final class RoomDropApplePayCoordinator: NSObject, ApplePayContextDelegate {
    let clientSecret: String
    let onFinished: (Result<Void, Error>) -> Void

    init(clientSecret: String, onFinished: @escaping (Result<Void, Error>) -> Void) {
        self.clientSecret = clientSecret
        self.onFinished = onFinished
    }

    func applePayContext(
        _: STPApplePayContext,
        didCreatePaymentMethod _: StripeAPI.PaymentMethod,
        paymentInformation _: PKPayment,
        completion: @escaping STPIntentClientSecretCompletionBlock
    ) {
        completion(clientSecret, nil)
    }

    func applePayContext(
        _: STPApplePayContext,
        didCompleteWith status: STPApplePayContext.PaymentStatus,
        error: Error?
    ) {
        switch status {
        case .success:
            onFinished(.success(()))
        case .userCancellation:
            onFinished(.failure(RoomDropPaymentSheetError.canceled))
        case .error:
            onFinished(.failure(error ?? RoomDropPaymentSheetError.applePayUnavailable))
        }
    }
}

enum RoomDropDropPaymentPresenter {
    private static var activeCoordinator: RoomDropApplePayCoordinator?

    static func presentPaymentSheet(
        clientSecret: String,
        publishableKey: String,
        amountCents: Int,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        StripeAPI.defaultPublishableKey = publishableKey

        let paymentRequest = StripeAPI.paymentRequest(
            withMerchantIdentifier: RoomDropApplePayMerchant.identifier,
            country: "US",
            currency: "USD"
        )

        let totalAmount = NSDecimalNumber(value: Double(amountCents)).dividing(by: NSDecimalNumber(value: 100))
        paymentRequest.paymentSummaryItems = [
            PKPaymentSummaryItem(label: "RoomDrop", amount: totalAmount),
        ]
        paymentRequest.merchantCapabilities = [.capability3DS, .capabilityCredit, .capabilityDebit]

        let coordinator = RoomDropApplePayCoordinator(clientSecret: clientSecret) { result in
            activeCoordinator = nil
            completion(result)
        }
        activeCoordinator = coordinator

        guard let context = STPApplePayContext(paymentRequest: paymentRequest, delegate: coordinator) else {
            activeCoordinator = nil
            completion(.failure(RoomDropPaymentSheetError.applePayUnavailable))
            return
        }

        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first {
            context.presentApplePay(from: window, completion: nil)
        } else {
            activeCoordinator = nil
            completion(.failure(RoomDropPaymentSheetError.noKeyWindow))
        }
    }
}
