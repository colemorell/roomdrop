import SwiftUI

struct AccountDeliveryPreferenceCard: View {
    @Binding var selection: String
    var onChange: (String) -> Void

    private let cornerRadius: CGFloat = 16

    private var options: [(id: String, title: String)] {
        [
            ("leave_at_door", "Leave at door"),
            ("hand_to_me",    "Hand it to me"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Drop-off")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                .padding(.top, 14)
                .padding(.bottom, 6)

            ForEach(Array(options.enumerated()), id: \.element.id) { idx, opt in
                if idx > 0 { Divider() }
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    guard selection != opt.id else { return }
                    selection = opt.id
                    onChange(opt.id)
                } label: {
                    HStack(alignment: .center, spacing: 12) {
                        Text(opt.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                        Spacer(minLength: 0)
                        Image(systemName: selection == opt.id ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(selection == opt.id ? RoomDropTheme.cta : RoomDropTheme.secondaryLabel75)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }
}
