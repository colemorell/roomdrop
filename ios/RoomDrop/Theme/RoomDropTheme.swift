import SwiftUI
import UIKit

enum RoomDropTheme {
    static let cta = Color(red: 225 / 255, green: 0 / 255, blue: 0 / 255)
    static let ctaUIColor = UIColor(red: 225 / 255, green: 0 / 255, blue: 0 / 255, alpha: 1)
    static let background = Color.white
    static let groupedFill = Color(red: 241 / 255, green: 241 / 255, blue: 241 / 255)
    static let cardStrokeLineWidth: CGFloat = 1
    static let primaryLabel = Color.black
    static let maxFormWidth: CGFloat = 500
    static var maxReadableColumnWidth: CGFloat {
        min(maxFormWidth, UIScreen.main.bounds.width)
    }
    static var screenEdgePadding: CGFloat {
        let screenWidth = UIScreen.main.bounds.width
        if screenWidth >= 430 { return 24 }
        if screenWidth >= 393 { return 22 }
        return 20
    }
    static let tabBarScrollBottomExtra: CGFloat = 28
    static let cardInnerPadding: CGFloat = 16
    static let secondaryLabel75 = Color.black.opacity(0.75)
    static let ctaCapsuleHeight: CGFloat = 50
    static let ctaCapsuleHeightCompact: CGFloat = 42
}

private struct RoomDropStrokedCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(RoomDropTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
            )
    }
}

extension View {
    func roomDropStrokedCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(RoomDropStrokedCardModifier(cornerRadius: cornerRadius))
    }

    func roomDropScrollHStackFullWidth() -> some View {
        frame(maxWidth: .infinity)
    }

    func roomDropMagazineArticleColumn() -> some View {
        padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: RoomDropTheme.maxReadableColumnWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }
}
