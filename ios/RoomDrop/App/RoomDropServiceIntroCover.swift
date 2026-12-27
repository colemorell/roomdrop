import SwiftUI
import UIKit

struct RoomDropServiceIntroCover: View {
    var onClose: () -> Void

    @Environment(\.openURL) private var openURL

    private static let websiteURL = URL(string: "https://roomdrop.example.com")


    var body: some View {
        GeometryReader { geo in
            let headerMinHeight = geo.size.height * 0.25
            NavigationStack {
                ScrollView {
                    VStack(spacing: 0) {
                        ctaHeaderBlock(minHeight: headerMinHeight)

                        mainScrollContent

                        continuePillButton
                            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            .padding(.top, 28)
                            .padding(.bottom, 36)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .background(RoomDropTheme.background)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("", systemImage: "xmark") {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onClose()
                        }
                        .accessibilityLabel("Close")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("", systemImage: "globe") {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            if let url = Self.websiteURL {
                                openURL(url)
                            }
                        }
                        .accessibilityLabel("Open roomdrop.example.com in Safari")
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .tint(.white)
            }
            .ignoresSafeArea(edges: .top)
        }
        .ignoresSafeArea(edges: [.top, .bottom])
    }

    private func ctaHeaderBlock(minHeight: CGFloat) -> some View {
        ZStack {
            RoomDropTheme.cta
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    Image("BrandLogoWhite")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 168, maxHeight: 56)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 24)
        }
        .frame(minHeight: minHeight)
        .frame(maxWidth: .infinity)
    }

    private var mainScrollContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("How RoomDrop works")
                .font(.title.weight(.bold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)

            sectionTitle("1. Send as a gift")
                .padding(.top, 24)

            (
                Text("At checkout, choose ") +
                Text("Send as a gift").fontWeight(.semibold) +
                Text(" — you’ll paste our number in the next step.")
            )
            .font(.body)
            .foregroundStyle(RoomDropTheme.primaryLabel)
            .padding(.top, 8)
            .fixedSize(horizontal: false, vertical: true)

            sectionTitle("2. Paste our number")
                .padding(.top, 28)

            Text("After you start a drop in RoomDrop, put the number we show into the gift recipient field in your delivery app.")
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)

            sectionTitle("3. Wait for your runner")
                .padding(.top, 28)

            (
                Text("We’ll notify you when a runner claims your order. Track it in ") +
                Text("Drops").fontWeight(.semibold) +
                Text(".")
            )
            .font(.body)
            .foregroundStyle(RoomDropTheme.primaryLabel)
            .padding(.top, 8)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
        .padding(.top, 20)
    }

    private var continuePillButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onClose()
        } label: {
            Text("Continue")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
        .frame(maxWidth: RoomDropTheme.maxFormWidth)
        .frame(maxWidth: .infinity)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.headline.weight(.semibold))
            .foregroundStyle(RoomDropTheme.primaryLabel)
    }
}

#Preview {
    RoomDropServiceIntroCover(onClose: {})
}
