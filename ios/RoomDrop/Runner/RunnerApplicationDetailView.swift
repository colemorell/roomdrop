import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore

struct RunnerApplicationDetailView: View {
    @State private var record: RunnerApplicationRecord?
    @State private var listener: ListenerRegistration?
    @State private var userPrefsListener: ListenerRegistration?
    @State private var notifyNewDropAlerts = true
    @State private var errorText: String?
    @State private var loading = true
    @State private var goReapply = false

    private let cardCornerRadius: CGFloat = 16
    private let rowVerticalPadding: CGFloat = 16

    var body: some View {
        Group {
            if let errorText {
                ContentUnavailableView(
                    "Couldn’t load application",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorText)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if loading {
                RoomDropSplashSpinner(caption: "Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let record {
                applicationScrollContent(record: record)
            } else {
                ContentUnavailableView(
                    "No application",
                    systemImage: "doc.text",
                    description: Text("You don’t have a runner application yet.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(RoomDropTheme.background)
        .navigationTitle("Runner application")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .navigationDestination(isPresented: $goReapply) {
            RunnerApplicationFlowView(startFromSelfieStep: true)
        }
        .onAppear { attachListener() }
        .onDisappear {
            listener?.remove()
            listener = nil
            userPrefsListener?.remove()
            userPrefsListener = nil
        }
    }

    private func applicationScrollContent(record: RunnerApplicationRecord) -> some View {
        ScrollView {
            HStack {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 20) {
                    sectionColumn(title: "Status") {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .center) {
                                Text(statusTitle(record.status))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                                Spacer(minLength: 12)
                                statusBadge(record.status)
                            }
                            .padding(.vertical, rowVerticalPadding)

                            if record.status == .rejected, let note = record.rejectionNote, !note.isEmpty {
                                Divider()
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("Message from the team")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                    Text(note)
                                        .font(.body)
                                        .foregroundStyle(RoomDropTheme.primaryLabel)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, rowVerticalPadding)
                            }

                            if let submitted = record.submittedAt {
                                Divider()
                                detailValueRow(
                                    label: "Submitted",
                                    value: submitted.formatted(date: .abbreviated, time: .shortened)
                                )
                            }
                        }
                        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoomDropTheme.background)
                        .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
                        )
                    }

                    if record.status == .approved {
                        sectionColumn(title: "Notifications") {
                            VStack(alignment: .leading, spacing: 0) {
                                HStack(alignment: .center, spacing: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("New drop alerts")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(RoomDropTheme.primaryLabel)
                                        Text("Notify when a pickup is available to claim")
                                            .font(.caption)
                                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 8)
                                    Toggle("", isOn: newDropAlertsBinding)
                                        .labelsHidden()
                                        .tint(RoomDropTheme.cta)
                                }
                                .padding(.vertical, rowVerticalPadding)
                            }
                            .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoomDropTheme.background)
                            .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                                    .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
                            )
                        }
                    }

                    sectionColumn(title: "Details") {
                        VStack(alignment: .leading, spacing: 0) {
                            if let email = record.applicantEmail {
                                detailValueRow(label: "Email", value: email)
                                Divider()
                            }
                            if let res = record.residenceDisplayName {
                                detailValueRow(label: "Residence", value: res)
                                Divider()
                            }
                            if let num = record.studentIdNumber, !num.isEmpty {
                                detailValueRow(label: "ID number", value: num)
                                Divider()
                            }
                            detailValueRow(
                                label: "Selfie",
                                value: (record.selfieImageUrl ?? "").isEmpty ? "—" : "Uploaded"
                            )
                            Divider()
                            detailValueRow(
                                label: "Student ID",
                                value: (record.studentIdImageUrl ?? "").isEmpty ? "—" : "Uploaded"
                            )
                        }
                        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoomDropTheme.background)
                        .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
                        )
                    }
                    if record.status == .withdrawn {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            goReapply = true
                        } label: {
                            Text("Run again")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                    }
                    if record.status == .rejected {
                        if record.canReapplyAfterRejection {
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                goReapply = true
                            } label: {
                                Text("Resubmit application")
                                    .font(.system(size: 17, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 54)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(RoomDropTheme.cta)
                        } else {
                            Text("Re-application isn’t available for this account. Contact support if you have questions.")
                                .font(.subheadline)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
                Spacer(minLength: 0)
            }
            .roomDropScrollHStackFullWidth()
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(RoomDropTheme.background)
    }

    private func sectionColumn(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
            content()
        }
    }

    private func detailValueRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.body)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            Spacer(minLength: 8)
            Text(value)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, rowVerticalPadding)
    }

    private var newDropAlertsBinding: Binding<Bool> {
        Binding(
            get: { notifyNewDropAlerts },
            set: { new in
                notifyNewDropAlerts = new
                saveNotifyAvailableOrdersPreference(new)
            }
        )
    }

    private func attachListener() {
        guard listener == nil else { return }
        guard let ref = RunnerApplicationService.applicationDocument() else {
            loading = false
            errorText = "Not signed in."
            return
        }
        listener = ref.addSnapshotListener { snap, err in
            if let err {
                errorText = err.localizedDescription
                loading = false
                return
            }
            loading = false
            guard let snap, snap.exists else {
                record = nil
                syncUserPrefsListener(approved: false)
                return
            }
            let next = RunnerApplicationRecord(snapshot: snap)
            record = next
            syncUserPrefsListener(approved: next.status == .approved)
        }
    }

    private func syncUserPrefsListener(approved: Bool) {
        userPrefsListener?.remove()
        userPrefsListener = nil
        guard approved, let uid = Auth.auth().currentUser?.uid else { return }
        let userRef = Firestore.firestore().collection("users").document(uid)
        userPrefsListener = userRef.addSnapshotListener { snap, _ in
            if let v = snap?.data()?["notifyAvailableOrders"] as? Bool {
                notifyNewDropAlerts = v
            } else {
                notifyNewDropAlerts = true
            }
        }
    }

    private func saveNotifyAvailableOrdersPreference(_ enabled: Bool) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        Firestore.firestore().collection("users").document(uid).setData(
            [
                "notifyAvailableOrders": enabled,
                "updatedAt": FieldValue.serverTimestamp(),
            ],
            merge: true
        )
    }

    private func statusTitle(_ status: RunnerApplicationStatus) -> String {
        switch status {
        case .draft: return "Draft"
        case .pendingReview: return "Pending review"
        case .approved: return "Approved"
        case .rejected: return "Not approved"
        case .withdrawn: return "Stopped"
        }
    }

    @ViewBuilder
    private func statusBadge(_ status: RunnerApplicationStatus) -> some View {
        let color = badgeColor(status)
        Text(statusTitle(status))
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func badgeColor(_ status: RunnerApplicationStatus) -> Color {
        switch status {
        case .approved: return .green
        case .rejected: return .orange
        case .pendingReview: return .blue
        case .draft: return .gray
        case .withdrawn: return .secondary
        }
    }
}
