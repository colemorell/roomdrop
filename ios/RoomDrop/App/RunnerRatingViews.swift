import SwiftUI

private enum RunnerRatingStarPalette {
    static let fill = Color(red: 1, green: 0.78, blue: 0.08)
    static let stroke = Color(red: 0.55, green: 0.55, blue: 0.58)
}

struct RunnerInteractiveStarRow: View {
    @Binding var selected: Int
    var starSize: CGFloat = 36

    var body: some View {
        HStack(spacing: 10) {
            ForEach(1 ... 5, id: \.self) { i in
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    selected = i
                } label: {
                    Image(systemName: i <= selected ? "star.fill" : "star")
                        .font(.system(size: starSize * 0.72))
                        .foregroundStyle(i <= selected ? RunnerRatingStarPalette.fill : RunnerRatingStarPalette.stroke)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Rate \(i) out of 5")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Star rating")
    }
}

struct RunnerDisplayStarRow: View {
    var rating: Double
    var starSize: CGFloat = 22

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1 ... 5, id: \.self) { i in
                let threshold = Double(i)
                Image(systemName: rating >= threshold - 0.25 ? "star.fill" : "star")
                    .font(.system(size: starSize * 0.82))
                    .foregroundStyle(rating >= threshold - 0.25 ? RunnerRatingStarPalette.fill : RunnerRatingStarPalette.stroke)
            }
        }
    }
}

struct PostDeliveryRunnerRatingSheet: View {
    var orderId: String
    var firstName: String
    var selfieUrl: String?
    var initialStars: Int? = nil
    var onFinished: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stars = 0
    @State private var didApplyInitialStars = false
    @State private var submitting = false
    @State private var errorMessage: String?

    private var displayName: String {
        let t = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "your runner" : t
    }

    private var primaryButtonTitle: String {
        initialStars != nil ? "Save" : "Submit"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                runnerPhoto

                Text("How was your order?")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .multilineTextAlignment(.center)

                Text("Rate \(displayName)")
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .multilineTextAlignment(.center)

                RunnerInteractiveStarRow(selected: $stars, starSize: 40)
                    .padding(.top, 4)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Spacer(minLength: 0)

                Button {
                    Task { await submit() }
                } label: {
                    Group {
                        if submitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text(primaryButtonTitle)
                                .font(.body.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.glassProminent)
                .tint(submitting ? Color(uiColor: .systemGray2) : RoomDropTheme.cta)
                .disabled(stars < 1 || submitting)
            }
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: RoomDropTheme.maxFormWidth)
            .frame(maxWidth: .infinity)
            .navigationTitle("Rating")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") {
                        dismiss()
                        onFinished()
                    }
                    .disabled(submitting)
                }
            }
            .onAppear {
                guard !didApplyInitialStars, let s = initialStars, (1 ... 5).contains(s) else { return }
                didApplyInitialStars = true
                stars = s
            }
        }
    }

    private var runnerPhoto: some View {
        Group {
            if let s = selfieUrl, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Circle().fill(RoomDropTheme.groupedFill)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                    }
                }
                .frame(width: 88, height: 88)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 88, height: 88)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
            }
        }
    }

    private func submit() async {
        guard stars >= 1, stars <= 5 else { return }
        submitting = true
        errorMessage = nil
        defer { submitting = false }
        do {
            try await RoomDropFunctionsService.submitRunnerRating(orderId: orderId, stars: stars)
            await MainActor.run {
                dismiss()
                onFinished()
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
            }
        }
    }
}

struct RunnerProfileForCustomerSheet: View {
    var orderId: String

    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var profile: RoomDropFunctionsService.RunnerProfileForCustomer?
    @State private var loadError: String?

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    runnerProfileLoadingSkeleton
                        .frame(maxWidth: .infinity, alignment: .top)
                } else if let err = loadError {
                    Text(err)
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .multilineTextAlignment(.center)
                        .padding()
                } else if let p = profile {
                    content(p)
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.horizontal, RoomDropTheme.screenEdgePadding)
            .padding(.bottom, 24)
            .navigationTitle("Runner")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task {
            await load()
        }
    }

    private var runnerProfileLoadingSkeleton: some View {
        VStack(spacing: 20) {
            Circle()
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 96, height: 96)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 28)
                .frame(maxWidth: 200)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { _ in
                    Circle()
                        .fill(RoomDropTheme.groupedFill)
                        .frame(width: 20, height: 20)
                }
            }
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 16)
                .frame(maxWidth: 260)
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 16)
                .frame(maxWidth: 200)
            Spacer(minLength: 0)
        }
        .padding(.top, 8)
        .accessibilityLabel("Loading runner details")
    }

    @ViewBuilder
    private func content(_ p: RoomDropFunctionsService.RunnerProfileForCustomer) -> some View {
        let name = p.firstName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Runner" : p.firstName.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(spacing: 20) {
            runnerPhoto(url: p.selfieUrl)

            Text(name)
                .font(.title2.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)

            if !p.phoneE164.isEmpty {
                let formatted = RoomDropE164Display.format(p.phoneE164)
                if let telURL = URL(string: "tel:\(p.phoneE164)") {
                    Link(destination: telURL) {
                        Text(formatted)
                            .font(.body.weight(.medium))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                } else {
                    Text(formatted)
                        .font(.body.weight(.medium))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
            }

            VStack(spacing: 8) {
                if p.ratingCount == 0 {
                    RunnerDisplayStarRow(rating: 0)
                    Text("No rating — be the first to rate \(name)")
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .multilineTextAlignment(.center)
                } else {
                    RunnerDisplayStarRow(rating: p.averageRating)
                    Text(String(format: "%.1f average (%d)", p.averageRating, p.ratingCount))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
            }
            .padding(.top, 4)

            if let ms = p.runningSinceMs {
                let d = Date(timeIntervalSince1970: ms / 1000)
                Text("Running since \(Self.monthYearFormatter.string(from: d))")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }

            Text("\(p.completedDropsCount) drops completed")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)

            Spacer(minLength: 0)
        }
        .padding(.top, 8)
    }

    private static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    private func runnerPhoto(url: String?) -> some View {
        Group {
            if let s = url, let u = URL(string: s) {
                AsyncImage(url: u) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Circle().fill(RoomDropTheme.groupedFill)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                    }
                }
                .frame(width: 96, height: 96)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 96, height: 96)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
            }
        }
    }

    private func load() async {
        loading = true
        loadError = nil
        do {
            let p = try await RoomDropFunctionsService.getRunnerProfileForCustomer(orderId: orderId)
            await MainActor.run {
                profile = p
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
