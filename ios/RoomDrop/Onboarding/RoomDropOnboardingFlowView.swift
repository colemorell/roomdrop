import SwiftUI
import UIKit
import FirebaseAuth
import FirebaseFirestore

enum RoomDropOnboardingMode {
    case signIn
    case signUp
}

struct RoomDropOnboardingProfile {
    var email = ""
    var phoneDigits = ""
    var firstName = ""
    var lastName = ""
}

struct RoomDropOnboardingFlowView: View {
    enum Step: Int, CaseIterable {
        case phone, verify, name, email, residence, campusRequest
    }

    let mode: RoomDropOnboardingMode
    let onExit: () -> Void
    let onFinished: () -> Void

    @State private var profile = RoomDropOnboardingProfile()
    @State private var step: Step = .phone
    @State private var verificationID: String?
    @State private var otp = ""
    @FocusState private var phoneFocused: Bool
    @FocusState private var otpFieldFocused: Bool
    @State private var isLoading = false
    @State private var showError = false
    @State private var errorMessage: String?
    @State private var campuses: [RoomDropCampusSummary] = []
    @State private var buildings: [RoomDropBuildingSummary] = []
    @State private var selectedCampusId: String? = nil
    @State private var selectedBuildingId: String = ""
    @State private var room = ""
    @State private var catalogLoading = false
    @State private var showCollegeSearch = false

    @Environment(\.scenePhase) private var scenePhase

    private var stepTransitionSliding: AnyTransition {
        .asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.black.opacity(0.08))
                        .frame(height: 6)
                    Rectangle()
                        .fill(RoomDropTheme.cta)
                        .frame(width: progressWidth(geo: geo), height: 6)
                        .animation(.easeInOut(duration: 0.3), value: step)
                }
                .frame(maxWidth: .infinity)

                Group {
                    if #available(iOS 26, *) {
                        EmptyView()
                    } else {
                        HStack {
                            Button(action: handleBack) {
                                Image(systemName: "arrow.left")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 22)
                            }
                            .padding(.leading, geo.size.width * 0.08)
                            Spacer()
                        }
                        .padding(.top, 24)
                    }
                }

                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(titleText)
                            .font(.system(size: 30, weight: .medium))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(subtitleText)
                            .font(.system(size: 14))
                            .foregroundStyle(Color.black.opacity(0.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    ZStack {
                        switch step {
                        case .phone:
                            phoneInputView
                                .transition(stepTransitionSliding)
                        case .verify:
                            otpInputView
                                .transition(stepTransitionSliding)
                        case .name:
                            nameInputView
                                .transition(stepTransitionSliding)
                        case .email:
                            emailInputView
                                .transition(stepTransitionSliding)
                        case .residence:
                            residenceInputView
                                .transition(stepTransitionSliding)
                        case .campusRequest:
                            campusRequestView
                                .transition(stepTransitionSliding)
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: step)
                }
                .padding(.horizontal, geo.size.width * 0.08)
                .padding(.top, 24)

                if showError, let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, geo.size.width * 0.08)
                        .padding(.top, 8)
                }

                Spacer().frame(height: 24)

                bottomActionBar
                    .animation(nil, value: step)
                    .padding(.horizontal, geo.size.width * 0.08)
                    .padding(.bottom, 24)
            }
            .background(Color.white.ignoresSafeArea())
            .onChange(of: scenePhase) { _, phase in
                if phase == .active, step == .verify {
                    otpFieldFocused = true
                }
            }
            .sheet(isPresented: $showCollegeSearch) {
                CollegeSearchSheet(onFinishOnboarding: {
                    onFinished()
                })
            }
        }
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
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func progressWidth(geo: GeometryProxy) -> CGFloat {
        let w = geo.size.width
        if mode == .signIn {
            switch step {
            case .phone: return w * 0.5
            case .verify, .name, .email, .residence, .campusRequest: return w
            }
        }
        if step == .campusRequest { return w }
        let total = CGFloat(Step.allCases.count - 1)
        return CGFloat(step.rawValue + 1) / total * w
    }

    private var titleText: String {
        switch step {
        case .phone:         return "What's your phone number?"
        case .verify:        return "Verify your number"
        case .name:          return "What's your name?"
        case .email:         return "What's your email?"
        case .residence:     return "Where do you live?"
        case .campusRequest: return "Coming to your campus"
        }
    }

    private var subtitleText: String {
        switch step {
        case .phone:         return "We'll send you a verification code."
        case .verify:        return "Enter the code we sent to your phone."
        case .name:          return "Optional — you can add this later from Account."
        case .email:         return "Optional — for receipts and notifications."
        case .residence:     return "We use this to find runners available near you."
        case .campusRequest: return "Help us bring RoomDrop to your school."
        }
    }

    private var buttonTitle: String {
        switch step {
        case .campusRequest: return "Continue to RoomDrop"
        case .residence:     return "Finish"
        default:             return "Continue"
        }
    }

    private var primaryDisabled: Bool {
        step == .residence
            && (catalogLoading
                || selectedCampusId == nil
                || selectedBuildingId.isEmpty
                || room.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @ViewBuilder
    private var bottomActionBar: some View {
        VStack(spacing: 10) {
            if step == .residence {
                Button {
                    Task { await skipResidenceStep() }
                } label: {
                    Text("Skip")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.glass)
                .disabled(isLoading)
            }

            if step == .name {
                Button {
                    skipNameStep()
                } label: {
                    Text("Skip")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.glass)
                .disabled(isLoading)
            }

            if step == .email {
                Button {
                    Task { await skipEmailStep() }
                } label: {
                    Text("Skip")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                }
                .buttonStyle(.glass)
                .disabled(isLoading)
            }

            Button(action: handleContinue) {
                HStack {
                    if isLoading {
                        RoomDropInlineSpinner()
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
            .disabled(isLoading || primaryDisabled)
        }
    }

    private func handleBack() {
        switch step {
        case .phone:
            isLoading = false
            showError = false
            errorMessage = nil
            phoneFocused = false
            onExit()
        case .verify:
            step = .phone
            otp = ""
            verificationID = nil
        case .name:          step = .verify
        case .email:         step = .name
        case .residence:     step = .email
        case .campusRequest: step = .residence
        }
    }

    private func skipNameStep() {
        if mode == .signIn {
            onFinished()
        } else {
            profile.firstName = ""
            profile.lastName = ""
            step = .email
        }
    }

    private func skipEmailStep() async {
        profile.email = ""
        step = .residence
        await loadCatalogForResidence()
    }

    private func handleContinue() {
        if isLoading { return }
        showError = false
        switch step {
        case .phone:
            sendCode()
        case .verify:
            guard otp.count >= 6 else {
                show("Enter the verification code")
                return
            }
            verifyCode()
        case .name:
            if mode == .signIn {
                Task { await completeProfileAndFinish() }
            } else {
                step = .email
            }
        case .email:
            step = .residence
            Task { await loadCatalogForResidence() }
        case .residence:
            Task { await completeProfileAndFinish() }
        case .campusRequest:
            onFinished()
        }
    }

    private func sendCode() {
        let digits = profile.phoneDigits
        guard digits.count == 10 else {
            show("Enter a valid US mobile number")
            return
        }
        isLoading = true
        let e164 = "+1" + digits
        PhoneAuthProvider.provider().verifyPhoneNumber(e164, uiDelegate: RoomDropPhoneAuthUIDelegate.shared) { id, error in
            DispatchQueue.main.async {
                self.isLoading = false
                if let error {
                    let nsError = error as NSError
                    #if targetEnvironment(simulator)
                    if nsError.domain == AuthErrorDomain, nsError.code == 17999 {
                        self.show("Phone verification needs a real device or complete the reCAPTCHA step.")
                    } else {
                        self.show(error.localizedDescription)
                    }
                    #else
                    self.show(error.localizedDescription)
                    #endif
                    return
                }
                guard let id else {
                    self.show("Failed to send verification code. Please try again.")
                    return
                }
                self.verificationID = id
                self.step = .verify
                self.otp = ""
            }
        }
    }

    private func verifyCode() {
        if isLoading { return }
        guard let vid = verificationID else {
            show("Session expired. Go back and request a new code.")
            return
        }
        guard otp.count >= 6 else { return }
        isLoading = true
        let credential = PhoneAuthProvider.provider().credential(withVerificationID: vid, verificationCode: otp)
        Auth.auth().signIn(with: credential) { _, error in
            Task { @MainActor in
                if let error {
                    isLoading = false
                    show(error.localizedDescription)
                    return
                }
                await afterPhoneSignIn()
                isLoading = false
            }
        }
    }

    private func afterPhoneSignIn() async {
        do {
            try await RoomDropService.ensureUserProfileCallable()
        } catch {
            show("Could not sync profile (\(error.localizedDescription)). You can retry from Account.")
        }

        guard let ref = RoomDropService.userDocumentRef() else {
            step = .name
            return
        }
        do {
            let snap = try await ref.getDocument()
            let data = snap.data() ?? [:]
            let first = (data["firstName"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let last  = (data["lastName"]  as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
            let dn    = Auth.auth().currentUser?.displayName?.trimmingCharacters(in: .whitespaces) ?? ""
            if !first.isEmpty, !last.isEmpty {
                onFinished()
                return
            }
            if first.isEmpty, last.isEmpty, !dn.isEmpty {
                let parts = dn.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                profile.firstName = parts.first.map(String.init) ?? ""
                profile.lastName  = parts.count > 1 ? String(parts[1]) : ""
            }
            step = .name
        } catch {
            step = .name
        }
    }

    @MainActor
    private func completeProfileAndFinish() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await RoomDropService.commitDisplayName(first: profile.firstName, last: profile.lastName)
            try await RoomDropService.ensureUserProfileCallable()
            try await RoomDropService.updateProfileFields(firstName: profile.firstName, lastName: profile.lastName)
            if !profile.email.trimmingCharacters(in: .whitespaces).isEmpty,
               let ref = RoomDropService.userDocumentRef() {
                try await ref.setData(
                    ["email": profile.email.trimmingCharacters(in: .whitespaces), "updatedAt": FieldValue.serverTimestamp()],
                    merge: true
                )
            }
            if step == .residence {
                guard let building = buildings.first(where: { $0.id == selectedBuildingId }),
                      selectedCampusId != nil else {
                    show("Select your university and building.")
                    return
                }
                let trimmedRoom = room.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedRoom.isEmpty else {
                    show("Enter your room or apartment number.")
                    return
                }
                let campusForDoc: String? = {
                    let x = building.campusId.trimmingCharacters(in: .whitespacesAndNewlines)
                    return x.isEmpty ? nil : x
                }()
                let newAddressId = try await RoomDropAddressService.saveAddress(
                    campusId: campusForDoc,
                    buildingKey: building.id,
                    buildingDisplayName: building.title,
                    room: trimmedRoom
                )
                if let uid = Auth.auth().currentUser?.uid, !uid.isEmpty {
                    let primary = RoomDropSavedAddress(
                        id: newAddressId,
                        campusId: campusForDoc,
                        buildingKey: building.id,
                        buildingDisplayName: building.title,
                        room: trimmedRoom
                    )
                    RoomDropHomeAddressCache.savePrimary(primary, for: uid)
                }
            }
            onFinished()
        } catch {
            show(error.localizedDescription)
        }
    }

    @MainActor
    private func skipResidenceStep() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await saveProfileWithoutResidence()
            onFinished()
        } catch {
            show(error.localizedDescription)
        }
    }

    @MainActor
    private func navigateToCampusRequest() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await saveProfileWithoutResidence()
            step = .campusRequest
        } catch {
            show(error.localizedDescription)
        }
    }

    private func saveProfileWithoutResidence() async throws {
        try await RoomDropService.commitDisplayName(first: profile.firstName, last: profile.lastName)
        try await RoomDropService.ensureUserProfileCallable()
        try await RoomDropService.updateProfileFields(firstName: profile.firstName, lastName: profile.lastName)
        if !profile.email.trimmingCharacters(in: .whitespaces).isEmpty,
           let ref = RoomDropService.userDocumentRef() {
            try await ref.setData(
                ["email": profile.email.trimmingCharacters(in: .whitespaces), "updatedAt": FieldValue.serverTimestamp()],
                merge: true
            )
        }
    }

    private func show(_ message: String) {
        errorMessage = message
        showError = true
    }

    private func loadCatalogForResidence() async {
        catalogLoading = true
        defer { catalogLoading = false }
        guard let live = try? await RoomDropCampusCatalog.fetchLiveCampuses(), !live.isEmpty else { return }
        await MainActor.run {
            campuses = live
            selectedCampusId = nil
            buildings = []
            selectedBuildingId = ""
        }
    }

    private func reloadBuildingsForResidence() async {
        guard let cid = selectedCampusId else { return }
        let list = (try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid)) ?? []
        await MainActor.run {
            buildings = list
            selectedBuildingId = ""
        }
    }

    private var phoneInputView: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.45), lineWidth: 2)
                .frame(height: 60)
                .background(Color.white)

            Text(formattedPhone(profile.phoneDigits))
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.black)
                .padding(.leading, 16)
                .allowsHitTesting(false)

            TextField("", text: Binding(
                get: { profile.phoneDigits },
                set: { newVal in
                    let digits = String(newVal.filter(\.isNumber))
                    if digits.count == 11, digits.hasPrefix("1") {
                        profile.phoneDigits = String(digits.dropFirst())
                    } else {
                        profile.phoneDigits = String(digits.prefix(10))
                    }
                }
            ))
            .keyboardType(.phonePad)
            .textContentType(.telephoneNumber)
            .focused($phoneFocused)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.clear)
            .tint(.clear)
            .padding(.horizontal, 16)
            .frame(height: 60)
            .onTapGesture { phoneFocused = true }
        }
        .onAppear { phoneFocused = true }
    }

    private func formattedPhone(_ digits: String) -> String {
        var result = "+1 "
        let trimmed = String(digits.prefix(10))
        let area   = trimmed.prefix(3)
        let prefix = trimmed.dropFirst(3).prefix(3)
        let line   = trimmed.dropFirst(6)
        result += area.isEmpty ? "(" : "(\(area))"
        if trimmed.count >= 4 { result += " \(prefix)" }
        if trimmed.count >= 7 { result += "-\(line)" }
        return result
    }

    private var otpInputView: some View {
        RoomDropOTPDigitField(otp: $otp, isFocused: $otpFieldFocused)
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    otpFieldFocused = true
                }
            }
            .onChange(of: otp) { _, newValue in
                if newValue.count == 6, !isLoading {
                    verifyCode()
                }
            }
    }

    private var nameInputView: some View {
        VStack(spacing: 12) {
            borderedField(placeholder: "First name", text: $profile.firstName, contentType: .givenName)
            borderedField(placeholder: "Last name",  text: $profile.lastName,  contentType: .familyName)
        }
    }

    private var emailInputView: some View {
        borderedField(placeholder: "Email", text: $profile.email, contentType: .emailAddress, keyboard: .emailAddress)
    }

    private var residenceInputView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if catalogLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading campuses…")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.black.opacity(0.45))
                }
                .frame(height: 60)
            } else {
                Menu {
                    ForEach(campuses) { campus in
                        Button(campus.name) {
                            selectedCampusId = campus.id
                            selectedBuildingId = ""
                            Task { await reloadBuildingsForResidence() }
                        }
                    }
                } label: {
                    borderedMenuLabel(
                        text: selectedCampusId.flatMap { id in campuses.first(where: { $0.id == id })?.name }
                            ?? "Select university"
                    )
                }
                .buttonStyle(.plain)
                .disabled(campuses.isEmpty)

                Menu {
                    ForEach(buildings) { building in
                        Button(building.title) { selectedBuildingId = building.id }
                    }
                } label: {
                    borderedMenuLabel(
                        text: buildings.first(where: { $0.id == selectedBuildingId })?.title ?? "Select building"
                    )
                }
                .buttonStyle(.plain)
                .disabled(selectedCampusId == nil || buildings.isEmpty)

                borderedField(placeholder: "Room / apt #", text: $room, contentType: .streetAddressLine2)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await navigateToCampusRequest() }
                } label: {
                    Text("Don't see your campus?")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.black.opacity(0.45))
                        .underline()
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
                .padding(.top, 4)
            }
        }
    }

    private var campusRequestView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(
                "RoomDrop is expanding every semester and adding new campuses all the time. "
                + "Let us know your school and we'll reach out as soon as we launch there."
            )
            .font(.system(size: 16))
            .foregroundStyle(Color.black.opacity(0.7))
            .fixedSize(horizontal: false, vertical: true)

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showCollegeSearch = true
            } label: {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.black.opacity(0.45), lineWidth: 2)
                        .frame(height: 60)
                        .background(Color.white)
                    HStack(spacing: 12) {
                        Image(systemName: "building.columns")
                            .foregroundStyle(Color.black.opacity(0.7))
                        Text("Add your college")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.black)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.black.opacity(0.3))
                    }
                    .padding(.horizontal, 16)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func borderedMenuLabel(text: String) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.45), lineWidth: 2)
                .frame(height: 60)
                .background(Color.white)
            HStack {
                Text(text)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.black.opacity(0.45))
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 60)
    }

    private func borderedField(
        placeholder: String,
        text: Binding<String>,
        contentType: UITextContentType,
        keyboard: UIKeyboardType = .default
    ) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.45), lineWidth: 2)
                .frame(height: 60)
                .background(Color.white)
            if text.wrappedValue.isEmpty {
                Text(placeholder)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.28))
                    .padding(.leading, 16)
            }
            TextField("", text: text)
                .font(.system(size: 16, weight: .medium))
                .textContentType(contentType)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .textInputAutocapitalization(keyboard == .emailAddress ? .never : .words)
                .padding(.horizontal, 16)
                .frame(height: 60)
                .foregroundStyle(.black)
        }
    }
}

private struct RoomDropOTPDigitField: View {
    @Binding var otp: String
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color.white)
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.black.opacity(0.45), lineWidth: 2)
            RoomDropOTPTextFieldRepresentable(
                text: $otp,
                placeholder: "Enter code",
                isFocused: isFocused.wrappedValue,
                onFocusChange: { isFocused.wrappedValue = $0 }
            )
            .padding(.horizontal, 16)
        }
        .frame(height: 60)
    }
}

private struct RoomDropOTPTextFieldRepresentable: UIViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var isFocused: Bool
    var onFocusChange: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        context.coordinator.field = field
        field.font = .systemFont(ofSize: 22, weight: .semibold)
        field.textColor = .black
        field.textAlignment = .center
        field.placeholder = placeholder
        field.keyboardType = .numberPad
        field.textContentType = .oneTimeCode
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.addTarget(context.coordinator, action: #selector(Coordinator.textDidChange(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.parent = self
        let filtered = String(text.filter(\.isNumber).prefix(6))
        if field.text != filtered { field.text = filtered }
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: RoomDropOTPTextFieldRepresentable
        weak var field: UITextField?

        init(_ parent: RoomDropOTPTextFieldRepresentable) {
            self.parent = parent
        }

        @objc func textDidChange(_ textField: UITextField) {
            let digits = String((textField.text ?? "").filter(\.isNumber).prefix(6))
            if textField.text != digits { textField.text = digits }
            if parent.text != digits { parent.text = digits }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) { parent.onFocusChange(true) }
        func textFieldDidEndEditing(_ textField: UITextField)   { parent.onFocusChange(false) }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            if string.count > 1 { return true }
            if string.isEmpty  { return true }
            let current = textField.text ?? ""
            return string.allSatisfy(\.isNumber) && current.count < 6
        }
    }
}

private struct RoomDropInlineSpinner: View {
    @State private var animating = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.35), lineWidth: 3)
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(animating ? 360 : 0))
                .animation(.linear(duration: 1).repeatForever(autoreverses: false), value: animating)
        }
        .frame(width: 22, height: 22)
        .onAppear { animating = true }
    }
}
