import SwiftUI
#if canImport(StripePayments)
import StripePayments
#endif

private struct PayoutSheetConfig: Identifiable {
    let id = UUID()
    let maxCents: Int
    let destinationLabel: String
    let isDebitCard: Bool
}

struct RunnerAddBankAccountPromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onBankAdded: (() -> Void)?

    init(onBankAdded: (() -> Void)? = nil) {
        self.onBankAdded = onBankAdded
    }

    @State private var routingNumber = ""
    @State private var accountNumber = ""
    @State private var confirmAccountNumber = ""
    @State private var busy = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Add bank account")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    Text("Your routing and account numbers are sent over an encrypted connection directly to Stripe through RoomDrop’s secure server endpoint. RoomDrop does not store them.")
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    VStack(spacing: 0) {
                        bankField(label: "Routing number", text: $routingNumber, placeholder: "9 digits")
                            .onChange(of: routingNumber) { _, v in
                                routingNumber = String(v.filter(\.isNumber).prefix(9))
                            }
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        bankField(label: "Account number", text: $accountNumber, placeholder: "Account number")
                            .onChange(of: accountNumber) { _, v in
                                accountNumber = String(v.filter(\.isNumber).prefix(17))
                            }
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        bankField(label: "Confirm account number", text: $confirmAccountNumber, placeholder: "Re-enter account number")
                            .onChange(of: confirmAccountNumber) { _, v in
                                confirmAccountNumber = String(v.filter(\.isNumber).prefix(17))
                            }
                    }
                    .roomDropStrokedCard()
                    .padding(.top, 24)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.top, 10)
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        Task { await addBankAccount() }
                    } label: {
                        Group {
                            if busy {
                                RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                            } else {
                                Text("Add bank account")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: RoomDropTheme.ctaCapsuleHeight)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .disabled(busy || !isFormReady)
                    .padding(.top, 28)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Text("Not now")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeight)
                    }
                    .buttonStyle(.glass)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(RoomDropTheme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .accessibilityLabel("Dismiss")
                    .disabled(busy)
                }
            }
        }
    }

    private var isFormReady: Bool {
        routingNumber.count == 9 &&
        accountNumber.count >= 4 &&
        accountNumber == confirmAccountNumber
    }

    @ViewBuilder
    private func bankField(label: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .autocorrectionDisabled()
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
        }
        .padding(RoomDropTheme.cardInnerPadding)
    }

    private func addBankAccount() async {
        busy = true
        errorMessage = nil
        do {
            try await RunnerStripeConnectService.attachBankAccount(
                routingNumber: routingNumber,
                accountNumber: accountNumber
            )
            await MainActor.run {
                busy = false
                onBankAdded?()
                dismiss()
            }
        } catch {
            await MainActor.run {
                busy = false
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct RunnerConnectEarningsCard: View {
    private let cardCornerRadius: CGFloat = 16

    @EnvironmentObject private var connect: RunnerConnectStatusStore
    @State private var summary: RoomDropFunctionsService.RunnerConnectEarningsSummary?
    @State private var loading = true
    @State private var loadError: String?
    @State private var payoutSheetConfig: PayoutSheetConfig?
    @State private var payoutAlertMessage: String?

    private static let money: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Earnings")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            if loading {
                HStack {
                    RoomDropSplashSpinner(diameter: 28)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } else if let loadError {
                Text(loadError)
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            } else if let summary {
                earningsContent(summary)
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
        .task { await loadSummary(showSpinner: true) }
        .onAppear {
            Task { await loadSummary() }
        }
        .alert("Payout", isPresented: Binding(
            get: { payoutAlertMessage != nil },
            set: { if !$0 { payoutAlertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(payoutAlertMessage ?? "")
        }
        .fullScreenCover(item: $payoutSheetConfig) { config in
            RunnerPayoutConfirmSheetContent(
                maxWithdrawableCents: config.maxCents,
                destinationLabel: config.destinationLabel,
                isDebitCard: config.isDebitCard,
                onSuccess: { Task { await loadSummary() } }
            )
        }
    }

    @ViewBuilder
    private func earningsContent(_ summary: RoomDropFunctionsService.RunnerConnectEarningsSummary) -> some View {
        let withdrawable = summary.runnerWithdrawableCents
        let pendingRelease = summary.runnerPendingReleaseCents

        VStack(alignment: .leading, spacing: 4) {
            Text(formatMoney(withdrawable))
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .minimumScaleFactor(0.65)
                .lineLimit(1)
            Text("Available to cash out")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }

        if pendingRelease > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Text(formatMoney(pendingRelease))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text("Pending")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .padding(.top, 2)
        }

        VStack(alignment: .leading, spacing: 2) {
            Text(formatMoney(summary.earnedFromDeliveriesCents))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text("Lifetime earned from deliveries")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }
        .padding(.top, 2)

        if summary.stripePayoutsEnabled {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                if withdrawable >= 100 {
                    let ea = connect.primaryExternalAccount
                    payoutSheetConfig = PayoutSheetConfig(
                        maxCents: withdrawable,
                        destinationLabel: ea?.displayName ?? "Bank or card on file",
                        isDebitCard: ea?.objectType == "card"
                    )
                } else if pendingRelease > 0 {
                    payoutAlertMessage = "Your earnings of \(formatMoney(pendingRelease)) are on their way — they'll be ready to cash out shortly."
                } else {
                    payoutAlertMessage = "You have no balance to cash out yet. Complete a delivery to earn."
                }
            } label: {
                Text("Payout")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .padding(.top, 8)
        } else if !summary.hasConnectAccount {
            Text(summary.earnedFromDeliveriesCents > 0
                 ? "Add payout info in Payouts below to cash out your earnings."
                 : "Complete a delivery to earn. Set up payouts below when you're ready.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        } else {
            Text("Stripe is verifying your payout account. Earnings accrue in the meantime.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    private func formatMoney(_ cents: Int) -> String {
        Self.money.string(from: NSNumber(value: Double(cents) / 100)) ?? "—"
    }

    private func loadSummary(showSpinner: Bool = false) async {
        if summary == nil || showSpinner {
            loading = true
        }
        loadError = nil
        do {
            let s = try await RoomDropFunctionsService.getRunnerConnectEarningsSummary()
            await MainActor.run {
                summary = s
                loading = false
            }
        } catch {
            await MainActor.run {
                loadError = error.localizedDescription
                loading = false
            }
        }
    }
}

private struct RunnerPayoutConfirmSheetContent: View {
    @Environment(\.dismiss) private var dismiss

    let maxWithdrawableCents: Int
    let destinationLabel: String
    let isDebitCard: Bool
    let onSuccess: () -> Void

    enum PayoutMethod { case standard, instant }

    @State private var selectedMethod: PayoutMethod
    @State private var amountWholeDollars: Int
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var showAddCardPrompt = false
    @State private var hasDebitCard: Bool
    @State private var hasBankAccount: Bool
    @State private var debitCardDisplayName: String?
    @State private var bankAccountDisplayName: String?
    @State private var methodLabelsLoading = true
    @State private var showTransferInitiated = false
    @State private var transferCheckmarkDrawOn = false
    @State private var transferCheckmarkOverlayVisible = false
    @State private var transferCheckmarkAnimationTask: Task<Void, Never>?

    private static let money: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = "USD"
        return f
    }()

    init(maxWithdrawableCents: Int, destinationLabel: String, isDebitCard: Bool, onSuccess: @escaping () -> Void) {
        self.maxWithdrawableCents = maxWithdrawableCents
        self.destinationLabel = destinationLabel
        self.isDebitCard = isDebitCard
        self.onSuccess = onSuccess
        _selectedMethod = State(initialValue: isDebitCard ? .instant : .standard)
        _amountWholeDollars = State(initialValue: max(1, maxWithdrawableCents / 100))
        _hasDebitCard = State(initialValue: isDebitCard)
        _hasBankAccount = State(initialValue: !isDebitCard)
    }

    private var amountCents: Int {
        min(maxWithdrawableCents, max(100, amountWholeDollars * 100))
    }

    private func fmt(_ cents: Int) -> String {
        Self.money.string(from: NSNumber(value: Double(cents) / 100)) ?? "—"
    }

    var body: some View {
        GeometryReader { geo in
            NavigationStack {
                ZStack(alignment: .bottom) {
                    VStack(spacing: 0) {
                        ctaBanner(geo: geo)

                        ScrollView(showsIndicators: false) {
                            VStack(spacing: 0) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Amount")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)

                                VStack(spacing: 0) {
                                    HStack {
                                        Text(fmt(amountCents))
                                            .font(.system(size: 32, weight: .semibold, design: .rounded))
                                            .foregroundStyle(RoomDropTheme.primaryLabel)
                                        Spacer()
                                        HStack(spacing: 10) {
                                            Button {
                                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                amountWholeDollars = max(1, amountWholeDollars - 1)
                                            } label: {
                                                Image(systemName: "minus")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                                                    .frame(width: 32, height: 32)
                                                    .background(RoomDropTheme.groupedFill.opacity(0.55))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(amountWholeDollars <= 1)
                                            .accessibilityLabel("Decrease amount")

                                            Button {
                                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                amountWholeDollars = min(max(1, maxWithdrawableCents / 100), amountWholeDollars + 1)
                                            } label: {
                                                Image(systemName: "plus")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                                                    .frame(width: 32, height: 32)
                                                    .background(RoomDropTheme.groupedFill.opacity(0.55))
                                                    .clipShape(Circle())
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(amountWholeDollars >= max(1, maxWithdrawableCents / 100))
                                            .accessibilityLabel("Increase amount")
                                        }
                                    }
                                    .padding(RoomDropTheme.cardInnerPadding)

                                    Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)

                                    HStack {
                                        Text("Available")
                                            .font(.caption)
                                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                        Spacer()
                                        Text(fmt(maxWithdrawableCents))
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                    }
                                    .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                                    .padding(.vertical, 10)
                                }
                                .roomDropStrokedCard()
                                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            }
                            .padding(.top, 28)

                            VStack(alignment: .leading, spacing: 10) {
                                Text("Transfer method")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)

                                methodCard(
                                    method: .standard,
                                    title: "Standard",
                                    subtitle: "1–3 business days · No fee",
                                    methodLine: hasBankAccount
                                        ? (bankAccountDisplayName ?? destinationLabel)
                                        : "No bank account on file"
                                )
                                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)

                                methodCard(
                                    method: .instant,
                                    title: "Instant",
                                    subtitle: "Arrives within minutes · 1.5% fee (min $0.50)",
                                    methodLine: hasDebitCard
                                        ? (debitCardDisplayName ?? destinationLabel)
                                        : "No debit card on file · Tap to add one"
                                )
                                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            }
                            .padding(.top, 24)

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.caption)
                                    .foregroundStyle(.red)
                                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                                    .padding(.top, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }

                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                if selectedMethod == .instant && !hasDebitCard {
                                    showAddCardPrompt = true
                                } else {
                                    Task { await submit() }
                                }
                            } label: {
                                Group {
                                    if busy {
                                        RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                                    } else {
                                        Text("Confirm payout")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: RoomDropTheme.ctaCapsuleHeight)
                            }
                            .buttonStyle(.glassProminent)
                            .tint(RoomDropTheme.cta)
                            .disabled(busy || amountCents < 100)
                            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            .padding(.top, 32)

                            .padding(.bottom, 48)
                        }
                    }
                    .background(RoomDropTheme.background)
                    }

                    if showTransferInitiated {
                        transferInitiatedOverlay
                            .transition(.move(edge: .bottom))
                            .zIndex(10)
                    }
                }
                .ignoresSafeArea(edges: .top)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("", systemImage: "xmark") {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismiss()
                        }
                        .accessibilityLabel("Dismiss")
                        .disabled(busy)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("", systemImage: "phone.fill") {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            UIApplication.shared.open(RoomDropSupportRouter.supportPhoneTelURL)
                        }
                        .accessibilityLabel("Call support")
                    }
                }
                .toolbarBackground(.hidden, for: .navigationBar)
                .sheet(isPresented: $showAddCardPrompt) {
                    RunnerAddDebitCardPromptSheet {
                        onSuccess()
                        hasDebitCard = true
                        selectedMethod = .instant
                        Task { await refreshMethodLabels() }
                    }
                }
            }
        }
        .task { await refreshMethodLabels() }
        .ignoresSafeArea(edges: [.top, .bottom])
    }

    @MainActor
    private func refreshMethodLabels() async {
        methodLabelsLoading = true
        do {
            let status = try await RunnerStripeConnectService.getAccountStatus()
            if let bank = status.externalAccounts.first(where: { $0.objectType == "bank_account" }) {
                bankAccountDisplayName = bank.bankName.map { "\($0) ···· \(bank.last4)" } ?? "Bank ···· \(bank.last4)"
                hasBankAccount = true
            } else {
                bankAccountDisplayName = nil
                hasBankAccount = false
            }

            if let card = status.externalAccounts.first(where: { $0.objectType == "card" }) {
                debitCardDisplayName = card.brand.map { "\($0) ···· \(card.last4)" } ?? "Card ···· \(card.last4)"
                hasDebitCard = true
            } else {
                debitCardDisplayName = nil
                hasDebitCard = false
            }
        } catch {
            hasBankAccount = false
            hasDebitCard = false
        }
        methodLabelsLoading = false
    }

    private func ctaBanner(geo: GeometryProxy) -> some View {
        ZStack(alignment: .bottomLeading) {
            RoomDropTheme.cta
            VStack(alignment: .leading, spacing: 6) {
                Image("BrandLogoWhite")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 90, maxHeight: 28)
                Text("Transfer balance")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                ZStack(alignment: .leading) {
                    Text("Bank ···· 1234")
                        .font(.subheadline)
                        .opacity(0)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    if methodLabelsLoading {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(.white.opacity(0.38))
                            .frame(width: 180, height: 14)
                            .redacted(reason: .placeholder)
                    } else {
                        Text(bannerDestinationLabel)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.bottom, 18)
        }
        .frame(height: geo.safeAreaInsets.top + 252)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func methodCard(method: PayoutMethod, title: String, subtitle: String, methodLine: String) -> some View {
        let selected = selectedMethod == method
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedMethod = method
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                    ZStack(alignment: .leading) {
                        Text("Visa ···· 1234")
                            .font(.caption.weight(.semibold))
                            .opacity(0)
                            .fixedSize(horizontal: false, vertical: true)

                        if method == .instant && methodLabelsLoading {
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(RoomDropTheme.cta.opacity(0.35))
                                .frame(width: 130, height: 12)
                                .redacted(reason: .placeholder)
                        } else {
                            Text(methodLine)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 2)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle()
                        .strokeBorder(selected ? RoomDropTheme.cta : RoomDropTheme.primaryLabel.opacity(0.3), lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                    if selected {
                        Circle()
                            .fill(RoomDropTheme.cta)
                            .frame(width: 10, height: 10)
                    }
                }
            }
            .padding(RoomDropTheme.cardInnerPadding)
            .background(RoomDropTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        selected ? RoomDropTheme.cta : RoomDropTheme.primaryLabel.opacity(0.5),
                        lineWidth: selected ? 1.5 : RoomDropTheme.cardStrokeLineWidth
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func submit() async {
        busy = true
        errorMessage = nil
        let reqId = UUID().uuidString
        do {
            _ = try await RoomDropFunctionsService.initiateRunnerPayout(
                amountCents: amountCents,
                clientRequestId: reqId,
                instant: selectedMethod == .instant
            )
            await MainActor.run {
                busy = false
                triggerPayoutSuccessHaptics()
                onSuccess()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.9)) {
                    showTransferInitiated = true
                }
            }
        } catch {
            await MainActor.run {
                busy = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private var bannerDestinationLabel: String {
        switch selectedMethod {
        case .standard:
            return hasBankAccount ? (bankAccountDisplayName ?? destinationLabel) : "No bank account on file"
        case .instant:
            return hasDebitCard ? (debitCardDisplayName ?? destinationLabel) : "No debit card on file"
        }
    }

    private func triggerPayoutSuccessHaptics() {
        let g = UINotificationFeedbackGenerator()
        g.prepare()
        g.notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            let g2 = UINotificationFeedbackGenerator()
            g2.prepare()
            g2.notificationOccurred(.success)
        }
    }

    private var expectedFundsText: String {
        switch selectedMethod {
        case .instant: return "within minutes."
        case .standard: return "in 1–3 business days."
        }
    }

    private var transferInitiatedOverlay: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 14) {
                ZStack {
                    Image(systemName: "checkmark")
                        .font(.system(size: 56, weight: .bold))
                        .foregroundStyle(RoomDropTheme.cta)

                    Image(systemName: "checkmark")
                        .font(.system(size: 56, weight: .bold))
                        .foregroundStyle(RoomDropTheme.cta)
                        .symbolEffect(.drawOn, options: .nonRepeating, isActive: transferCheckmarkDrawOn)
                        .opacity(transferCheckmarkOverlayVisible ? 1 : 0)
                }

                Text("Transfer initiated")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.black)

                Text("Expect the funds \(expectedFundsText)")
                    .font(.body)
                    .foregroundStyle(.black.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismiss()
            } label: {
                Text("Done")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: RoomDropTheme.ctaCapsuleHeight)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity)
        }
        .background(RoomDropTheme.background)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            transferCheckmarkDrawOn = false
            transferCheckmarkOverlayVisible = false
            transferCheckmarkAnimationTask?.cancel()
            transferCheckmarkAnimationTask = Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                while !Task.isCancelled {
                    await MainActor.run {
                        transferCheckmarkOverlayVisible = true
                        transferCheckmarkDrawOn = false
                    }
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run { transferCheckmarkDrawOn = true }
                    try? await Task.sleep(nanoseconds: 1_300_000_000)
                    guard !Task.isCancelled else { return }
                    await MainActor.run { transferCheckmarkOverlayVisible = false }
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
        .onDisappear {
            transferCheckmarkAnimationTask?.cancel()
            transferCheckmarkAnimationTask = nil
        }
    }
}

struct RunnerAddDebitCardPromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCardAdded: (() -> Void)?

    init(onCardAdded: (() -> Void)? = nil) {
        self.onCardAdded = onCardAdded
    }

    @State private var cardNumber = ""
    @State private var expiry = ""
    @State private var cvc = ""
    @State private var cardholderName = ""

    @State private var busy = false
    @State private var errorMessage: String?
    @State private var showCardScan = false

    @FocusState private var focus: CardField?
    private enum CardField: Hashable { case number, expiry, cvc, name }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: "creditcard.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(RoomDropTheme.cta)
                        .padding(.bottom, 16)

                    Text("Add a debit card")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    Text("Instant payouts land on a debit card within minutes. Add one below — your card info goes directly to Stripe over an encrypted connection.")
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)

                    VStack(spacing: 0) {
                        HStack(spacing: 0) {
                            cardField(label: "Card number", text: $cardNumber, placeholder: "1234 5678 9012 3456", keyboardType: .numberPad, field: .number)
                                .onChange(of: cardNumber) { _, v in
                                    cardNumber = formatCardNumber(v)
                                }
                            Button {
                                showCardScan = true
                            } label: {
                                Image(systemName: "creditcard.viewfinder")
                                    .font(.system(size: 20))
                                    .foregroundStyle(RoomDropTheme.cta)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Scan card")
                        }
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        HStack(spacing: 0) {
                            cardField(label: "Expiry", text: $expiry, placeholder: "MM/YY", keyboardType: .numberPad, field: .expiry)
                                .onChange(of: expiry) { _, v in
                                    expiry = formatExpiry(v)
                                }
                            Divider()
                                .frame(height: 44)
                            cardField(label: "CVC", text: $cvc, placeholder: "123", keyboardType: .numberPad, field: .cvc)
                                .onChange(of: cvc) { _, v in
                                    cvc = String(v.filter(\.isNumber).prefix(4))
                                }
                        }
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        cardField(label: "Cardholder name", text: $cardholderName, placeholder: "Name on card", keyboardType: .default, field: .name)
                    }
                    .roomDropStrokedCard()
                    .padding(.top, 24)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(.top, 10)
                    }

                    VStack(spacing: 0) {
                        infoRow(icon: "bolt.fill", text: "Arrives within minutes")
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        infoRow(icon: "percent", text: "1.5% fee (min $0.50)")
                        Divider().padding(.horizontal, RoomDropTheme.cardInnerPadding)
                        infoRow(icon: "lock.shield", text: "Your card info is sent directly to Stripe — never stored by RoomDrop")
                    }
                    .roomDropStrokedCard()
                    .padding(.top, 20)

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        Task { await addCard() }
                    } label: {
                        Group {
                            if busy {
                                RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                            } else {
                                Text("Add debit card")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: RoomDropTheme.ctaCapsuleHeight)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .disabled(busy || !isFormReady)
                    .padding(.top, 28)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Text("Not now")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeight)
                    }
                    .buttonStyle(.glass)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.top, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(RoomDropTheme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .accessibilityLabel("Dismiss")
                    .disabled(busy)
                }
            }
            .fullScreenCover(isPresented: $showCardScan) {
                NavigationStack {
                    RunnerPaymentCardScanCaptureView(
                        onResult: { result in
                            cardNumber = formatCardNumber(result.cardNumber)
                            if let exp = result.expiry { expiry = exp }
                        },
                        onDismiss: { showCardScan = false }
                    )
                }
            }
        }
    }

    private var isFormReady: Bool {
        let rawNumber = cardNumber.filter(\.isNumber)
        let rawExpiry = expiry.filter(\.isNumber)
        return rawNumber.count >= 13 && rawExpiry.count == 4 && cvc.count >= 3 && !cardholderName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder
    private func cardField(label: String, text: Binding<String>, placeholder: String, keyboardType: UIKeyboardType, field: CardField) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            TextField(placeholder, text: text)
                .keyboardType(keyboardType)
                .textContentType(
                    field == .number ? .creditCardNumber :
                    field == .expiry ? .creditCardExpiration :
                    field == .cvc ? .creditCardSecurityCode : .name
                )
                .textInputAutocapitalization(field == .name ? .words : .never)
                .autocorrectionDisabled()
                .focused($focus, equals: field)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
        }
        .padding(RoomDropTheme.cardInnerPadding)
    }

    @ViewBuilder
    private func infoRow(icon: String, text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.cta)
                .frame(width: 20)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(RoomDropTheme.cardInnerPadding)
    }

    private func formatCardNumber(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber).prefix(16)
        var result = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && i % 4 == 0 { result += " " }
            result.append(ch)
        }
        return result
    }

    private func formatExpiry(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber).prefix(4)
        if digits.count > 2 {
            let month = digits.prefix(2)
            let year = digits.dropFirst(2)
            return "\(month)/\(year)"
        }
        return String(digits)
    }

    private func addCard() async {
        busy = true
        errorMessage = nil
        do {
            let session = try await RoomDropFunctionsService.getRunnerConnectAccountSession()
            let pk = session.publishableKey

            let expiryDigits = expiry.filter(\.isNumber)
            guard expiryDigits.count == 4,
                  let expMonth = UInt(expiryDigits.prefix(2)),
                  let expYear = UInt("20" + expiryDigits.dropFirst(2)) else {
                throw NSError(domain: "RoomDrop", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid expiry. Use MM/YY format."])
            }

            let rawNumber = cardNumber.filter(\.isNumber)
            let tokenId = try await stripeCreateCardToken(
                publishableKey: pk,
                number: rawNumber,
                expMonth: expMonth,
                expYear: expYear,
                cvc: cvc,
                name: cardholderName.trimmingCharacters(in: .whitespaces)
            )

            try await RunnerStripeConnectService.attachDebitCard(stripeTokenId: tokenId)

            await MainActor.run {
                busy = false
                onCardAdded?()
                dismiss()
            }
        } catch {
            await MainActor.run {
                busy = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func stripeCreateCardToken(
        publishableKey: String,
        number: String,
        expMonth: UInt,
        expYear: UInt,
        cvc: String,
        name: String
    ) async throws -> String {
        #if canImport(StripePayments)
        return try await stripeCreateCardTokenViaSDK(
            publishableKey: publishableKey,
            number: number,
            expMonth: expMonth,
            expYear: expYear,
            cvc: cvc,
            name: name
        )
        #else
        var components = URLComponents(string: "https://api.stripe.com/v1/tokens")!
        components.queryItems = [
            URLQueryItem(name: "card[number]", value: number),
            URLQueryItem(name: "card[exp_month]", value: "\(expMonth)"),
            URLQueryItem(name: "card[exp_year]", value: "\(expYear)"),
            URLQueryItem(name: "card[cvc]", value: cvc),
            URLQueryItem(name: "card[name]", value: name),
            URLQueryItem(name: "card[currency]", value: "usd"),
        ]
        var req = URLRequest(url: URL(string: "https://api.stripe.com/v1/tokens")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(publishableKey)", forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "RoomDrop", code: 2, userInfo: [NSLocalizedDescriptionKey: "No response from Stripe."])
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "RoomDrop", code: 3, userInfo: [NSLocalizedDescriptionKey: "Invalid response from Stripe."])
        }
        if http.statusCode != 200 {
            let msg = (json["error"] as? [String: Any])?["message"] as? String ?? "Card declined. Check your details."
            throw NSError(domain: "Stripe", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        guard let tokenId = json["id"] as? String, tokenId.hasPrefix("tok_") else {
            throw NSError(domain: "RoomDrop", code: 4, userInfo: [NSLocalizedDescriptionKey: "Stripe did not return a valid token."])
        }
        return tokenId
        #endif
    }

    #if canImport(StripePayments)
    private func stripeCreateCardTokenViaSDK(
        publishableKey: String,
        number: String,
        expMonth: UInt,
        expYear: UInt,
        cvc: String,
        name: String
    ) async throws -> String {
        let card = STPCardParams()
        card.number = number
        card.expMonth = expMonth
        card.expYear = expYear
        card.cvc = cvc
        card.name = name
        card.currency = "usd"

        let apiClient = STPAPIClient(publishableKey: publishableKey)
        return try await withCheckedThrowingContinuation { continuation in
            apiClient.createToken(withCard: card) { token, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let tokenId = token?.tokenId, tokenId.hasPrefix("tok_") else {
                    continuation.resume(throwing: NSError(
                        domain: "RoomDrop",
                        code: 4,
                        userInfo: [NSLocalizedDescriptionKey: "Stripe did not return a valid token."]
                    ))
                    return
                }
                continuation.resume(returning: tokenId)
            }
        }
    }
    #endif
}
