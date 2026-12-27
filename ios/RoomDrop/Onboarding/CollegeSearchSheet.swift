import SwiftUI
import UIKit
import FirebaseFunctions

struct CollegePlaceSuggestion: Identifiable {
    let id: String
    let name: String
    let subtitle: String
}

struct CollegeSearchSheet: View {
    var onFinishOnboarding: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var suggestions: [CollegePlaceSuggestion] = []
    @State private var isSearching = false
    @State private var submitting = false
    @State private var submittedName: String?
    @State private var errorMessage: String?
    @State private var debounceTask: Task<Void, Never>?

    private let debounceSeconds = 0.35

    var body: some View {
        NavigationStack {
            Group {
                if let name = submittedName {
                    successView(name: name)
                } else {
                    searchContentView
                }
            }
            .background(RoomDropTheme.background)
            .navigationTitle("Find your college")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: query) { _, newValue in
                debounceTask?.cancel()
                let trimmed = newValue.trimmingCharacters(in: .whitespaces)
                guard trimmed.count >= 2 else {
                    suggestions = []
                    return
                }
                debounceTask = Task {
                    try? await Task.sleep(for: .seconds(debounceSeconds))
                    guard !Task.isCancelled else { return }
                    await searchColleges(query: trimmed)
                }
            }
        }
    }

    private func successView(name: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(RoomDropTheme.cta)
            Text("Got it!")
                .font(.title2.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text("We've noted your interest in \(name). We'll reach out when we launch there.")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.75))
                .padding(.horizontal, 32)

            Button {
                onFinishOnboarding?()
                dismiss()
            } label: {
                Text("Done")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchContentView: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 12)

            if let err = errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    .padding(.bottom, 6)
            }

            if isSearching {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .padding(.top, 24)
            } else if suggestions.isEmpty,
                      query.trimmingCharacters(in: .whitespaces).count >= 2,
                      errorMessage == nil {
                Text("No colleges found. Try a different name.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.5))
                    .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                    .padding(.top, 16)
            }

            List(suggestions) { suggestion in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    Task { await submit(suggestion) }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(suggestion.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                        if !suggestion.subtitle.isEmpty {
                            Text(suggestion.subtitle)
                                .font(.caption)
                                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .disabled(submitting)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            TextField("Search for your college…", text: $query)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .submitLabel(.search)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(RoomDropTheme.primaryLabel.opacity(0.08))
        )
    }

    private func searchColleges(query: String) async {
        await MainActor.run { isSearching = true; errorMessage = nil }
        do {
            let callable = Functions.functions(region: "us-central1").httpsCallable("placeAutocomplete")
            let result = try await callable.call(["query": query])
            guard let data = result.data as? [String: Any] else {
                await MainActor.run {
                    suggestions = []
                    errorMessage = Self.genericSearchFailureMessage
                }
                return
            }
            let raw = data["predictions"] as? [[String: Any]] ?? []
            let items = raw.compactMap { p -> CollegePlaceSuggestion? in
                guard let pid = p["placeId"] as? String,
                      let name = p["name"] as? String else { return nil }
                return CollegePlaceSuggestion(
                    id: pid,
                    name: name,
                    subtitle: p["subtitle"] as? String ?? ""
                )
            }
            await MainActor.run { suggestions = items }
        } catch {
            await MainActor.run {
                suggestions = []
                errorMessage = Self.userFacingSearchError(error)
            }
        }
        await MainActor.run { isSearching = false }
    }

    private static let genericSearchFailureMessage = "Something went wrong. Try again in a moment."

    private static func userFacingSearchError(_ error: Error) -> String {
        let ns = error as NSError
        guard ns.domain == FunctionsErrorDomain,
              let code = FunctionsErrorCode(rawValue: ns.code) else {
            return "Check your connection and try again."
        }
        switch code {
        case .unauthenticated:
            return "Sign in to search for your school, then try again."
        case .failedPrecondition, .invalidArgument:
            return "College search isn’t available right now. Try again later."
        case .permissionDenied:
            return "You can’t use search right now. Try signing out and back in."
        case .unavailable, .deadlineExceeded, .resourceExhausted:
            return "Search timed out. Try again."
        default:
            return "Check your connection and try again."
        }
    }

    private func submit(_ suggestion: CollegePlaceSuggestion) async {
        await MainActor.run { submitting = true; errorMessage = nil }
        defer { Task { @MainActor in submitting = false } }
        do {
            try await RequestedCampusService.submitCampusInterest(
                campusId: suggestion.id,
                campusTitle: suggestion.name
            )
            await MainActor.run { submittedName = suggestion.name }
        } catch {
            await MainActor.run { errorMessage = Self.userFacingSubmitError(error) }
        }
    }

    private static func userFacingSubmitError(_ error: Error) -> String {
        if let campusErr = error as? RequestedCampusService.CampusInterestError {
            return campusErr.errorDescription ?? "You must be signed in to continue."
        }
        return "Couldn’t save your school. Try again."
    }
}
