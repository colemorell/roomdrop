import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

struct RunnerApplicationFlowView: View {
    enum Step: Int, CaseIterable {
        case selfie, photo, residence, success
    }

    var startFromSelfieStep: Bool = false

    var onSubmitted: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var courierCapability: CourierCapability

    @State private var step: Step = .selfie

    @StateObject private var payoutConnect = RunnerConnectStatusStore()
    @State private var showNativePayoutOnboarding = false
    @State private var payoutSafariPresentation: RunnerApplicationSafariURL?
    @State private var payoutOpening = false
    @State private var payoutOpenError: String?

    @State private var selfieImage: UIImage?
    @State private var selfieImageUrl: String?
    @State private var studentImage: UIImage?
    @State private var studentIdImageUrl: String?
    @State private var scannedStudentId: String?
    @State private var applicantEmail = ""
    @State private var campuses: [RoomDropCampusSummary] = []
    @State private var buildings: [RoomDropBuildingSummary] = []
    @State private var selectedCampusId: String? = nil
    @State private var selectedBuildingId: String = ""
    @State private var catalogLoading = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var showStudentIdDuplicateAlert = false

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                progressBar(width: geo.size.width)

                Group {
                    if #available(iOS 26, *) {
                        EmptyView()
                    } else {
                        backRow(width: geo.size.width)
                    }
                }

                if anonymousBlock {
                    Spacer(minLength: 0)
                    anonymousMessage
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    Spacer()
                    Button("Close") {
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(RoomDropTheme.cta)
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    .padding(.bottom, 24)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            stepScrollOrFixed(geo: geo)

                            if showError, let errorMessage {
                                Text(errorMessage)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 8)
                            }

                            Spacer().frame(height: 12)

                            if step == .success {
                                successBottomActions()
                            } else {
                                bottomCapsuleButton()
                            }
                        }
                        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    }
                }
            }
            .background(RoomDropTheme.background.ignoresSafeArea())
        }
        .navigationBarBackButtonHidden(true)
        .navigationTitle("Become a Runner")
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
        .alert("Something went wrong", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Student ID already in use", isPresented: $showStudentIdDuplicateAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                "We detected another runner account with that student ID. "
                    + "Please sign in to that account or use a different student ID."
            )
        }
        .navigationDestination(isPresented: $showNativePayoutOnboarding) {
            RunnerConnectOnboardingFlowView(onComplete: {
                showNativePayoutOnboarding = false
                finishApplicationSuccess()
            })
        }
        .sheet(item: $payoutSafariPresentation) { item in
            RoomDropConnectSafariView(url: item.url)
        }
        .onAppear {
            NotificationCenter.default.post(name: .roomDropHideTabBar, object: nil)
        }
        .onDisappear {
            NotificationCenter.default.post(name: .roomDropShowTabBar, object: nil)
        }
        .task {
            await resume()
            await loadCatalog()
        }
        .onChange(of: step) { _, newStep in
            if newStep == .success {
                payoutConnect.listen(courierDocId: courierCapability.effectiveCourierDocIdForStripe)
            }
        }
        .onChange(of: courierCapability.courierDocId) { _, _ in
            if step == .success {
                payoutConnect.listen(courierDocId: courierCapability.effectiveCourierDocIdForStripe)
            }
        }
        .onChange(of: courierCapability.runnerApplicationStatus) { _, _ in
            if step == .success {
                payoutConnect.listen(courierDocId: courierCapability.effectiveCourierDocIdForStripe)
            }
        }
        .onChange(of: studentImage) { oldValue, newValue in
            if let newValue {
                studentIdImageUrl = nil
                Task {
                    let id = await RunnerStudentIDVisionParser.extractLikelyStudentIdNumber(from: newValue)
                    await MainActor.run {
                        scannedStudentId = id
                    }
                }
            } else if oldValue != nil {
                scannedStudentId = nil
            }
        }
    }

    private var anonymousBlock: Bool {
        Auth.auth().currentUser?.isAnonymous == true
    }

    @ViewBuilder
    private func stepScrollOrFixed(geo: GeometryProxy) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(titleText)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            ZStack {
                switch step {
                case .selfie:
                    RunnerSelfieCaptureView(
                        image: $selfieImage,
                        existingImageUrl: selfieImageUrl
                    )
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                case .photo:
                    RunnerStudentIDCaptureView(
                        image: $studentImage,
                        existingImageUrl: studentIdImageUrl,
                        scannedStudentId: $scannedStudentId
                    )
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                case .residence:
                    residencePickers
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                case .success:
                    successHeroContent
                }
            }
            .animation(.easeInOut(duration: 0.25), value: step)
            .padding(step == .success ? 0 : RoomDropTheme.cardInnerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.top, 20)
    }

    private var titleText: String {
        switch step {
        case .selfie: return "Your photo"
        case .photo: return "Student ID"
        case .residence: return "Where do you live?"
        case .success: return "Application sent"
        }
    }

    private var successHeroContent: some View {
        Text(
            "We’ll review your submission soon. Add how you get paid now, or finish later from the Runs tab."
        )
        .font(.system(size: 15))
        .foregroundStyle(RoomDropTheme.secondaryLabel75)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var anonymousMessage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Runner applications need a verified phone number.")
                .font(.body)
            Text("Use Sign in or create account, then come back to Become a Runner.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var residencePickers: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Email address")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                TextField("your@email.com", text: $applicantEmail)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoomDropTheme.groupedFill.opacity(0.55))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("Required for your payout account — must be a valid email address.")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }

            if catalogLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Loading buildings…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                RoomDropCampusBuildingPickerFields(
                    campuses: campuses,
                    buildings: buildings,
                    selectedCampusId: $selectedCampusId,
                    selectedBuildingId: $selectedBuildingId,
                    onCampusChange: {
                        Task { await reloadBuildingsForCampus() }
                    }
                )
            }
        }
    }

    private func progressBar(width: CGFloat) -> some View {
        let total = CGFloat(Step.allCases.count - 1)
        let idx = min(step.rawValue, Step.residence.rawValue)
        let progress = CGFloat(idx + 1) / total
        return ZStack(alignment: .leading) {
            Rectangle()
                .fill(Color.black.opacity(0.08))
                .frame(height: 6)
            Rectangle()
                .fill(RoomDropTheme.cta)
                .frame(width: step == .success ? width : width * progress, height: 6)
        }
        .frame(maxWidth: .infinity)
    }

    private func backRow(width: CGFloat) -> some View {
        HStack {
            Button(action: handleBack) {
                Image(systemName: "arrow.left")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 22)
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
        .padding(.bottom, 20)
    }

    private var buttonTitle: String {
        switch step {
        case .selfie: return "Continue"
        case .photo: return "Continue"
        case .residence: return "Submit application"
        case .success: return ""
        }
    }

    private var primaryDisabled: Bool {
        switch step {
        case .selfie:
            if selfieImage != nil { return false }
            return selfieImageUrl == nil
        case .photo:
            guard studentImage != nil || studentIdImageUrl != nil else { return true }
            return RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) == nil
        case .residence:
            return catalogLoading
                || selectedBuildingId.isEmpty
                || !Self.isValidEmail(applicantEmail)
        case .success:
            return true
        }
    }

    private func handlePrimary() {
        if isLoading { return }
        showError = false
        switch step {
        case .selfie:
            Task { await uploadSelfieStep() }
        case .photo:
            Task { await uploadPhotoStep() }
        case .residence:
            Task { await submitAll() }
        case .success:
            break
        }
    }

    @ViewBuilder
    private func successBottomActions() -> some View {
        VStack(spacing: 10) {
            if let payoutOpenError {
                Text(payoutOpenError)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                Task { await handleConnectPayoutTap() }
            } label: {
                HStack {
                    if payoutOpening {
                        RoomDropRunnerInlineSpinner()
                    } else {
                        Text("Connect payout")
                            .font(.system(size: 17, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .disabled(payoutOpening)

            Button {
                finishApplicationSuccess()
            } label: {
                Text("Set up later")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
            }
            .buttonStyle(.glass)
        }
        .padding(.bottom, 20)
    }

    private func finishApplicationSuccess() {
        onSubmitted?()
        dismiss()
    }

    private func handleConnectPayoutTap() async {
        payoutOpenError = nil
        guard let cid = courierCapability.effectiveCourierDocIdForStripe, !cid.isEmpty else {
            await MainActor.run {
                payoutOpenError = "We couldn’t start payout setup. Make sure you’re signed in and try again."
            }
            return
        }
        payoutConnect.listen(courierDocId: cid)

        let snap = try? await Firestore.firestore().collection("couriers").document(cid).getDocument()
        let data = snap?.data() ?? [:]
        let accountType = data["stripeAccountType"] as? String
        if accountType != "express" {
            await MainActor.run {
                showNativePayoutOnboarding = true
            }
            return
        }

        let acct = data["stripeConnectAccountId"] as? String
        let hasAcct = (acct?.hasPrefix("acct_") == true)
        let payoutsOn = data["stripePayoutsEnabled"] as? Bool ?? false

        await MainActor.run { payoutOpening = true }
        defer { Task { @MainActor in payoutOpening = false } }
        do {
            let url: URL
            if payoutsOn && hasAcct {
                url = try await RoomDropFunctionsService.getRunnerConnectDashboardLink()
            } else {
                url = try await RoomDropFunctionsService.getRunnerConnectOnboardingLink()
            }
            await MainActor.run {
                payoutSafariPresentation = RunnerApplicationSafariURL(url: url)
            }
        } catch {
            await MainActor.run {
                payoutOpenError = error.localizedDescription
            }
        }
    }

    private func handleBack() {
        errorMessage = nil
        switch step {
        case .photo:
            step = .selfie
        case .selfie:
            dismiss()
        case .residence:
            step = .photo
        case .success:
            dismiss()
        }
    }

    private static func isValidEmail(_ email: String) -> Bool {
        let t = email.trimmingCharacters(in: .whitespaces)
        return t.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
    }

    private func resume() async {
        guard Auth.auth().currentUser?.isAnonymous != true else { return }
        if let authEmail = Auth.auth().currentUser?.email?.trimmingCharacters(in: .whitespacesAndNewlines),
           !authEmail.isEmpty {
            applicantEmail = authEmail
        }
        if let app = try? await RunnerApplicationService.fetchApplication() {
            selfieImageUrl = app.selfieImageUrl
            studentIdImageUrl = app.studentIdImageUrl
            scannedStudentId = app.studentIdNumber
            if let rk = app.residenceKey, !rk.isEmpty { selectedBuildingId = rk }
            if applicantEmail.isEmpty, let ae = app.applicantEmail, !ae.isEmpty {
                applicantEmail = ae
            }
        }
        if startFromSelfieStep {
            await MainActor.run { step = .selfie }
            return
        }
        if selfieImageUrl == nil {
            step = .selfie
        } else if studentIdImageUrl != nil {
            step = .residence
        } else {
            step = .photo
        }
    }

    private func loadCatalog() async {
        catalogLoading = true
        defer { catalogLoading = false }
        guard let live = try? await RoomDropCampusCatalog.fetchLiveCampuses(), !live.isEmpty else { return }
        let preferred = live.first(where: { $0.id == selectedCampusId }) != nil ? selectedCampusId : live[0].id
        await MainActor.run {
            campuses = live
            selectedCampusId = preferred
        }
        guard let cid = preferred else { return }
        if let list = try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid), !list.isEmpty {
            await MainActor.run {
                buildings = list
                if !selectedBuildingId.isEmpty, list.contains(where: { $0.id == selectedBuildingId }) { return }
                selectedBuildingId = list[0].id
            }
        }
    }

    private func reloadBuildingsForCampus() async {
        guard let cid = selectedCampusId else { return }
        if let list = try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid), !list.isEmpty {
            await MainActor.run {
                buildings = list
                selectedBuildingId = list[0].id
            }
        } else {
            await MainActor.run {
                buildings = []
                selectedBuildingId = ""
            }
        }
    }

    private func uploadSelfieStep() async {
        isLoading = true
        defer { isLoading = false }
        do {
            if let img = selfieImage {
                let url = try await RunnerApplicationService.uploadSelfiePhoto(img)
                selfieImageUrl = url
                try await RunnerApplicationService.saveDraft(selfieImageUrl: url)
            } else if selfieImageUrl == nil {
                errorMessage = "Take your photo to continue."
                showError = true
                return
            } else {
                try await RunnerApplicationService.saveDraft()
            }
            step = .photo
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func uploadPhotoStep() async {
        guard studentImage != nil || studentIdImageUrl != nil else {
            errorMessage = "Take a photo of your student ID to continue."
            showError = true
            return
        }

        if await ensureCanonicalStudentIdForPhotoStep() == nil {
            await MainActor.run {
                errorMessage = "Enter at least \(RunnerApplicationService.minimumStudentIdDigitCount) digits for your student ID."
                showError = true
            }
            return
        }

        do {
            if try await studentIdIsAvailableForRunnerSignup() == false {
                return
            }
        } catch {
            await MainActor.run {
                errorMessage = mapRunnerSignupServerError(error)
                showError = true
            }
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            if let img = studentImage {
                let url = try await RunnerApplicationService.uploadStudentIdPhoto(img)
                studentIdImageUrl = url
                try await RunnerApplicationService.saveDraft(
                    studentIdImageUrl: url,
                    studentIdNumber: scannedStudentId
                )
            } else if studentIdImageUrl == nil {
                errorMessage = "Take a photo of your student ID to continue."
                showError = true
                return
            }
            await MainActor.run {
                step = .residence
            }
        } catch {
            await MainActor.run {
                errorMessage = mapRunnerSignupServerError(error)
                showError = true
            }
        }
    }

    private func ensureCanonicalStudentIdForPhotoStep() async -> String? {
        if let c = RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) {
            return c
        }
        if let img = studentImage {
            let id = await RunnerStudentIDVisionParser.extractLikelyStudentIdNumber(from: img)
            await MainActor.run {
                scannedStudentId = id
            }
        }
        return RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId)
    }

    private func studentIdIsAvailableForRunnerSignup() async throws -> Bool {
        guard let canon = RunnerApplicationService.completeCanonicalStudentIdNumber(from: scannedStudentId) else {
            return true
        }
        do {
            let available = try await RoomDropFunctionsService.checkRunnerStudentIdAvailable(studentIdNumber: canon)
            if !available {
                await MainActor.run {
                    showStudentIdDuplicateAlert = true
                }
                return false
            }
            return true
        } catch {
            if shouldAllowProceedWhenStudentIdCheckFails(error) {
                return true
            }
            throw error
        }
    }

    private func shouldAllowProceedWhenStudentIdCheckFails(_ error: Error) -> Bool {
        let ns = error as NSError
        guard ns.domain == FunctionsErrorDomain else { return false }
        switch ns.code {
        case FunctionsErrorCode.internal.rawValue,
             FunctionsErrorCode.unavailable.rawValue,
             FunctionsErrorCode.deadlineExceeded.rawValue,
             FunctionsErrorCode.unknown.rawValue:
            return true
        default:
            return false
        }
    }

    private func mapRunnerSignupServerError(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == FunctionsErrorDomain, ns.code == FunctionsErrorCode.failedPrecondition.rawValue {
            return ns.localizedDescription
        }
        return error.localizedDescription
    }

    private func submitAll() async {
        isLoading = true
        defer { isLoading = false }
        guard let selfieUrl = selfieImageUrl else {
            errorMessage = "Missing selfie."
            showError = true
            return
        }
        guard let imageUrl = studentIdImageUrl else {
            errorMessage = "Missing student ID photo."
            showError = true
            return
        }
        let em = applicantEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let buildingTitle = buildings.first(where: { $0.id == selectedBuildingId })?.title ?? selectedBuildingId
        do {
            if try await studentIdIsAvailableForRunnerSignup() == false {
                return
            }
            try await RunnerApplicationService.submitApplication(
                applicantEmail: em,
                selfieImageUrl: selfieUrl,
                studentIdImageUrl: imageUrl,
                studentIdNumber: scannedStudentId,
                residenceKey: selectedBuildingId,
                residenceDisplayName: buildingTitle
            )
            step = .success
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}

private struct RunnerApplicationSafariURL: Identifiable {
    let id = UUID()
    let url: URL
}
