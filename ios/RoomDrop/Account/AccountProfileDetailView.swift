import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore

enum AccountProfilePresentationContext: Equatable {
    case accountNavigation
    case sheetStandard
    case sheetFromHomeToolbar
}

struct AccountProfileDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authState: AuthState
    @EnvironmentObject var router: RoomDropRouter
    @EnvironmentObject private var profileCache: RoomDropProfileImageCache

    var presentationContext: AccountProfilePresentationContext = .accountNavigation

    @State private var firstName = ""
    @State private var lastName = ""
    @State private var profileEmail = ""
    @State private var runnerApplication: RunnerApplicationRecord?
    @State private var profileDidLoad = false
    @State private var nameSaveTask: Task<Void, Never>?
    @State private var emailSaveTask: Task<Void, Never>?
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var showImagePicker = false
    @State private var pickedImage: UIImage?
    @State private var uploadingPhoto = false
    @State private var uploadError: String?

    @State private var showPhoneLockedAlert = false
    @State private var showEmailLockedAlert = false
    @State private var showSignOutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var showDeleteReverify = false
    @State private var deleteBusy = false
    @State private var deleteError: String?
    @State private var goRunnerFlow = false
    @State private var showGuestNeedsAccountAlert = false
    @StateObject private var preferenceStatus = RoomDropProfilePreferenceStatus()
    @State private var emailReceiptsEnabled = true
    @State private var emailReceiptsSaveTask: Task<Void, Never>?
    @State private var dropDeliveryPreference = "leave_at_door"
    @State private var dropDeliverySaveTask: Task<Void, Never>?

    private let mainCardHeight: CGFloat = 220
    private let mainCardCornerRadius: CGFloat = 16
    private let fieldRowVerticalPadding: CGFloat = 16
    private let actionsRowVerticalPadding: CGFloat = 16

    private var isGuest: Bool { authState.isGuest }

    private var customerSinceYear: String {
        guard let created = authState.user?.metadata.creationDate else { return "—" }
        return "\(Calendar.current.component(.year, from: created))"
    }

    private var emailLocked: Bool {
        if authState.user?.isEmailVerified == true { return true }
        if runnerApplication?.status == .approved { return true }
        return false
    }

    private var resolvedFirstName: String {
        if !firstName.isEmpty { return firstName }
        if let dn = authState.user?.displayName {
            let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if parts.count >= 1 { return String(parts[0]) }
        }
        return ""
    }

    private var resolvedLastName: String {
        if !lastName.isEmpty { return lastName }
        if let dn = authState.user?.displayName {
            let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            if parts.count >= 2 { return String(parts[1]) }
        }
        return ""
    }

    private var runnerPromoTitle: String {
        guard let app = runnerApplication else {
            return "Sign up to be a runner"
        }
        switch app.status {
        case .approved:
            return "Runner account"
        case .draft:
            return "Continue your application"
        case .pendingReview, .rejected, .withdrawn:
            return "Runner application"
        }
    }

    private var runnerPromoSubtitle: String {
        guard let app = runnerApplication else {
            return "Deliver on campus, on your schedule."
        }
        switch app.status {
        case .approved:
            return "View runner account"
        case .draft:
            return "Pick up where you left off."
        case .pendingReview:
            return "We’re reviewing your submission."
        case .rejected:
            return "Tap for details."
        case .withdrawn:
            return "You’re no longer running. Tap for details."
        }
    }

    private var profileHeroTop: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Group {
                    if isGuest {
                        RoomDropProfilePhotoImage(
                            image: profileCache.image,
                            photoIdentity: profileCache.currentPhotoURL,
                            placeholderStyle: .secondary
                        )
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                        .accessibilityLabel("Profile photo")
                    } else {
                        Button {
                            showImagePicker = true
                        } label: {
                            ZStack {
                                RoomDropProfilePhotoImage(
                                    image: profileCache.image,
                                    photoIdentity: profileCache.currentPhotoURL,
                                    placeholderStyle: .secondary
                                )
                                .frame(width: 48, height: 48)
                                .clipShape(Circle())

                                Circle()
                                    .fill(Color.black.opacity(0.4))

                                if uploadingPhoto {
                                    RoomDropSplashSpinner(palette: .onCTA, diameter: 22)
                                } else {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .disabled(uploadingPhoto)
                        .accessibilityLabel("Change profile photo")
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if resolvedFirstName.isEmpty, resolvedLastName.isEmpty {
                        Text("Your name")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        if !resolvedFirstName.isEmpty {
                            Text(resolvedFirstName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                        }
                        if !resolvedLastName.isEmpty {
                            Text(resolvedLastName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                        }
                    }
                }

                Text("Customer since \(customerSinceYear)")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if presentationContext != .sheetFromHomeToolbar {
                Image("BrandLogoRed")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 80, height: 80)
                    .foregroundStyle(RoomDropTheme.cta)
                    .accessibilityLabel("RoomDrop")
                    .offset(y: -10)
            }
        }
    }

    private var profileMainCardLikeAccount: some View {
        let topH = mainCardHeight * 0.62
        let bottomH = mainCardHeight * 0.38

        return VStack(spacing: 0) {
            profileHeroTop
                .padding(.top, 32)
                .padding(.bottom, 18)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoomDropTheme.background)
                .frame(height: topH)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if isGuest {
                    showGuestNeedsAccountAlert = true
                } else {
                    goRunnerFlow = true
                }
            } label: {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(RoomDropTheme.groupedFill)
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(runnerPromoTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                                .multilineTextAlignment(.leading)
                            Text(runnerPromoSubtitle)
                                .font(.caption)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
                    .padding(.horizontal, RoomDropTheme.cardInnerPadding)
                    .padding(.vertical, 14)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
            .buttonStyle(.plain)
            .frame(height: bottomH)
        }
        .frame(height: mainCardHeight)
        .frame(maxWidth: .infinity)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var profileInfoCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("First name", text: $firstName)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .textContentType(.givenName)
                .padding(.vertical, fieldRowVerticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: firstName) { _, _ in
                    scheduleNameSave()
                }

            Divider()

            TextField("Last name", text: $lastName)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .textContentType(.familyName)
                .padding(.vertical, fieldRowVerticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onChange(of: lastName) { _, _ in
                    scheduleNameSave()
                }

            Divider()

            Group {
                if let phone = authState.user?.phoneNumber {
                    Button {
                        showPhoneLockedAlert = true
                    } label: {
                        Text(phone)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, fieldRowVerticalPadding)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("—")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, fieldRowVerticalPadding)
                }
            }

            Divider()

            Group {
                if emailLocked {
                    Button {
                        showEmailLockedAlert = true
                    } label: {
                        Text(profileEmail.isEmpty ? "—" : profileEmail)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, fieldRowVerticalPadding)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    TextField("Email", text: $profileEmail)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .padding(.vertical, fieldRowVerticalPadding)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onChange(of: profileEmail) { _, _ in
                            scheduleEmailSave()
                        }
                }
            }
        }
        .disabled(isGuest)
        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var profileActionsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                showSignOutConfirm = true
            } label: {
                Text("Sign out")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.cta)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, actionsRowVerticalPadding)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isGuest {
                Divider()

                Button {
                    showDeleteConfirm = true
                } label: {
                    HStack {
                        if deleteBusy {
                            RoomDropSplashSpinner(diameter: 22)
                        } else {
                            Text("Delete account")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, actionsRowVerticalPadding)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(deleteBusy)
            }
        }
        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private func performSignOut() {
        router.clearLocalProfileFlag()
        profileCache.clearSession()
        authState.signOut()
    }

    @ViewBuilder
    private var runnerDestination: some View {
        if let app = runnerApplication {
            switch app.status {
            case .approved:
                RunnerAccountView()
            case .draft:
                RunnerApplicationFlowView(onSubmitted: {
                    Task { await loadRunnerApp() }
                })
            case .pendingReview, .rejected, .withdrawn:
                RunnerApplicationDetailView()
            }
        } else {
            RunnerApplicationFlowView(onSubmitted: {
                Task { await loadRunnerApp() }
            })
        }
    }

    private var profileScrollContent: some View {
        HStack {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 20) {
                profileMainCardLikeAccount

                profileInfoCard

                AccountDeliveryPreferenceCard(selection: $dropDeliveryPreference) { newValue in
                    scheduleDropDeliverySave(raw: newValue)
                }
                .disabled(isGuest)

                AccountProfilePreferencesCard(
                    permissionStatus: preferenceStatus,
                    emailReceiptsEnabled: $emailReceiptsEnabled,
                    onEmailReceiptsChange: { newValue in
                        scheduleEmailReceiptsSave(enabled: newValue)
                    }
                )
                .disabled(isGuest)

                profileActionsCard
            }
            .frame(maxWidth: RoomDropTheme.maxFormWidth, alignment: .leading)
            Spacer(minLength: 0)
        }
        .roomDropScrollHStackFullWidth()
        .padding(.horizontal, RoomDropTheme.screenEdgePadding)
        .padding(.top, 10)
        .padding(.bottom, 54)
    }

    private var homeToolbarSheetNavLogo: some View {
        Image("RoomDropRedIcon")
            .resizable()
            .renderingMode(.template)
            .scaledToFit()
            .frame(height: 34)
            .frame(maxWidth: 240, alignment: .leading)
            .foregroundStyle(RoomDropTheme.cta)
            .allowsHitTesting(false)
            .accessibilityLabel("RoomDrop")
    }

    private var homeToolbarSheetCloseButton: some View {
        Button(role: .cancel) {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
        }
        .accessibilityLabel("Close")
    }

    @ViewBuilder
    private var profileScrollRoot: some View {
        if presentationContext == .sheetFromHomeToolbar {
            if #available(iOS 26.0, *) {
                ScrollView { profileScrollContent }
                    .scrollEdgeEffectStyle(.soft, for: .top)
            } else {
                ScrollView { profileScrollContent }
            }
        } else {
            ScrollView { profileScrollContent }
        }
    }

    private var profileBaseView: some View {
        profileScrollRoot
            .scrollContentBackground(.hidden)
            .background(RoomDropTheme.background)
            .navigationTitle(presentationContext == .sheetFromHomeToolbar ? "" : "Profile")
            .toolbarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .tint(RoomDropTheme.cta)
            .toolbar {
                if presentationContext == .sheetFromHomeToolbar {
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarLeading) {
                            homeToolbarSheetNavLogo
                        }
                        .sharedBackgroundVisibility(.hidden)
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarSheetCloseButton
                        }
                    } else {
                        ToolbarItem(placement: .topBarLeading) {
                            homeToolbarSheetNavLogo
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            homeToolbarSheetCloseButton
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: URL(string: "https://roomdrop.example.com")!) {
                            Image(systemName: "globe")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(RoomDropTheme.cta)
                        }
                    }
                }
            }
            .navigationDestination(isPresented: $goRunnerFlow) {
                runnerDestination
            }
    }

    private var profileAlertsView: some View {
        profileBaseView
            .alert("Couldn’t load profile", isPresented: Binding(
                get: { loadError != nil },
                set: { if !$0 { loadError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(loadError ?? "")
            }
            .alert("Couldn’t save", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
            .alert("Couldn’t upload photo", isPresented: Binding(
                get: { uploadError != nil },
                set: { if !$0 { uploadError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(uploadError ?? "")
            }
            .alert("Phone number", isPresented: $showPhoneLockedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("You can’t change your phone number here — it’s tied to your verified sign-in. To use a different number, sign out and create an account with that number.")
            }
            .alert("Email", isPresented: $showEmailLockedAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("You can’t change your email here while it’s verified or locked for an approved Runner account.")
            }
            .alert("Sign out?", isPresented: $showSignOutConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Sign out", role: .destructive) {
                    performSignOut()
                }
            } message: {
                Text("Are you sure you want to sign out?")
            }
            .alert("Delete your account?", isPresented: $showDeleteConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task { await attemptDeleteAccount() }
                }
            } message: {
                Text("Are you sure you want to delete your account? This cannot be undone.")
            }
            .alert("Couldn’t delete account", isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(deleteError ?? "")
            }
            .alert("Account required", isPresented: $showGuestNeedsAccountAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Create account") {
                    router.openSignUpFromGuest()
                }
            } message: {
                Text("Create a free account with your phone number to edit your profile, use rewards, or become a runner.")
            }
    }

    var body: some View {
        profileAlertsView
            .task {
                await loadProfile()
                await loadRunnerApp()
                await profileCache.loadFromUserDocumentIfNeeded()
                await MainActor.run { profileDidLoad = true }
                await preferenceStatus.refreshAll()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                Task { await preferenceStatus.refreshAll() }
            }
            .sheet(isPresented: $showImagePicker) {
                AccountImagePicker(image: $pickedImage)
            }
            .sheet(isPresented: $showDeleteReverify) {
                AccountDeleteReverifySheet {
                    router.clearLocalProfileFlag()
                    profileCache.clearSession()
                    authState.signOut()
                }
            }
            .onChange(of: pickedImage) { _, img in
                guard let img else { return }
                Task {
                    await uploadPhoto(img)
                    pickedImage = nil
                }
            }
            .onDisappear {
                nameSaveTask?.cancel()
                emailSaveTask?.cancel()
                emailReceiptsSaveTask?.cancel()
                dropDeliverySaveTask?.cancel()
            }
    }

    private func scheduleNameSave() {
        guard profileDidLoad, !isGuest else { return }
        nameSaveTask?.cancel()
        nameSaveTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            await saveProfileNamesOnly()
        }
    }

    private func scheduleEmailSave() {
        guard profileDidLoad, !emailLocked, !isGuest else { return }
        emailSaveTask?.cancel()
        emailSaveTask = Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            await saveEmailFieldOnly()
        }
    }

    private func scheduleEmailReceiptsSave(enabled: Bool) {
        guard profileDidLoad, !isGuest else { return }
        emailReceiptsSaveTask?.cancel()
        emailReceiptsSaveTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await saveEmailReceiptsPreference(enabled)
        }
    }

    private func scheduleDropDeliverySave(raw: String) {
        guard profileDidLoad, !isGuest else { return }
        dropDeliverySaveTask?.cancel()
        dropDeliverySaveTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await saveDropDeliveryPreference(raw)
        }
    }

    @MainActor
    private func saveEmailReceiptsPreference(_ enabled: Bool) async {
        saveError = nil
        do {
            try await RoomDropService.updateEmailReceiptsPreference(enabled)
        } catch {
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func saveDropDeliveryPreference(_ raw: String) async {
        saveError = nil
        do {
            try await RoomDropService.updateDropDeliveryPreference(raw)
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func loadProfile() async {
        loadError = nil
        guard let ref = RoomDropService.userDocumentRef() else { return }
        do {
            let snap = try await ref.getDocument()
            let data = snap.data() ?? [:]
            await MainActor.run {
                firstName = data["firstName"] as? String ?? ""
                lastName = data["lastName"] as? String ?? ""
                profileEmail = data["email"] as? String ?? ""
                if firstName.isEmpty, lastName.isEmpty, let dn = authState.user?.displayName {
                    let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                    if parts.count >= 1 { firstName = String(parts[0]) }
                    if parts.count >= 2 { lastName = String(parts[1]) }
                }
                if profileEmail.isEmpty, let authEmail = authState.user?.email, !authEmail.isEmpty {
                    profileEmail = authEmail
                }
                if let er = data["emailReceiptsEnabled"] as? Bool {
                    emailReceiptsEnabled = er
                } else {
                    emailReceiptsEnabled = true
                }
                if let p = data["dropDeliveryPreference"] as? String, p == "hand_to_me" {
                    dropDeliveryPreference = "hand_to_me"
                } else {
                    dropDeliveryPreference = "leave_at_door"
                }
            }
        } catch {
            await MainActor.run { loadError = error.localizedDescription }
        }
    }

    private func loadRunnerApp() async {
        let app = try? await RunnerApplicationService.fetchApplication()
        await MainActor.run {
            runnerApplication = app
        }
    }

    private func uploadPhoto(_ image: UIImage) async {
        guard authState.user?.isAnonymous != true else { return }
        uploadingPhoto = true
        defer { uploadingPhoto = false }
        do {
            let url = try await RoomDropProfileService.uploadProfilePhoto(image)
            await MainActor.run {
                profileCache.applyUploadedPhoto(image, url: url)
            }
        } catch {
            await MainActor.run { uploadError = error.localizedDescription }
        }
    }

    @MainActor
    private func saveProfileNamesOnly() async {
        saveError = nil
        do {
            try await RoomDropService.commitDisplayName(first: firstName, last: lastName)
            try await RoomDropService.updateProfileFields(firstName: firstName, lastName: lastName)
        } catch {
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func saveEmailFieldOnly() async {
        guard !emailLocked, let ref = RoomDropService.userDocumentRef() else { return }
        let trimmed = profileEmail.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        saveError = nil
        do {
            try await ref.setData(
                ["email": trimmed, "updatedAt": FieldValue.serverTimestamp()],
                merge: true
            )
        } catch {
            saveError = error.localizedDescription
        }
    }

    @MainActor
    private func attemptDeleteAccount() async {
        deleteError = nil
        guard let user = Auth.auth().currentUser else {
            deleteError = "No account to delete."
            return
        }
        deleteBusy = true
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            user.delete { error in
                Task { @MainActor in
                    deleteBusy = false
                    if error == nil {
                        router.clearLocalProfileFlag()
                        profileCache.clearSession()
                        authState.signOut()
                        cont.resume()
                        return
                    }
                    let ns = error! as NSError
                    if ns.domain == AuthErrorDomain, ns.code == AuthErrorCode.requiresRecentLogin.rawValue {
                        showDeleteReverify = true
                    } else {
                        deleteError = error!.localizedDescription
                    }
                    cont.resume()
                }
            }
        }
    }
}
