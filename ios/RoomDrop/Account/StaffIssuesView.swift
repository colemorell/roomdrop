import Combine
import SwiftUI
import FirebaseFirestore

struct StaffIssue: Identifiable {
    let id: String
    let type: String
    let severity: String
    let orderId: String
    let runnerFirstName: String
    let runnerLastName: String
    let runnerPhone: String
    let description: String
    let resolvedAt: Date?
    let createdAt: Date?

    var isResolved: Bool { resolvedAt != nil }

    var typeLabel: String {
        switch type {
        case "runner_cancel_cant_find": return "Can't find location"
        case "runner_cancel_unwilling": return "Unwilling to deliver"
        case "runner_strike_3": return "3 strikes — block runner"
        case "intercepted_check_response": return "Intercepted drop — no delivery"
        default: return type
        }
    }

    var listSubtitle: String {
        let sev = severity.uppercased()
        if let created = createdAt {
            let rel = RelativeDateTimeFormatter().localizedString(for: created, relativeTo: Date())
            return "\(sev) · \(rel)"
        }
        return sev
    }

    var runnerDisplayName: String {
        let n = [runnerFirstName, runnerLastName]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return n.isEmpty ? "Unknown" : n
    }

    var phoneForTel: String {
        runnerPhone.filter { $0.isNumber || $0 == "+" }
    }
}

@MainActor
final class StaffIssuesStore: ObservableObject {
    @Published var issues: [StaffIssue] = []
    @Published var isLoading = false
    @Published var error: String?

    private var listener: ListenerRegistration?
    private let db = Firestore.firestore()

    func start() {
        guard listener == nil else { return }
        isLoading = true
        listener = db.collection("staffIssues")
            .order(by: "createdAt", descending: true)
            .limit(to: 100)
            .addSnapshotListener { [weak self] snap, err in
                guard let self else { return }
                self.isLoading = false
                if let err {
                    self.error = err.localizedDescription
                    return
                }
                self.issues = (snap?.documents ?? []).map { doc -> StaffIssue in
                    let d = doc.data()
                    let resolvedTs = d["resolvedAt"] as? Timestamp
                    let createdTs = d["createdAt"] as? Timestamp
                    return StaffIssue(
                        id: doc.documentID,
                        type: d["type"] as? String ?? "",
                        severity: d["severity"] as? String ?? "low",
                        orderId: d["orderId"] as? String ?? "",
                        runnerFirstName: d["runnerFirstName"] as? String ?? "",
                        runnerLastName: d["runnerLastName"] as? String ?? "",
                        runnerPhone: d["runnerPhone"] as? String ?? "",
                        description: d["description"] as? String ?? "",
                        resolvedAt: resolvedTs?.dateValue(),
                        createdAt: createdTs?.dateValue()
                    )
                }
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    func markResolved(_ issue: StaffIssue) {
        db.collection("staffIssues").document(issue.id).updateData([
            "resolvedAt": FieldValue.serverTimestamp(),
        ])
    }

    func markUnresolved(_ issue: StaffIssue) {
        db.collection("staffIssues").document(issue.id).updateData([
            "resolvedAt": NSNull(),
        ])
    }
}

struct StaffIssuesView: View {
    @StateObject private var store = StaffIssuesStore()
    @State private var showResolvedSheet = false
    @State private var showDevToolsCover = false
    @State private var selectedOpenIssue: StaffIssue?

    private var openIssues: [StaffIssue] {
        store.issues.filter { !$0.isResolved }
    }

    private var resolvedIssues: [StaffIssue] {
        store.issues.filter { $0.isResolved }
    }

    private var issuesScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if store.isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                } else if openIssues.isEmpty {
                    Text("No open issues")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                        .padding(.vertical, 24)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(openIssues.enumerated()), id: \.element.id) { index, issue in
                            StaffIssueTextRow(title: issue.typeLabel, subtitle: issue.listSubtitle) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                selectedOpenIssue = issue
                            }
                            if index < openIssues.count - 1 {
                                Divider()
                                    .padding(.leading, RoomDropTheme.screenEdgePadding)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .background(RoomDropTheme.groupedFill.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                    )
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(RoomDropTheme.background)
    }

    var body: some View {
        issuesScroll
        .navigationTitle("Issues")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .toolbar { issuesTrailingToolbar }
        .sheet(item: $selectedOpenIssue) { issue in
            StaffIssueDetailSheet(
                issue: issue,
                mode: .open,
                onMarkResolved: {
                    store.markResolved(issue)
                },
                onReopen: {}
            )
        }
        .navigationDestination(isPresented: $showResolvedSheet) {
            StaffResolvedIssuesListView(
                issues: resolvedIssues,
                store: store
            )
        }
        .navigationDestination(isPresented: $showDevToolsCover) {
            StaffDevToolsCover()
        }
        .onAppear { store.start() }
        .onDisappear { store.stop() }
        .alert("Error", isPresented: Binding(
            get: { store.error != nil },
            set: { if !$0 { store.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.error ?? "")
        }
    }

    @ToolbarContentBuilder
    private var issuesTrailingToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showResolvedSheet = true
            } label: {
                Text("Resolved")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(RoomDropTheme.cta)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showDevToolsCover = true
            } label: {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.body.weight(.semibold))
            }
            .accessibilityLabel("Dev tools")
            .foregroundStyle(RoomDropTheme.cta)
        }
    }
}

private struct StaffIssueTextRow: View {
    let title: String
    let subtitle: String
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .multilineTextAlignment(.leading)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private enum StaffIssueDetailMode {
    case open
    case resolved
}

private struct StaffIssueDetailSheet: View {
    let issue: StaffIssue
    let mode: StaffIssueDetailMode
    var onMarkResolved: () -> Void
    var onReopen: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var formattedCreated: String? {
        guard let d = issue.createdAt else { return nil }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    private var formattedResolved: String? {
        guard let d = issue.resolvedAt else { return nil }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    detailBlock("Event", issue.typeLabel)
                    detailBlock("Severity", issue.severity.uppercased())
                    if let formattedCreated {
                        detailBlock("Reported", formattedCreated)
                    }
                    if mode == .resolved, let formattedResolved {
                        detailBlock("Resolved", formattedResolved)
                    }
                    detailBlock("Runner", issue.runnerDisplayName)
                    detailBlock("Order ID", issue.orderId.isEmpty ? "—" : issue.orderId)
                    if !issue.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Details")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            Text(issue.description)
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Color.clear.frame(height: 8)
                }
                .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 8)
                .padding(.bottom, 160)
            }
            .scrollIndicators(.visible)
            .background(RoomDropTheme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 12) {
                    if !issue.phoneForTel.isEmpty {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            if let url = telURL(issue.phoneForTel) {
                                openURL(url)
                            }
                        } label: {
                            Text("Contact")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.glass)
                    }

                    switch mode {
                    case .open:
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            onMarkResolved()
                            dismiss()
                        } label: {
                            Text("Issue resolved")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                    case .resolved:
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            onReopen()
                            dismiss()
                        } label: {
                            Text("Reopen issue")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                    }
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 12)
                .padding(.bottom, 12)
                .background(RoomDropTheme.background.opacity(0.92))
            }
            .navigationTitle("Issue")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .foregroundStyle(RoomDropTheme.cta)
                }
            }
        }
        .tint(RoomDropTheme.cta)
    }

    private func detailBlock(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            Text(value)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func telURL(_ raw: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        return URL(string: "tel:\(raw)")
    }
}

private struct StaffResolvedIssuesListView: View {
    let issues: [StaffIssue]
    @ObservedObject var store: StaffIssuesStore

    @State private var selectedIssue: StaffIssue?

    var body: some View {
        Group {
            if issues.isEmpty {
                ScrollView {
                    Text("No resolved issues")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                        .padding(.top, 24)
                }
                .scrollContentBackground(.hidden)
                .background(RoomDropTheme.background)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(issues.enumerated()), id: \.element.id) { index, issue in
                                StaffIssueTextRow(title: issue.typeLabel, subtitle: issue.listSubtitle) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    selectedIssue = issue
                                }
                                if index < issues.count - 1 {
                                    Divider()
                                        .padding(.leading, RoomDropTheme.screenEdgePadding)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        .background(RoomDropTheme.groupedFill.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                        )
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                        .padding(.top, 8)
                    }
                    .padding(.bottom, 24)
                }
                .scrollContentBackground(.hidden)
                .background(RoomDropTheme.background)
            }
        }
        .navigationTitle("Resolved")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .sheet(item: $selectedIssue) { issue in
            StaffIssueDetailSheet(
                issue: issue,
                mode: .resolved,
                onMarkResolved: {},
                onReopen: {
                    store.markUnresolved(issue)
                }
            )
        }
    }
}

private struct StaffDevToolsCover: View {
    @Environment(\.openURL) private var openURL

    @State private var newDropRequestsPaused = false
    @State private var loadBusy = true
    @State private var confirmPause = false
    @State private var confirmResume = false
    @State private var isSaving = false
    @State private var errorMessage: String?

    private let adminDashboardURL = URL(string: "https://dashboard.example.com")!

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("When paused, customers cannot start new drops. Active deliveries and in-flight orders can still be completed.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if loadBusy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Loading pause status…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(
                    "Pause new drop requests",
                    isOn: Binding(
                        get: { newDropRequestsPaused },
                        set: { newVal in
                            if newVal == newDropRequestsPaused { return }
                            if newVal {
                                confirmPause = true
                            } else {
                                confirmResume = true
                            }
                        }
                    )
                )
                .disabled(isSaving || loadBusy)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    openURL(adminDashboardURL)
                } label: {
                    Text("Open dashboard")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .buttonStyle(.glass)
                .padding(.top, 8)
            }
            .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .scrollContentBackground(.hidden)
        .background(RoomDropTheme.background)
        .navigationTitle("Dev tools")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .task { await loadPausedState() }
        .alert("Pause new drops?", isPresented: $confirmPause) {
            Button("Cancel", role: .cancel) {}
            Button("Pause", role: .destructive) {
                Task { await applyPause(true) }
            }
        } message: {
            Text("Customers will not be able to request new drops until you resume. Current drops stay active.")
        }
        .alert("Resume new drops?", isPresented: $confirmResume) {
            Button("Cancel", role: .cancel) {}
            Button("Resume") {
                Task { await applyPause(false) }
            }
        } message: {
            Text("Customers will be able to start new drop requests again.")
        }
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .tint(RoomDropTheme.cta)
    }

    @MainActor
    private func loadPausedState() async {
        loadBusy = true
        defer { loadBusy = false }
        errorMessage = nil
        do {
            newDropRequestsPaused = try await RoomDropFunctionsService.getNewDropRequestsPaused()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @MainActor
    private func applyPause(_ paused: Bool) async {
        isSaving = true
        defer { isSaving = false }
        do {
            newDropRequestsPaused = try await RoomDropFunctionsService.setNewDropRequestsPaused(paused)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
