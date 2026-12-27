import SwiftUI

struct RunnerConnectPayoutCard: View {
    private let cardCornerRadius: CGFloat = 16

    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var connect: RunnerConnectStatusStore

    @State private var openError: String?
    @State private var opening = false
    @State private var safariPresentation: PresentedSafariURL?

    @State private var showNativeOnboarding = false
    @State private var showPayoutMethodManager = false
    @State private var showAddDebitCardPrompt = false
    @State private var showAddBankAccountPrompt = false
    @State private var stripeExternalAccounts: [RunnerStripeConnectService.ExternalAccountInfo] = []
    @State private var recentStripePayouts: [RunnerStripeConnectService.AccountStatus.PayoutInfo] = []
    @State private var payoutHistoryExpanded = false
    @State private var statusError: String?
    @State private var statusBusy = false
    @State private var selectedPayout: RunnerStripeConnectService.AccountStatus.PayoutInfo?
    @State private var selectingMethodId: String?
    @State private var selectedMethodOverrideId: String?

    var body: some View {
        Group {
            if courierCapability.canAccessRunnerPayoutSetup,
               courierCapability.effectiveCourierDocIdForStripe != nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Payouts")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    if !connect.stripePayoutsEnabled {
                        Text("You can run and earn first. Finish setup here when you’re ready to receive payouts to your bank.")
                            .font(.caption)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if connect.usesNativePayoutOnboarding {
                        customAccountBody
                    } else {
                        expressAccountBody
                    }

                    if let openError {
                        Text(openError)
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.9))
                    }
                }
                .padding(RoomDropTheme.cardInnerPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoomDropTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
                        .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
                )
            }
        }
        .onAppear {
            logPayoutRouting()
            if connect.stripeConnectAccountId != nil, !connect.stripePayoutsEnabled {
                Task { try? await RunnerStripeConnectService.getAccountStatus() }
            }
            Task { await refreshLiveStripeStatus() }
        }
        .onChange(of: connect.stripeAccountType) { _, _ in logPayoutRouting() }
        .onChange(of: connect.stripePayoutsEnabled) { _, _ in logPayoutRouting() }
        .onChange(of: connect.stripeConnectAccountId) { _, _ in logPayoutRouting() }
        .sheet(item: $safariPresentation) { item in
            RoomDropConnectSafariView(url: item.url)
        }
        .sheet(isPresented: $showPayoutMethodManager) {
            RunnerPayoutMethodManagerSheet(
                externalAccounts: stripeExternalAccounts,
                selectedExternalAccountId: selectedMethodOverrideId ?? connect.primaryExternalAccount?.id,
                selectingExternalAccountId: selectingMethodId,
                onSelectMethod: { accountId in
                    Task {
                        await MainActor.run { selectingMethodId = accountId }
                        do {
                            try await RunnerStripeConnectService.setPrimaryPayoutMethod(externalAccountId: accountId)
                            await MainActor.run { selectedMethodOverrideId = accountId }
                            await refreshLiveStripeStatus()
                            await MainActor.run { selectingMethodId = nil }
                        } catch {
                            await MainActor.run {
                                let msg = error.localizedDescription
                                if msg.localizedCaseInsensitiveContains("not found") ||
                                    msg.localizedCaseInsensitiveContains("not_found") {
                                    statusError = "Couldn’t update your payout method. Try again later."
                                } else {
                                    statusError = msg
                                }
                                selectingMethodId = nil
                            }
                        }
                    }
                },
                onAddBankAccount: {
                    showPayoutMethodManager = false
                    DispatchQueue.main.async {
                        showAddBankAccountPrompt = true
                    }
                },
                onAddDebitCard: {
                    showPayoutMethodManager = false
                    DispatchQueue.main.async {
                        showAddDebitCardPrompt = true
                    }
                },
                onReconnectStripe: {
                    showPayoutMethodManager = false
                    DispatchQueue.main.async {
                        RoomDropConnectDiagnostics.logPresentingNativeOnboarding(reason: "Reconnect Stripe")
                        showNativeOnboarding = true
                    }
                }
            )
        }
        .sheet(isPresented: $showAddBankAccountPrompt) {
            RunnerAddBankAccountPromptSheet {
                Task { await refreshLiveStripeStatus() }
            }
        }
        .sheet(isPresented: $showAddDebitCardPrompt) {
            RunnerAddDebitCardPromptSheet {
                Task {
                    await refreshLiveStripeStatus()
                }
            }
        }
        .sheet(item: $selectedPayout) { payout in
            RunnerPayoutDetailsSheet(payout: payout)
        }
        .navigationDestination(isPresented: $showNativeOnboarding) {
            RunnerConnectOnboardingFlowView(onComplete: {
                showNativeOnboarding = false
            })
        }
    }

    @ViewBuilder
    private var customAccountBody: some View {
        if connect.stripePayoutsEnabled {
            VStack(alignment: .leading, spacing: 8) {
                if let ea = connect.primaryExternalAccount {
                    HStack(spacing: 8) {
                        Image(systemName: ea.objectType == "card" ? "creditcard" : "building.columns")
                            .font(.subheadline)
                            .foregroundStyle(RoomDropTheme.cta)
                        Text(ea.displayName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                    }
                    Text("Payouts active")
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }

                payoutHistorySection

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    if stripeExternalAccounts.isEmpty {
                        Task { await refreshLiveStripeStatus() }
                    }
                    showPayoutMethodManager = true
                } label: {
                    Text("Update payout method")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                }
                .buttonStyle(.glass)
                .padding(.top, 4)

                if let statusError {
                    Text(statusError)
                        .font(.caption)
                        .foregroundStyle(.red.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            }
        } else if connect.stripeRequirementsPastDue {
            VStack(alignment: .leading, spacing: 8) {
                Label("Action required", systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text("Stripe needs more information before payouts can be enabled.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
                payoutHistorySection
                nativeSetupButton(title: "Update payout details")
            }
        } else if connect.stripeConnectAccountId != nil, !connect.connectDraftTosDone {
            VStack(alignment: .leading, spacing: 8) {
                Text("Finish payout setup")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text("Continue where you left off — a few details are still needed before payouts can start.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
                payoutHistorySection
                nativeSetupButton(title: "Continue payout setup")
            }
        } else if connect.stripeConnectAccountId != nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("Verification in progress")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text("Stripe is reviewing your info. Payouts will activate automatically when complete.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
                payoutHistorySection
            }
        } else {
            nativeSetupButton(title: "Add payout method")
        }
    }

    @ViewBuilder
    private var payoutHistorySection: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            payoutHistoryExpanded.toggle()
            if payoutHistoryExpanded && recentStripePayouts.isEmpty {
                Task { await refreshLiveStripeStatus() }
            }
        } label: {
            HStack(spacing: 8) {
                Text("Recent payouts")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Spacer()
                if statusBusy {
                    RoomDropSplashSpinner(diameter: 14)
                } else {
                    Image(systemName: payoutHistoryExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)

        if payoutHistoryExpanded {
            if recentStripePayouts.isEmpty {
                Text("No payouts yet.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            } else {
                VStack(spacing: 6) {
                    ForEach(recentStripePayouts.prefix(8)) { payout in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            selectedPayout = payout
                        } label: {
                            HStack(spacing: 8) {
                                Text(formatMoney(payout.amountCents))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                                Spacer()
                                Text(prettyPayoutStatus(payout.status))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.glass)
                        .tint(payoutRowTint(for: payout.status))
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    @MainActor
    private func refreshLiveStripeStatus() async {
        guard !statusBusy else { return }
        statusBusy = true
        defer { statusBusy = false }
        do {
            let status = try await RunnerStripeConnectService.getAccountStatus()
            stripeExternalAccounts = status.externalAccounts
            if !status.recentPayouts.isEmpty {
                recentStripePayouts = status.recentPayouts
            } else {
                let summary = try? await RoomDropFunctionsService.getRunnerConnectEarningsSummary()
                let fallbackRows: [RunnerStripeConnectService.AccountStatus.PayoutInfo] = (summary?.recentPayouts ?? []).map { row in
                    RunnerStripeConnectService.AccountStatus.PayoutInfo(
                        id: row.id,
                        amountCents: row.amountCents,
                        currency: row.currency,
                        status: row.status,
                        method: "standard",
                        arrivalDate: row.arrivalDate,
                        created: nil,
                        description: nil,
                        failureMessage: nil
                    )
                }
                recentStripePayouts = fallbackRows
            }
            statusError = nil
        } catch {
            statusError = error.localizedDescription
        }
    }

    private func formatMoney(_ cents: Int) -> String {
        let amount = Double(cents) / 100
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        return f.string(from: NSNumber(value: amount)) ?? "$0.00"
    }

    private func prettyPayoutStatus(_ raw: String) -> String {
        switch raw.lowercased() {
        case "paid": return "Paid"
        case "pending": return "Pending"
        case "in_transit": return "In transit"
        case "canceled": return "Canceled"
        case "failed": return "Failed"
        default: return raw.isEmpty ? "Unknown" : raw.capitalized
        }
    }

    private func payoutRowTint(for status: String) -> Color {
        switch status.lowercased() {
        case "paid":
            return .green
        case "pending", "in_transit":
            return .yellow
        default:
            return RoomDropTheme.cta
        }
    }

    private func nativeSetupButton(title: String) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            RoomDropConnectDiagnostics.logPresentingNativeOnboarding(reason: "nativeSetupButton: \(title)")
            showNativeOnboarding = true
        } label: {
            HStack(spacing: 8) {
                if opening { RoomDropSplashSpinner(palette: .onCTA, diameter: 22) }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
    }

    private var expressAccountBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                RoomDropConnectDiagnostics.logExpressHostedButtonTapped(buttonTitle: expressButtonTitle)
                Task { await openExpressAction() }
            } label: {
                HStack(spacing: 8) {
                    if opening { RoomDropSplashSpinner(palette: .onCTA, diameter: 22) }
                    Text(expressButtonTitle).font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .disabled(opening)
        }
    }

    private var expressButtonTitle: String {
        if connect.stripePayoutsEnabled && connect.stripeConnectAccountId != nil {
            return "View payout dashboard"
        }
        if connect.stripeConnectAccountId != nil {
            return "Add bank account"
        }
        return "Add payout method"
    }

    private func openExpressAction() async {
        opening = true
        openError = nil
        defer { opening = false }
        do {
            let url: URL
            if connect.stripePayoutsEnabled && connect.stripeConnectAccountId != nil {
                url = try await RoomDropFunctionsService.getRunnerConnectDashboardLink()
            } else {
                url = try await RoomDropFunctionsService.getRunnerConnectOnboardingLink()
            }
            await MainActor.run { safariPresentation = PresentedSafariURL(url: url) }
        } catch {
            openError = error.localizedDescription
        }
    }

    private func logPayoutRouting() {
        RoomDropConnectDiagnostics.logPayoutCardBranch(
            isNativeInAppBranch: connect.usesNativePayoutOnboarding,
            expressButtonTitle: expressButtonTitle
        )
    }
}

private struct PresentedSafariURL: Identifiable {
    let id = UUID()
    let url: URL
}

private struct RunnerPayoutMethodManagerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let externalAccounts: [RunnerStripeConnectService.ExternalAccountInfo]
    let selectedExternalAccountId: String?
    let selectingExternalAccountId: String?
    let onSelectMethod: (String) -> Void
    let onAddBankAccount: () -> Void
    let onAddDebitCard: () -> Void
    let onReconnectStripe: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Select payout method")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)

                        VStack(spacing: 0) {
                            if let bank = bankAccount {
                                methodSelectionRow(account: bank)
                            }
                            if bankAccount != nil && debitCard != nil {
                                Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                            }
                            if let card = debitCard {
                                methodSelectionRow(account: card)
                            }
                            if bankAccount == nil && debitCard == nil {
                                Text("No payout methods on file yet.")
                                    .font(.caption)
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(RoomDropTheme.cardInnerPadding)
                            }
                        }
                        .roomDropStrokedCard()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        if bankAccount == nil {
                            addMethodRow(title: "Add bank account", action: onAddBankAccount)
                        } else {
                            addMethodRow(title: "Edit bank account", action: onAddBankAccount)
                        }
                        if debitCard == nil {
                            addMethodRow(title: "Add debit card", action: onAddDebitCard)
                        } else {
                            addMethodRow(title: "Edit debit card", action: onAddDebitCard)
                        }
                        addMethodRow(title: "Reconnect Stripe", action: onReconnectStripe)
                    }
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 10)
                .padding(.bottom, RoomDropTheme.screenEdgePadding)
            }
            .background(RoomDropTheme.background.ignoresSafeArea())
            .navigationTitle("Manage payout methods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        dismiss()
                    }
                    .accessibilityLabel("Dismiss")
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var bankAccount: RunnerStripeConnectService.ExternalAccountInfo? {
        externalAccounts.first { $0.objectType == "bank_account" }
    }

    private var debitCard: RunnerStripeConnectService.ExternalAccountInfo? {
        externalAccounts.first { $0.objectType == "card" }
    }

    @ViewBuilder
    private func methodSelectionRow(account: RunnerStripeConnectService.ExternalAccountInfo) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onSelectMethod(account.id)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(account.objectType == "card" ? "Debit card" : "Bank account")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    Text(displayName(for: account))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
                if selectingExternalAccountId == account.id {
                    RoomDropSplashSpinner(diameter: 16)
                } else {
                    Image(systemName: selectedExternalAccountId == account.id ? "checkmark.circle.fill" : "circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selectedExternalAccountId == account.id ? RoomDropTheme.cta : RoomDropTheme.secondaryLabel75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, RoomDropTheme.cardInnerPadding)
            .padding(.vertical, 13)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func addMethodRow(title: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Spacer(minLength: 0)
                Image(systemName: "plus.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.cta)
            }
            .padding(RoomDropTheme.cardInnerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.glass)
    }

    private func displayName(for ea: RunnerStripeConnectService.ExternalAccountInfo) -> String {
        if ea.objectType == "card", let brand = ea.brand, !brand.isEmpty {
            return "\(brand) ···· \(ea.last4)"
        }
        if let bank = ea.bankName, !bank.isEmpty {
            return "\(bank) ···· \(ea.last4)"
        }
        return "Account ···· \(ea.last4)"
    }
}

private struct RunnerPayoutDetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let payout: RunnerStripeConnectService.AccountStatus.PayoutInfo

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    detailRow("Amount", formatMoney(payout.amountCents))
                    detailRow("Status", prettyStatus(payout.status))
                    detailRow("Method", payout.method.capitalized)
                    if let arrival = payout.arrivalDate {
                        detailRow("Arrival", formatDate(arrival))
                    }
                    if let created = payout.created {
                        detailRow("Created", formatDate(created))
                    }
                    if let desc = payout.description, !desc.isEmpty {
                        detailRow("Description", desc)
                    }
                    if let failure = payout.failureMessage, !failure.isEmpty {
                        detailRow("Failure", failure)
                    }
                    detailRow("Stripe payout ID", payout.id)
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 10)
                .padding(.bottom, RoomDropTheme.screenEdgePadding)
            }
            .background(RoomDropTheme.background.ignoresSafeArea())
            .navigationTitle("Payout details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") { dismiss() }
                        .accessibilityLabel("Dismiss")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func detailRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
        .padding(RoomDropTheme.cardInnerPadding)
        .roomDropStrokedCard()
    }

    private func formatMoney(_ cents: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        return f.string(from: NSNumber(value: Double(cents) / 100)) ?? "$0.00"
    }

    private func prettyStatus(_ raw: String) -> String {
        switch raw.lowercased() {
        case "in_transit": return "In transit"
        case "paid": return "Paid"
        case "pending": return "Pending"
        case "failed": return "Failed"
        case "canceled": return "Canceled"
        default: return raw.isEmpty ? "Unknown" : raw.capitalized
        }
    }

    private func formatDate(_ epochSeconds: Int) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(epochSeconds))
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }
}
