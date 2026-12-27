import SwiftUI
import UIKit

struct RunnerAccountView: View {
    var isFormerRunner: Bool = false

    @Environment(\.dismiss) private var dismiss

    @State private var profile: RoomDropFunctionsService.RunnerProfileForCustomer?
    @State private var loading = true
    @State private var loadError: String?
    @State private var showSelfieCapture = false
    @State private var uploadingSelfie = false
    @State private var selfieError: String?
    @State private var showResignConfirm = false
    @State private var resignBusy = false
    @State private var resignError: String?
    @State private var goReapply = false
    @State private var applicationRecord: RunnerApplicationRecord?
    @State private var whereYouRunCampusTitle = "—"
    @State private var whereYouRunBuildingTitle = "—"
    @State private var showCampusBuildingSheet = false

    private let mainCardCornerRadius: CGFloat = 16

    private static let monthYearFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if loading {
                    RunnerAccountSkeleton()
                } else if let err = loadError {
                    Text(err)
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    if isFormerRunner {
                        formerRunnerBanner
                    }
                    runnerHeroCard
                    runnerStatsBlock
                    if !isFormerRunner { whereYouRunCard }
                    RunnerConnectEarningsCard()
                    RunnerConnectPayoutCard()
                    if isFormerRunner {
                        reapplyBlock
                    } else {
                        resignBlock
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 66)
        }
        .scrollContentBackground(.hidden)
        .background(RoomDropTheme.background)
        .navigationTitle(isFormerRunner ? "Previous runner account" : "Runner account")
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .navigationDestination(isPresented: $goReapply) {
            RunnerApplicationFlowView(startFromSelfieStep: true)
        }
        .task {
            await loadProfile()
        }
        .sheet(isPresented: $showCampusBuildingSheet) {
            RunnerCampusBuildingSheetView(
                initialCampusId: profile?.campusId,
                initialBuildingId: profile?.heldKeyBuildingIds.first ?? applicationRecord?.residenceKey,
                onSaved: {
                    Task { await loadProfile() }
                }
            )
        }
        .fullScreenCover(isPresented: $showSelfieCapture) {
            NavigationStack {
                RunnerSelfieScanCaptureView(
                    onPhoto: { captured in
                        Task {
                            await uploadSelfie(captured)
                        }
                    },
                    onDismiss: {
                        showSelfieCapture = false
                    }
                )
            }
        }
        .alert("Couldn’t update photo", isPresented: Binding(
            get: { selfieError != nil },
            set: { if !$0 { selfieError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(selfieError ?? "")
        }
        .alert("Stop being a runner?", isPresented: $showResignConfirm) {
            Button("Cancel", role: .cancel) {}
            Button("Stop", role: .destructive) {
                Task { await resign() }
            }
        } message: {
            Text("You won’t receive new runs. You can apply again later from Account.")
        }
        .alert("Couldn’t update status", isPresented: Binding(
            get: { resignError != nil },
            set: { if !$0 { resignError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resignError ?? "")
        }
    }

    private var runnerHeroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        showSelfieCapture = true
                    } label: {
                        ZStack {
                            runnerSelfieView
                            Circle()
                                .fill(Color.black.opacity(0.35))
                            if uploadingSelfie {
                                RoomDropSplashSpinner(palette: .onCTA, diameter: 24)
                            } else {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 88, height: 88)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(uploadingSelfie)
                    .accessibilityLabel("Update runner photo with camera")

                    Text(displayFirstName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)

                    runningSinceCaption
                }
                Spacer(minLength: 0)
                Image("BrandLogoRed")
                    .resizable()
                    .renderingMode(.template)
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .foregroundStyle(RoomDropTheme.cta)
                    .accessibilityLabel("RoomDrop")
            }
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    @ViewBuilder
    private var runnerSelfieView: some View {
        if let s = profile?.selfieUrl, let url = URL(string: s) {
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
        } else {
            Circle()
                .fill(RoomDropTheme.groupedFill)
                .overlay {
                    Image(systemName: "person.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }
        }
    }

    private var displayFirstName: String {
        let t = (profile?.firstName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Runner" : t
    }

    @ViewBuilder
    private var runningSinceCaption: some View {
        if let ms = profile?.runningSinceMs {
            let d = Date(timeIntervalSince1970: ms / 1000)
            Text("Running since \(Self.monthYearFormatter.string(from: d))")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
        }
    }

    private var whereYouRunCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Where you run")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            VStack(alignment: .leading, spacing: 4) {
                Text(whereYouRunCampusTitle)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Text(whereYouRunBuildingTitle)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showCampusBuildingSheet = true
            } label: {
                Text("Change university & building")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.glass)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var runnerStatsBlock: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your rating")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                if (profile?.ratingCount ?? 0) == 0 {
                    RunnerDisplayStarRow(rating: 0)
                    Text("No ratings yet")
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                } else {
                    RunnerDisplayStarRow(rating: profile?.averageRating ?? 0)
                    Text(String(format: "%.1f average (%d ratings)", profile?.averageRating ?? 0, profile?.ratingCount ?? 0))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                }
            }

            if let drops = profile?.completedDropsCount {
                Text("\(drops) drops completed")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var formerRunnerBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            Text("You're no longer an active runner. Your earnings and payout history are below.")
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var reapplyBlock: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            goReapply = true
        } label: {
            HStack {
                Text("Reapply to be a runner")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.cta)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: mainCardCornerRadius, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var resignBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                showResignConfirm = true
            } label: {
                HStack {
                    if resignBusy {
                        RoomDropSplashSpinner(diameter: 22)
                    } else {
                        Text("Stop being a runner")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(RoomDropTheme.cta)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(resignBusy)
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

    private func loadProfile() async {
        loading = true
        loadError = nil
        do {
            let p = try await RoomDropFunctionsService.getRunnerOwnProfile()
            let appRec = try? await RunnerApplicationService.fetchApplication()
            await MainActor.run {
                profile = p
                applicationRecord = appRec
                loading = false
            }
            await refreshWhereYouRunTitles()
        } catch {
            await MainActor.run {
                loadError = RoomDropFriendlyError.alertMessage(for: error)
                loading = false
            }
        }
    }

    private func refreshWhereYouRunTitles() async {
        guard let profile else {
            await MainActor.run {
                whereYouRunCampusTitle = "—"
                whereYouRunBuildingTitle = "—"
            }
            return
        }
        var campusTitle = "—"
        var buildingTitle = applicationRecord?.residenceDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if let cid = profile.campusId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
            if let campuses = try? await RoomDropCampusCatalog.fetchLiveCampuses(),
               let c = campuses.first(where: { $0.id == cid }) {
                campusTitle = c.name
            } else {
                campusTitle = cid
            }
            let bid = profile.heldKeyBuildingIds.first
                ?? applicationRecord?.residenceKey?.trimmingCharacters(in: .whitespacesAndNewlines)
            if buildingTitle.isEmpty, let bid, !bid.isEmpty,
               let buildings = try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid),
               let b = buildings.first(where: { $0.id == bid }) {
                buildingTitle = b.title
            }
        }

        if buildingTitle.isEmpty { buildingTitle = "—" }

        await MainActor.run {
            whereYouRunCampusTitle = campusTitle
            whereYouRunBuildingTitle = buildingTitle
        }
    }

    private func uploadSelfie(_ image: UIImage) async {
        uploadingSelfie = true
        selfieError = nil
        defer { uploadingSelfie = false }
        do {
            let url = try await RunnerApplicationService.uploadSelfiePhoto(image)
            try await RunnerApplicationService.saveDraft(status: .approved, selfieImageUrl: url)
            let p = try await RoomDropFunctionsService.getRunnerOwnProfile()
            await MainActor.run { profile = p }
        } catch {
            await MainActor.run { selfieError = error.localizedDescription }
        }
    }

    private func resign() async {
        resignBusy = true
        resignError = nil
        defer { resignBusy = false }
        do {
            try await RoomDropFunctionsService.resignAsRunner()
            await MainActor.run { dismiss() }
        } catch {
            await MainActor.run { resignError = error.localizedDescription }
        }
    }
}

private struct RunnerAccountSkeleton: View {
    private let cardCorner: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            heroPlaceholder
            statsPlaceholder
            whereYouRunPlaceholder
            earningsPlaceholder
            payoutPlaceholder
            resignPlaceholder
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroPlaceholder: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 88, height: 88)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 168, height: 26)
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 128, height: 14)
            }
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 72, height: 72)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var whereYouRunPlaceholder: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 100, height: 16)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 200, height: 20)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 160, height: 16)
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 48)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var statsPlaceholder: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 88, height: 16)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 120, height: 22)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 200, height: 18)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 140, height: 16)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var earningsPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 88, height: 16)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 200, height: 40)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 160, height: 16)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 140, height: 22)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 120, height: 14)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var payoutPlaceholder: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 72, height: 16)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 132, height: 38)
        }
        .padding(RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }

    private var resignPlaceholder: some View {
        VStack(alignment: .leading, spacing: 0) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 22)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, RoomDropTheme.cardInnerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        )
    }
}
