import SwiftUI
import UIKit

struct RoomDropTabBarKeyboardAnchor: ViewModifier {
    @State private var bottomOverlap: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(y: bottomOverlap)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                bottomOverlap = Self.overlapHeight(from: note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidChangeFrameNotification)) { note in
                bottomOverlap = Self.overlapHeight(from: note)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                bottomOverlap = 0
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
                bottomOverlap = 0
            }
            .onReceive(NotificationCenter.default.publisher(for: .roomDropShowTabBar)) { _ in
                bottomOverlap = 0
            }
    }

    private static func overlapHeight(from notification: Notification) -> CGFloat {
        guard let frameEnd = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return 0 }
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows)
            .first(where: { $0.isKeyWindow }) {
            let kbInWindow = window.convert(frameEnd, from: nil)
            let overlap = window.bounds.maxY - kbInWindow.minY
            return max(0, overlap)
        }
        let screen = UIScreen.main.bounds
        return max(0, frameEnd.intersection(screen).height)
    }
}

extension View {
    func roomDropTabBarPinnedUnderKeyboard() -> some View {
        modifier(RoomDropTabBarKeyboardAnchor())
    }
}
