import SwiftUI
import UIKit

struct RoomDropTabNavigationBarChrome: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        Self.applyChrome(toHost: uiViewController, attempt: 0)
    }

    private static var useScrollEdgeFriendlyChrome: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26
    }

    private static func applyChrome(toHost vc: UIViewController, attempt: Int) {
        DispatchQueue.main.async {
            guard let nav = navigationController(containing: vc) else {
                if attempt < 10 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        applyChrome(toHost: vc, attempt: attempt + 1)
                    }
                }
                return
            }
            if useScrollEdgeFriendlyChrome {
                applyScrollEdgeFriendlyChrome(to: nav)
            } else {
                applyOpaqueTabRootChrome(to: nav)
            }
        }
    }

    private static func applyScrollEdgeFriendlyChrome(to nav: UINavigationController) {
        let largeParagraph = NSMutableParagraphStyle()
        largeParagraph.alignment = .left
        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.alignment = .left
        let largeAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.black,
            .paragraphStyle: largeParagraph,
        ]
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.black,
            .paragraphStyle: titleParagraph,
        ]

        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        standard.largeTitleTextAttributes = largeAttrs
        standard.titleTextAttributes = titleAttrs
        standard.shadowColor = .clear
        standard.shadowImage = UIImage()

        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.largeTitleTextAttributes = largeAttrs
        scrollEdge.titleTextAttributes = titleAttrs
        scrollEdge.shadowColor = .clear
        scrollEdge.shadowImage = UIImage()

        nav.navigationBar.standardAppearance = standard
        nav.navigationBar.scrollEdgeAppearance = scrollEdge
        nav.navigationBar.compactAppearance = standard
        nav.navigationBar.compactScrollEdgeAppearance = scrollEdge
        nav.navigationBar.tintColor = RoomDropTheme.ctaUIColor
        nav.navigationBar.overrideUserInterfaceStyle = .light
    }

    private static func applyOpaqueTabRootChrome(to nav: UINavigationController) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = .white
        let largeParagraph = NSMutableParagraphStyle()
        largeParagraph.alignment = .left
        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.alignment = .left
        appearance.largeTitleTextAttributes = [
            .foregroundColor: UIColor.black,
            .paragraphStyle: largeParagraph,
        ]
        appearance.titleTextAttributes = [
            .foregroundColor: UIColor.black,
            .paragraphStyle: titleParagraph,
        ]
        appearance.shadowColor = .clear
        appearance.shadowImage = UIImage()

        nav.navigationBar.standardAppearance = appearance
        nav.navigationBar.scrollEdgeAppearance = appearance
        nav.navigationBar.compactAppearance = appearance
        nav.navigationBar.compactScrollEdgeAppearance = appearance
        nav.navigationBar.tintColor = RoomDropTheme.ctaUIColor
        nav.navigationBar.overrideUserInterfaceStyle = .light
    }

    private static func navigationController(containing vc: UIViewController) -> UINavigationController? {
        var current: UIViewController? = vc
        for _ in 0 ..< 12 {
            if let nav = current as? UINavigationController { return nav }
            current = current?.parent
        }
        return vc.navigationController
    }
}

extension View {
    @ViewBuilder
    func liquidGlassNavigationBarChrome() -> some View {
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 {
            self.background(RoomDropTabNavigationBarChrome().frame(width: 0, height: 0))
        } else {
            self
                .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .background(RoomDropTabNavigationBarChrome().frame(width: 0, height: 0))
        }
    }

    @ViewBuilder
    func roomDropInlineLargeNavigationTitle() -> some View {
        if #available(iOS 17.0, *) {
            self.toolbarTitleDisplayMode(.inlineLarge)
        } else {
            self.navigationBarTitleDisplayMode(.large)
        }
    }
}
