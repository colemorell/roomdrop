import SwiftUI

struct RoomDropSplashView: View {
    @EnvironmentObject private var router: RoomDropRouter
    @EnvironmentObject private var authState: AuthState
    @State private var splashContentOpacity: CGFloat = 1

    var body: some View {
        ZStack {
            RoomDropTheme.background
                .ignoresSafeArea()

            VStack {
                Spacer(minLength: 0)
                Image("RoomDropRedIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 80, height: 80)
                    .accessibilityLabel("RoomDrop")
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .compositingGroup()
        .opacity(splashContentOpacity)
        .task {
            await runSplashSequence()
        }
    }

    private func runSplashSequence() async {
        while await MainActor.run(body: { authState.loading }) {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        let duration: CGFloat = 0.22
        await MainActor.run {
            withAnimation(.easeOut(duration: duration)) {
                splashContentOpacity = 0
            }
        }
        let ns = UInt64((duration + 0.05) * 1_000_000_000)
        try? await Task.sleep(nanoseconds: ns)
        await MainActor.run {
            router.completeSplash()
        }
    }
}

#Preview {
    RoomDropSplashView()
        .environmentObject(RoomDropRouter())
        .environmentObject(AuthState())
}
