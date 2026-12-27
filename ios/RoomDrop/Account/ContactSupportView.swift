import SwiftUI

struct ContactSupportView: View {
    @Environment(\.openURL) private var openURL

    private static let websiteURL = URL(string: "https://roomdrop.example.com")

    private enum SupportFlowPhase: Equatable {
        case composing
        case outcome(SupportContactChannel)
    }

    @State private var issueDescription = ""
    @State private var editorHeight: CGFloat = 140
    @State private var flowPhase: SupportFlowPhase = .composing

    private var trimmedIssue: String {
        issueDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canContinue: Bool {
        !trimmedIssue.isEmpty
    }

    var body: some View {
        ScrollView {
            HStack {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 20) {
                    switch flowPhase {
                    case .composing:
                        composingContent
                    case .outcome(let channel):
                        outcomeContent(channel: channel)
                    }
                }
                .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
                Spacer(minLength: 0)
            }
            .roomDropScrollHStackFullWidth()
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.vertical, 16)
        }
        .modifier(RoomDropSoftTopScrollEdgeEffect())
        .background(RoomDropTheme.background)
        .navigationTitle("Contact support")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if let url = Self.websiteURL {
                        openURL(url)
                    }
                } label: {
                    Image(systemName: "globe")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .accessibilityLabel("Open roomdrop.example.com in Safari")
            }
        }
    }

    private var composingContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Tell us what’s going on")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            Text("Describe your issue. We’ll figure out the best way to help before opening anything.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                Text("What’s going on?")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(RoomDropTheme.background)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.2), lineWidth: 1)

                        RoomDropMeasuredTextEditor(
                            text: $issueDescription,
                            width: geo.size.width,
                            height: $editorHeight,
                            minHeight: 120
                        )
                    }
                    .frame(height: editorHeight)
                }
                .frame(height: editorHeight)
            }

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                let channel = RoomDropSupportRouter.suggestedChannel(forUserDescription: trimmedIssue)
                flowPhase = .outcome(channel)
            } label: {
                Text("Continue")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .disabled(!canContinue)
        }
    }

    private func outcomeContent(channel: SupportContactChannel) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            switch channel {
            case .phone:
                Text("This sounds urgent")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text("Please call us now so we can help right away.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(RoomDropSupportRouter.supportPhoneDisplay)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    openURL(RoomDropSupportRouter.supportPhoneTelURL)
                } label: {
                    Text("Call \(RoomDropSupportRouter.supportPhoneDisplay)")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)

            case .email:
                Text("Email works great for this")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text("We’ll open Mail with your message so you can send it to our team.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if let url = mailtoURL() {
                        openURL(url)
                    }
                } label: {
                    Text("Continue in Mail")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
            }

            Button("Edit message") {
                flowPhase = .composing
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(RoomDropTheme.cta)
            .padding(.top, 4)
        }
    }

    private func mailtoURL() -> URL? {
        let subject = "RoomDrop support"
        var allowed = CharacterSet.urlQueryAllowed
        allowed.insert(charactersIn: " ")
        guard let subjectEnc = subject.addingPercentEncoding(withAllowedCharacters: allowed),
              let bodyEnc = trimmedIssue.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "mailto:\(RoomDropSupportRouter.supportEmail)?subject=\(subjectEnc)&body=\(bodyEnc)")
    }
}

private struct RoomDropSoftTopScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
    }
}

#Preview {
    NavigationStack {
        ContactSupportView()
    }
}
