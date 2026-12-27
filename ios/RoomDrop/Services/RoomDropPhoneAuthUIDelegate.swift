import UIKit
import FirebaseAuth

final class RoomDropPhoneAuthUIDelegate: NSObject, AuthUIDelegate {
    static let shared = RoomDropPhoneAuthUIDelegate()

    private override init() {
        super.init()
    }

    func present(_ viewControllerToPresent: UIViewController, animated flag: Bool, completion: (() -> Void)?) {
        guard let presenter = Self.topViewController() else {
            completion?()
            return
        }
        presenter.present(viewControllerToPresent, animated: flag, completion: completion)
    }

    func dismiss(animated flag: Bool, completion: (() -> Void)?) {
        guard let top = Self.topViewController(), top.presentingViewController != nil else {
            completion?()
            return
        }
        top.dismiss(animated: flag, completion: completion)
    }

    private static func topViewController() -> UIViewController? {
        guard let root = keyWindow?.rootViewController else { return nil }
        var top = root
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}
