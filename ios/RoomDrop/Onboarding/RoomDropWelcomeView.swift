import SwiftUI

struct RoomDropWelcomeView: View {
    let onContinueAsGuest: () -> Void
    let onSignUp: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geo in
            let bleedHeight = geo.size.height + geo.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                Image("WelcomeScreen")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: bleedHeight)
                    .clipped()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                Color.black.opacity(0.20)
                    .frame(width: geo.size.width, height: bleedHeight)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.5),
                        .init(color: .black.opacity(0.95), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: geo.size.width, height: bleedHeight)
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 16) {
                    Spacer(minLength: geo.size.height * 0.42)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Welcome to")
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)

                        HStack(alignment: .center, spacing: 0) {
                            Image("BrandLogoWhite")
                                .resizable()
                                .scaledToFit()
                                .frame(
                                    maxWidth: min(248, geo.size.width * 0.58),
                                    alignment: .leading
                                )
                                .shadow(color: .black.opacity(0.35), radius: 16, y: 4)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("We’re glad you’re here. Let’s get you started.")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                        .padding(.top, 4)

                    VStack(spacing: 12) {
                        Button(action: onContinueAsGuest) {
                            Text("Continue as guest")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.white)

                        Button(action: onSignUp) {
                            Text("Sign in or create account")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                    }
                    .padding(.top, 22)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("By continuing, you agree to the RoomDrop terms.")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(.white.opacity(0.9))

                        Button("Terms & Conditions") {
                            if let url = URL(string: "https://roomdrop.example.com/legal/terms-of-service") {
                                openURL(url)
                            }
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    }
                    .padding(.top, 10)

                    Spacer()
                }
                .padding(.horizontal, geo.size.width * 0.08)
            }
        }
        .ignoresSafeArea()
    }
}

#Preview {
    RoomDropWelcomeView(onContinueAsGuest: {}, onSignUp: {})
}
