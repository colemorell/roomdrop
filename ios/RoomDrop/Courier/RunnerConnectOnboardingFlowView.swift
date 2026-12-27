import FirebaseAuth
import FirebaseFirestore
import Lottie
import SwiftUI
#if canImport(StripePayments)
import StripePayments
#endif

enum ConnectPayoutMethod: String {
    case ach     = "ach"
    case instant = "instant"
}

struct RunnerConnectOnboardingFlowView: View {
    enum Step: Int, CaseIterable {
        case partnership
        case intro, legalName, dob, address, ssn, payoutMethod, payoutDetails, tos, success
    }

    var onComplete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var step: Step = .partnership

    @State private var firstName = ""
    @State private var lastName = ""

    private static let defaultDob: Date =
        Calendar.current.date(byAdding: .year, value: -22, to: Date()) ?? Date()
    @State private var dob: Date = RunnerConnectOnboardingFlowView.defaultDob

    @State private var addressLine1 = ""
    @State private var addressCity = ""
    @State private var addressState = "CA"
    @State private var addressZip = ""

    @State private var ssnLast4 = ""

    @State private var payoutMethod: ConnectPayoutMethod = .instant
    @State private var showInstantFeeSheet = false
    @State private var routingNumber = ""
    @State private var accountNumber = ""
    @State private var confirmAccountNumber = ""
    @State private var cardNumber = ""
    @State private var expiry = ""
    @State private var cvc = ""
    @State private var cardholderName = ""

    @State private var tosAgreed = false

    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showError = false

    @State private var showCardScan = false

    @State private var draftLoaded = false

    private var maxDob: Date {
        Calendar.current.date(byAdding: .year, value: -18, to: Date()) ?? Date()
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                progressBar(width: geo.size.width)

                Group {
                    if #available(iOS 26, *) {
                        EmptyView()
                    } else {
                        backRow
                    }
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if step == .partnership {
                            partnershipScrollBlock(availableHeight: geo.size.height)
                        } else {
                            VStack(alignment: .leading, spacing: 24) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(titleText)
                                        .font(.system(size: 30, weight: .medium))
                                        .foregroundStyle(RoomDropTheme.primaryLabel)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    if let sub = subtitleText {
                                        Text(sub)
                                            .font(.system(size: 14))
                                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }

                                stepContent
                            }
                            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                            .padding(.top, 24)
                        }

                        if showError, let errorMessage {
                            Text(errorMessage)
                                .font(.system(size: 13))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                                .padding(.top, 8)
                        }

                        Spacer().frame(height: 24)
                        bottomCapsuleButton()
                    }
                }
            }
            .background(RoomDropTheme.background.ignoresSafeArea())
        }
        .navigationBarBackButtonHidden(true)
        .navigationTitle("Payout setup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(RoomDropTheme.background, for: .navigationBar)
        .toolbar {
            if #available(iOS 26, *) {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "chevron.left") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        handleBack()
                    }
                }
            }
        }
        .sheet(isPresented: $showInstantFeeSheet) {
            InstantPayoutFeeSheet()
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
        .alert("Something went wrong", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            NotificationCenter.default.post(name: .roomDropHideTabBar, object: nil)
        }
        .onDisappear {
            NotificationCenter.default.post(name: .roomDropShowTabBar, object: nil)
            if step != .success { saveDraftLocally() }
        }
        .task {
            if !draftLoaded {
                await loadDraft()
                await mergeStripePrefillIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .partnership:
            EmptyView()
        case .intro:
            introContent
        case .legalName:
            legalNameContent
        case .dob:
            dobContent
        case .address:
            addressContent
        case .ssn:
            ssnContent
        case .payoutMethod:
            payoutMethodContent
        case .payoutDetails:
            payoutDetailsContent
        case .tos:
            tosContent
        case .success:
            successContent
        }
    }

    private var introContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                introRow(icon: "person.text.rectangle", text: "Legal name, date of birth, and home address")
                introRow(icon: "lock.shield", text: "Last 4 digits of your SSN — for Stripe identity verification only")
                introRow(icon: "banknote", text: "Bank account or debit card for payouts")
            }
            .padding(RoomDropTheme.cardInnerPadding)
            .background(RoomDropTheme.groupedFill.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            Text("RoomDrop never stores your SSN or account numbers. All sensitive data goes directly to Stripe.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func partnershipScrollBlock(availableHeight: CGFloat) -> some View {
        let chromeApprox: CGFloat = 200
        return VStack {
            Spacer(minLength: 12)
            partnershipBlock
            Spacer(minLength: 44)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: max(380, availableHeight - chromeApprox))
        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
    }

    private var partnershipBlock: some View {
        VStack(alignment: .center, spacing: 32) {
            HStack {
                Spacer(minLength: 0)
                partnershipLogoPair
                Spacer(minLength: 0)
            }

            Text(partnershipTermsAttributed)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .tint(RoomDropTheme.cta)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity)
    }

    private var partnershipLogoPair: some View {
        let brandHeight: CGFloat = 24
        let stripeHeight: CGFloat = 28
        return HStack(alignment: .center, spacing: 12) {
            Image("BrandLogoRed")
                .resizable()
                .scaledToFit()
                .frame(height: brandHeight)
                .accessibilityLabel("RoomDrop")

            Text("×")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .accessibilityHidden(true)

            Text("Stripe")
                .font(.system(size: stripeHeight, weight: .bold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
        }
    }

    private var partnershipTermsAttributed: AttributedString {
        let md = """
        RoomDrop partners with Stripe Connect for payouts to runners. By tapping I agree, you agree to Stripe's [terms of service](https://stripe.com/legal/connect-account).
        """
        return (try? AttributedString(markdown: md)) ?? AttributedString(md)
    }

    private func introRow(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(RoomDropTheme.cta)
                .frame(width: 22)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var legalNameContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            connectField(label: "First name", placeholder: "Legal first name", text: $firstName)
                .textContentType(.givenName)
            connectField(label: "Last name", placeholder: "Legal last name", text: $lastName)
                .textContentType(.familyName)
            Text("Must match your government-issued ID.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }
    }

    private var dobContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker(
                "Date of birth",
                selection: $dob,
                in: ...maxDob,
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .tint(RoomDropTheme.cta)
            Text("You must be 18 or older to receive payouts.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }
    }

    private var addressContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            connectField(label: "Street address", placeholder: "123 Main St", text: $addressLine1)
                .textContentType(.fullStreetAddress)
            connectField(label: "City", placeholder: "City", text: $addressCity)
                .textContentType(.addressCity)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("State")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    StatePicker(selection: $addressState)
                }
                .frame(maxWidth: 140)
                connectField(label: "ZIP code", placeholder: "92345", text: $addressZip)
                    .keyboardType(.numbersAndPunctuation)
                    .textContentType(.postalCode)
                    .textInputAutocapitalization(.never)
            }
        }
    }

    private var ssnContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("SSN last 4 digits")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                SecureField("••••", text: $ssnLast4)
                    .keyboardType(.numberPad)
                    .textContentType(.none)
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .frame(maxWidth: 120)
                    .onChange(of: ssnLast4) { _, v in
                        if v.count > 4 { ssnLast4 = String(v.prefix(4)) }
                        ssnLast4 = v.filter(\.isNumber)
                    }
            }
            .padding(RoomDropTheme.cardInnerPadding)
            .background(RoomDropTheme.groupedFill.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var payoutMethodContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            payoutMethodCard(
                title: "Instant (debit card)",
                badge: "Recommended",
                badgeColor: RoomDropTheme.cta,
                subtitle: "Minutes · 1.5% fee per payout (min $0.50)",
                selected: payoutMethod == .instant
            ) {
                payoutMethod = .instant
            }

            payoutMethodCard(
                title: "Standard (ACH)",
                badge: nil,
                badgeColor: .clear,
                subtitle: "1–3 business days · Free",
                selected: payoutMethod == .ach
            ) {
                payoutMethod = .ach
            }

            Button {
                showInstantFeeSheet = true
            } label: {
                Text("How do instant payout fees work?")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(RoomDropTheme.cta)
            }
            .buttonStyle(.plain)
        }
    }

    private func payoutMethodCard(
        title: String,
        badge: String?,
        badgeColor: Color,
        subtitle: String,
        selected: Bool,
        onTap: @escaping () -> Void
    ) -> some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? RoomDropTheme.cta : RoomDropTheme.secondaryLabel75)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(badgeColor)
                                .clipShape(Capsule())
                        }
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }
                Spacer(minLength: 0)
            }
            .padding(RoomDropTheme.cardInnerPadding)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? RoomDropTheme.cta.opacity(0.07) : RoomDropTheme.groupedFill.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        selected ? RoomDropTheme.cta.opacity(0.5) : Color.primary.opacity(0.06),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var payoutDetailsContent: some View {
        if payoutMethod == .ach {
            achDetailsContent
        } else {
            instantDetailsContent
        }
    }

    private var achDetailsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            connectField(label: "Routing number", placeholder: "9-digit routing number", text: $routingNumber)
                .keyboardType(.numberPad)
                .onChange(of: routingNumber) { _, v in
                    if v.count > 9 { routingNumber = String(v.prefix(9)) }
                    routingNumber = v.filter(\.isNumber)
                }
            connectField(label: "Account number", placeholder: "Account number", text: $accountNumber)
                .keyboardType(.numberPad)
                .textContentType(.none)
                .onChange(of: accountNumber) { _, v in accountNumber = v.filter(\.isNumber) }
            connectField(label: "Confirm account number", placeholder: "Re-enter account number", text: $confirmAccountNumber)
                .keyboardType(.numberPad)
                .textContentType(.none)
                .onChange(of: confirmAccountNumber) { _, v in confirmAccountNumber = v.filter(\.isNumber) }

            if !confirmAccountNumber.isEmpty && accountNumber != confirmAccountNumber {
                Text("Account numbers don't match.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Text("Your bank account info passes directly to Stripe over an encrypted connection. RoomDrop never stores it.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var instantDetailsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .bottom, spacing: 8) {
                connectField(label: "Card number", placeholder: "1234 5678 9012 3456", text: $cardNumber)
                    .keyboardType(.numberPad)
                    .textContentType(.creditCardNumber)
                    .textInputAutocapitalization(.never)
                    .onChange(of: cardNumber) { _, v in
                        cardNumber = formatCardNumber(v)
                    }
                Button {
                    showCardScan = true
                } label: {
                    Image(systemName: "creditcard.viewfinder")
                        .font(.system(size: 22))
                        .foregroundStyle(RoomDropTheme.cta)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Scan card")
            }

            HStack(spacing: 12) {
                connectField(label: "Expiry", placeholder: "MM/YY", text: $expiry)
                    .keyboardType(.numberPad)
                    .textContentType(.creditCardExpiration)
                    .textInputAutocapitalization(.never)
                    .onChange(of: expiry) { _, v in
                        expiry = formatExpiry(v)
                    }
                connectField(label: "CVC", placeholder: "123", text: $cvc)
                    .keyboardType(.numberPad)
                    .textContentType(.creditCardSecurityCode)
                    .textInputAutocapitalization(.never)
                    .onChange(of: cvc) { _, v in
                        cvc = String(v.filter(\.isNumber).prefix(4))
                    }
            }

            connectField(label: "Cardholder name", placeholder: "Name on card", text: $cardholderName)
                .textContentType(.name)

            Text("Your debit card info goes directly to Stripe over an encrypted connection and is never stored by RoomDrop.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                payoutMethod = .ach
            } label: {
                Text("Add bank instead")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.glass)
        }
    }

    private var tosContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("By tapping \"Agree and finish\" you agree to the Stripe Connected Account Agreement and authorize RoomDrop to send payout earnings to your connected bank account or debit card.")
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Stripe handles all payment processing, identity verification, and payout transfers. RoomDrop does not store your bank, card, or SSN information.")
                        .font(.caption)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(RoomDropTheme.cardInnerPadding)
                .background(RoomDropTheme.groupedFill.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .frame(maxHeight: 220)

            Toggle(isOn: $tosAgreed) {
                Text("I agree to the Stripe Connected Account Agreement")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(RoomDropTheme.cta)
        }
    }

    private var successContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            successFoodCourierLottie
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 8) {
                Text("Setup submitted")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text("Stripe usually verifies your information within a few minutes. You'll be able to receive payouts as soon as verification is complete.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var successFoodCourierLottie: some View {
        LottieView {
            if let inResources = try? await DotLottieFile.named(
                "FoodCourier_Red",
                bundle: .main,
                subdirectory: "Resources"
            ) {
                return inResources
            }
            return try await DotLottieFile.named("FoodCourier_Red", bundle: .main)
        } placeholder: {
            Color.clear.frame(height: 200)
        }
        .looping()
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(maxWidth: .infinity)
        .frame(height: 200)
    }

    private var titleText: String {
        switch step {
        case .partnership:  return ""
        case .intro:        return "Set up payouts"
        case .legalName:    return "Your legal name"
        case .dob:          return "Date of birth"
        case .address:      return "Home address"
        case .ssn:          return "SSN last 4"
        case .payoutMethod: return "Payout speed"
        case .payoutDetails:
            return payoutMethod == .ach ? "Bank account" : "Debit card"
        case .tos:          return "Review & agree"
        case .success:      return "You're all set"
        }
    }

    private var subtitleText: String? {
        switch step {
        case .intro:        return "You'll need a few things ready — this takes about 2 minutes."
        case .ssn:          return "Stripe uses this to verify your identity — not stored by RoomDrop."
        case .payoutMethod: return "How fast do you want to receive earnings?"
        default:            return nil
        }
    }

    private func progressBar(width: CGFloat) -> some View {
        let total = CGFloat(Step.allCases.count - 1)
        let idx = min(step.rawValue, Step.tos.rawValue)
        let progress: CGFloat = step == .success ? 1.0 : CGFloat(idx + 1) / total
        return ZStack(alignment: .leading) {
            Rectangle().fill(Color.black.opacity(0.08)).frame(height: 6)
            Rectangle().fill(RoomDropTheme.cta).frame(width: width * progress, height: 6)
        }
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.25), value: progress)
    }

    private var backRow: some View {
        HStack {
            Button(action: handleBack) {
                Image(systemName: "arrow.left").resizable().scaledToFit().frame(height: 22)
            }
            .padding(.leading, RoomDropTheme.screenEdgePadding)
            Spacer()
        }
        .padding(.top, 24)
    }

    private func bottomCapsuleButton() -> some View {
        let disabled = isLoading || primaryDisabled
        return Button(action: handlePrimary) {
            HStack {
                if isLoading {
                    RoomDropRunnerInlineSpinner()
                } else {
                    Text(buttonTitle)
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
        }
        .buttonStyle(.glassProminent)
        .tint(RoomDropTheme.cta)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
        .padding(.bottom, 24)
    }

    private var buttonTitle: String {
        switch step {
        case .partnership:  return "I agree"
        case .intro:        return "Get started"
        case .legalName:    return "Continue"
        case .dob:          return "Continue"
        case .address:      return "Continue"
        case .ssn:          return "Continue"
        case .payoutMethod: return "Continue"
        case .payoutDetails: return "Continue"
        case .tos:          return "Agree and finish"
        case .success:      return "Done"
        }
    }

    private var primaryDisabled: Bool {
        switch step {
        case .partnership:
            return false
        case .intro:
            return false
        case .legalName:
            return firstName.trimmingCharacters(in: .whitespaces).isEmpty
                || lastName.trimmingCharacters(in: .whitespaces).isEmpty
        case .dob:
            return false
        case .address:
            return addressLine1.trimmingCharacters(in: .whitespaces).isEmpty
                || addressCity.trimmingCharacters(in: .whitespaces).isEmpty
                || addressState.isEmpty
                || addressZip.count < 5
        case .ssn:
            return ssnLast4.count != 4
        case .payoutMethod:
            return false
        case .payoutDetails:
            if payoutMethod == .ach {
                return routingNumber.count != 9
                    || accountNumber.isEmpty
                    || accountNumber != confirmAccountNumber
            }
            let rawNumber = cardNumber.filter(\.isNumber)
            let rawExpiry = expiry.filter(\.isNumber)
            return rawNumber.count < 13
                || rawExpiry.count != 4
                || cvc.count < 3
                || cardholderName.trimmingCharacters(in: .whitespaces).isEmpty
        case .tos:
            return !tosAgreed
        case .success:
            return false
        }
    }

    private func handlePrimary() {
        guard !isLoading else { return }
        showError = false
        errorMessage = nil
        switch step {
        case .partnership:
            advance()
        case .intro:
            Task { await advanceAfterInit() }
        case .legalName, .dob, .address:
            saveDraftLocally()
            advance()
        case .ssn:
            Task { await submitPersonalInfo() }
        case .payoutMethod:
            advance()
        case .payoutDetails:
            Task { await submitPayoutDetails() }
        case .tos:
            Task { await submitTos() }
        case .success:
            onComplete?()
            dismiss()
        }
    }

    private func handleBack() {
        errorMessage = nil
        showError = false
        if step != .success { saveDraftLocally() }
        switch step {
        case .partnership:  dismiss()
        case .intro:        step = .partnership
        case .legalName:    step = .intro
        case .dob:          step = .legalName
        case .address:      step = .dob
        case .ssn:          step = .address
        case .payoutMethod: step = .ssn
        case .payoutDetails: step = .payoutMethod
        case .tos:          step = .payoutDetails
        case .success:      dismiss()
        }
    }

    private func advance() {
        guard let next = Step(rawValue: step.rawValue + 1) else { return }
        step = next
    }

    private func advanceAfterInit() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await RunnerStripeConnectService.initCustomAccount()
            advance()
        } catch {
            showError = true
            errorMessage = friendlyError(error)
        }
    }

    private func submitPersonalInfo() async {
        isLoading = true
        defer { isLoading = false }
        let components = Calendar.current.dateComponents([.day, .month, .year], from: dob)
        guard let day = components.day, let month = components.month, let year = components.year else {
            showError = true; errorMessage = "Invalid date of birth."; return
        }
        do {
            try await RunnerStripeConnectService.submitPersonalInfo(
                firstName: firstName.trimmingCharacters(in: .whitespaces),
                lastName: lastName.trimmingCharacters(in: .whitespaces),
                dobDay: day, dobMonth: month, dobYear: year,
                addressLine1: addressLine1.trimmingCharacters(in: .whitespaces),
                addressCity: addressCity.trimmingCharacters(in: .whitespaces),
                addressState: addressState,
                addressZip: addressZip.trimmingCharacters(in: .whitespaces),
                ssnLast4: ssnLast4
            )
            ssnLast4 = ""
            advance()
        } catch {
            showError = true
            errorMessage = friendlyError(error)
        }
    }

    private func submitPayoutDetails() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if payoutMethod == .ach {
                try await RunnerStripeConnectService.attachBankAccount(
                    routingNumber: routingNumber,
                    accountNumber: accountNumber
                )
                routingNumber = ""
                accountNumber = ""
                confirmAccountNumber = ""
            } else {
                let rawNumber = cardNumber.filter(\.isNumber)
                let expiryDigits = expiry.filter(\.isNumber)
                guard expiryDigits.count == 4,
                      let expMonth = UInt(expiryDigits.prefix(2)),
                      let expYear = UInt("20" + expiryDigits.dropFirst(2)) else {
                    throw NSError(domain: "RoomDrop", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid expiry. Use MM/YY format."])
                }

                let session = try await RoomDropFunctionsService.getRunnerConnectAccountSession()
                let token = try await stripeCreateCardToken(
                    publishableKey: session.publishableKey,
                    number: rawNumber,
                    expMonth: expMonth,
                    expYear: expYear,
                    cvc: cvc,
                    name: cardholderName.trimmingCharacters(in: .whitespaces)
                )

                try await RunnerStripeConnectService.attachDebitCard(stripeTokenId: token)
                cardNumber = ""
                expiry = ""
                cvc = ""
                cardholderName = ""
            }
            advance()
        } catch {
            showError = true
            errorMessage = friendlyError(error)
        }
    }

    private func submitTos() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await RunnerStripeConnectService.acceptTos()
            step = .success
            if let uid = Auth.auth().currentUser?.uid {
                RunnerConnectOnboardingDraftStore.clear(uid: uid)
            }
            Task { try? await RunnerStripeConnectService.getAccountStatus() }
        } catch {
            showError = true
            errorMessage = friendlyError(error)
        }
    }

    private func saveDraftLocally() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let draft = ConnectOnboardingDraft(
            firstName: firstName.isEmpty ? nil : firstName,
            lastName: lastName.isEmpty ? nil : lastName,
            addressCity: addressCity.isEmpty ? nil : addressCity,
            addressState: addressState.isEmpty ? nil : addressState,
            payoutMethod: payoutMethod.rawValue,
            lastStepRawValue: step.rawValue
        )
        RunnerConnectOnboardingDraftStore.save(draft, uid: uid)

        let db = Firestore.firestore()
        var payload: [String: Any] = ["updatedAt": FieldValue.serverTimestamp()]
        if !firstName.isEmpty { payload["firstName"] = firstName }
        if !lastName.isEmpty { payload["lastName"] = lastName }
        if !addressCity.isEmpty { payload["addressCity"] = addressCity }
        if !addressState.isEmpty { payload["addressState"] = addressState }
        payload["payoutMethod"] = payoutMethod.rawValue
        db.collection("users").document(uid)
            .collection("runner").document("connectDraft")
            .setData(payload, merge: true)
    }

    private func loadDraft() async {
        draftLoaded = true
        guard let uid = Auth.auth().currentUser?.uid else { return }

        if let local = RunnerConnectOnboardingDraftStore.load(uid: uid) {
            await MainActor.run {
                if let v = local.firstName, !v.isEmpty { firstName = v }
                if let v = local.lastName, !v.isEmpty { lastName = v }
                if let v = local.addressCity, !v.isEmpty { addressCity = v }
                if let v = local.addressState, !v.isEmpty { addressState = v }
                if let v = local.payoutMethod { payoutMethod = ConnectPayoutMethod(rawValue: v) ?? .instant }
                if let raw = local.lastStepRawValue,
                   let saved = Step(rawValue: raw),
                   saved != .success {
                    step = saved
                }
            }
            return
        }

        let ref = Firestore.firestore()
            .collection("users").document(uid)
            .collection("runner").document("connectDraft")
        guard let data = try? await ref.getDocument().data() else { return }
        await MainActor.run {
            if let v = data["firstName"] as? String, !v.isEmpty { firstName = v }
            if let v = data["lastName"] as? String, !v.isEmpty { lastName = v }
            if let v = data["addressCity"] as? String, !v.isEmpty { addressCity = v }
            if let v = data["addressState"] as? String, !v.isEmpty { addressState = v }
            if let v = data["payoutMethod"] as? String { payoutMethod = ConnectPayoutMethod(rawValue: v) ?? .instant }
        }
    }

    private func mergeStripePrefillIfNeeded() async {
        guard let status = try? await RunnerStripeConnectService.getAccountStatus(),
              let pre = status.individualPrefill else { return }
        await MainActor.run {
            if firstName.isEmpty, let v = pre.firstName, !v.isEmpty { firstName = v }
            if lastName.isEmpty, let v = pre.lastName, !v.isEmpty { lastName = v }
            if let day = pre.dobDay, let month = pre.dobMonth, let year = pre.dobYear,
               day > 0, month > 0, year > 0 {
                var comps = DateComponents()
                comps.day = day; comps.month = month; comps.year = year
                let defaultComps = Calendar.current.dateComponents([.day, .month, .year], from: Self.defaultDob)
                let isDefault = comps.day == defaultComps.day && comps.month == defaultComps.month && comps.year == defaultComps.year
                if !isDefault, let d = Calendar.current.date(from: comps) { dob = d }
            }
            if addressLine1.isEmpty, let v = pre.addressLine1, !v.isEmpty { addressLine1 = v }
            if addressCity.isEmpty, let v = pre.addressCity, !v.isEmpty { addressCity = v }
            if addressState.isEmpty, let v = pre.addressState, !v.isEmpty { addressState = v }
            if addressZip.isEmpty, let v = pre.addressZip, !v.isEmpty { addressZip = v }
        }
    }

    private func friendlyError(_ error: Error) -> String {
        let ns = error as NSError
        let msg = ns.localizedDescription
            .replacingOccurrences(of: "Functions.HTTPSCallable error: ", with: "")
            .trimmingCharacters(in: .whitespaces)
        return msg.isEmpty ? "Something went wrong. Try again." : msg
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

    private func stripeCreateCardToken(
        publishableKey: String,
        number: String,
        expMonth: UInt,
        expYear: UInt,
        cvc: String,
        name: String
    ) async throws -> String {
        #if canImport(StripePayments)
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

    @ViewBuilder
    private func connectField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            TextField(placeholder, text: text)
                .font(.body)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoomDropTheme.groupedFill.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

private struct StatePicker: View {
    @Binding var selection: String

    private static let states = [
        "AL","AK","AZ","AR","CA","CO","CT","DE","FL","GA",
        "HI","ID","IL","IN","IA","KS","KY","LA","ME","MD",
        "MA","MI","MN","MS","MO","MT","NE","NV","NH","NJ",
        "NM","NY","NC","ND","OH","OK","OR","PA","RI","SC",
        "SD","TN","TX","UT","VT","VA","WA","WV","WI","WY","DC",
    ]

    var body: some View {
        Menu {
            ForEach(Self.states, id: \.self) { state in
                Button(state) { selection = state }
            }
        } label: {
            HStack {
                Text(selection.isEmpty ? "State" : selection)
                    .font(.body)
                    .foregroundStyle(selection.isEmpty ? RoomDropTheme.secondaryLabel75 : RoomDropTheme.primaryLabel)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(RoomDropTheme.groupedFill.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct InstantPayoutFeeSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    feeRow(
                        headline: "1.5% per payout",
                        detail: "Stripe charges 1.5% of each instant payout amount (minimum $0.50)."
                    )
                    feeRow(
                        headline: "Deducted from your payout",
                        detail: "The fee comes out of the amount you receive — RoomDrop does not charge you separately."
                    )
                    feeRow(
                        headline: "Example",
                        detail: "A $20.00 payout has a $0.50 fee, so you receive $19.50."
                    )
                    feeRow(
                        headline: "ACH is always free",
                        detail: "Standard bank transfers take 1–3 business days and have no fee. You can switch at any time."
                    )
                }
                .padding(RoomDropTheme.screenEdgePadding)
            }
            .scrollContentBackground(.hidden)
            .background(RoomDropTheme.background)
            .navigationTitle("Instant payout fees")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(RoomDropTheme.cta)
                }
            }
        }
    }

    private func feeRow(headline: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(headline)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
