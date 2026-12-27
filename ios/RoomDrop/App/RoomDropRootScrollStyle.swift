import SwiftUI

private struct RoomDropTabRootScrollStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoomDropTheme.background)
    }
}

extension View {
    func roomDropTabRootScrollStyle() -> some View {
        modifier(RoomDropTabRootScrollStyle())
    }
}
