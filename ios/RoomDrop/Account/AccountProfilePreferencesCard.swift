import Combine
import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class RoomDropProfilePreferenceStatus: ObservableObject {
    @Published private(set) var pushOn = false

    init() {
        Task { await syncPush() }
    }

    func refreshAll() async {
        await syncPush()
    }

    private func syncPush() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        pushOn = settings.authorizationStatus == .authorized
    }

    func setPushToggle(_ turnOn: Bool) {
        if turnOn {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
                Task { @MainActor in await self.syncPush() }
            }
        } else {
            Self.openSystemSettings()
        }
    }

    private static func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

struct AccountProfilePreferencesCard: View {
    @ObservedObject var permissionStatus: RoomDropProfilePreferenceStatus
    @Binding var emailReceiptsEnabled: Bool
    var onEmailReceiptsChange: (Bool) -> Void

    private let cornerRadius: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            preferenceRow(
                title: "Push notifications",
                isOn: Binding(
                    get: { permissionStatus.pushOn },
                    set: { permissionStatus.setPushToggle($0) }
                )
            )
            Divider()
            preferenceRow(
                title: "Email receipts",
                isOn: Binding(
                    get: { emailReceiptsEnabled },
                    set: { new in
                        emailReceiptsEnabled = new
                        onEmailReceiptsChange(new)
                    }
                )
            )
        }
        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private func preferenceRow(title: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(RoomDropTheme.cta)
        }
        .padding(.vertical, 14)
    }
}
