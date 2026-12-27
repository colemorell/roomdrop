import SwiftUI

struct RoomDropOnboardingContainer: View {
    let mode: RoomDropOnboardingMode
    let onExit: () -> Void
    let onFinished: () -> Void

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            Group {
                if #available(iOS 26, *) {
                    NavigationStack {
                        RoomDropOnboardingFlowView(
                            mode: mode,
                            onExit: onExit,
                            onFinished: onFinished
                        )
                    }
                } else {
                    RoomDropOnboardingFlowView(
                        mode: mode,
                        onExit: onExit,
                        onFinished: onFinished
                    )
                }
            }
            .navigationBarBackButtonHidden(true)
            .interactiveDismissDisabled(true)
        }
    }
}
