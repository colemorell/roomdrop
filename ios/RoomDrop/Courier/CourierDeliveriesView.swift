import FirebaseAuth
import MapKit
import SwiftUI

private enum RunnerAvailableRunCopy {
    static let earnAmount = "$3.00"
}

private enum RunsToolbarTransition {
    static let runnerGuideCard = "runs-runner-guide-card"
    static func orderDetailCard(_ orderId: String) -> String { "runs-order-detail-\(orderId)" }
}

struct CourierDeliveriesView: View {
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var ordersStore: CourierOrdersStore

    @State private var showFirstRunOnboardingCover = false
    @State private var showRunnerGuidePush = false
    @State private var selectedBuildingFilterToken: String?
    @State private var showRunsToolbarActions = true
    @State private var profileBuildingFilterOptions: [BuildingFilterOption] = []
    @State private var selectedOrder: OrderDetailDestination?
    @State private var commitErrorMessage: String?
    @Namespace private var namespace

    private struct OrderDetailDestination: Identifiable {
        let id: String
    }

    private static let filterPersistenceKey = "CourierDeliveriesView.selectedBuildingFilterToken"

    private var accessibleBuildingTokens: Set<String> {
        Set(profileBuildingFilterOptions.map(\.id))
    }

    private var showFirstRunGuideCard: Bool {
        guard !ordersStore.isInitialLoadPending, ordersStore.listenError == nil else { return false }
        if courierCapability.isDevUser { return true }
        return !ordersStore.past.contains(where: { $0.status == "delivered" })
    }

    private struct BuildingFilterOption: Identifiable, Hashable {
        let id: String
        let title: String
    }

    private var buildingFilterOptions: [BuildingFilterOption] {
        profileBuildingFilterOptions
    }

    private var filteredAvailable: [CourierOrderRow] {
        filteredRows(ordersStore.available)
    }

    private var filteredActive: [CourierOrderRow] {
        filteredRows(ordersStore.active)
    }

    private var filteredPast: [CourierOrderRow] {
        filteredRows(ordersStore.past)
    }

    private var filteredPending: [CourierOrderRow] {
        filteredRows(ordersStore.pending)
    }

    var body: some View {
        runsNavigationStack
            .onAppear { syncRunsStoreListen() }
            .onChange(of: courierCapability.courierDocId) { _, _ in syncRunsStoreListen() }
            .onChange(of: courierCapability.showDeliveriesTab) { _, _ in syncRunsStoreListen() }
            .onAppear { Task { await loadAccessibleBuildingFilters() } }
            .onChange(of: courierCapability.courierDocId) { _, _ in Task { await loadAccessibleBuildingFilters() } }
            .onChange(of: courierCapability.showDeliveriesTab) { _, show in
                if show { Task { await loadAccessibleBuildingFilters() } } else { profileBuildingFilterOptions = [] }
            }
            .onChange(of: ordersStore.available.map(\.id)) { _, _ in sanitizeBuildingFilterSelection() }
            .onChange(of: ordersStore.active.map(\.id)) { _, _ in sanitizeBuildingFilterSelection() }
            .onAppear { selectedBuildingFilterToken = UserDefaults.standard.string(forKey: Self.filterPersistenceKey) }
            .onChange(of: selectedBuildingFilterToken) { _, token in
                if let token { UserDefaults.standard.set(token, forKey: Self.filterPersistenceKey) }
                else { UserDefaults.standard.removeObject(forKey: Self.filterPersistenceKey) }
            }
    }

    private var runsNavigationStack: some View {
        NavigationStack {
            runsScrollView
                .navigationTitle("Runs")
                .roomDropInlineLargeNavigationTitle()
                .liquidGlassNavigationBarChrome()
                .toolbar { runsToolbar }
                .navigationDestination(isPresented: $showRunnerGuidePush) {
                    RunnerFirstRunOnboardingFullScreenView()
                }
                .fullScreenCover(isPresented: $showFirstRunOnboardingCover) {
                    NavigationStack { RunnerFirstRunOnboardingFullScreenView() }
                        .navigationTransition(.zoom(sourceID: RunsToolbarTransition.runnerGuideCard, in: namespace))
                        .tint(RoomDropTheme.cta)
                }
                .fullScreenCover(item: $selectedOrder) { dest in
                    NavigationStack {
                        CourierOrderDetailView(orderId: dest.id, isModal: true)
                            .environmentObject(ordersStore)
                    }
                    .navigationTransition(.zoom(sourceID: RunsToolbarTransition.orderDetailCard(dest.id), in: namespace))
                    .tint(RoomDropTheme.cta)
                }
        }
        .tint(RoomDropTheme.cta)
    }

    private var runsScrollView: some View {
        ScrollView {
            runsStateContent
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, RoomDropTheme.screenEdgePadding)
                .padding(.vertical, 16)
                .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra)
        }
        .roomDropTabRootScrollStyle()
        .refreshable { await ordersStore.refresh() }
        .overlay(alignment: .bottom) {
            if let msg = commitErrorMessage {
                Text(msg)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.red.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.horizontal, 24)
                    .padding(.bottom, RoomDropTheme.tabBarScrollBottomExtra + 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { withAnimation { commitErrorMessage = nil } }
                    .task {
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        withAnimation { commitErrorMessage = nil }
                    }
            }
        }
        .onScrollGeometryChange(for: Bool.self, of: { $0.contentOffset.y <= 8 }) { _, atTop in
            guard showRunsToolbarActions != atTop else { return }
            withAnimation(.easeInOut(duration: 0.18)) { showRunsToolbarActions = atTop }
        }
    }

    @ToolbarContentBuilder
    private var runsToolbar: some ToolbarContent {
        if showRunsToolbarActions {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Buildings", selection: $selectedBuildingFilterToken) {
                        Text("All buildings").tag(nil as String?)
                        ForEach(buildingFilterOptions) { option in
                            Text(option.title).tag(Optional(option.id))
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .accessibilityLabel("Filter runs by building")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showRunnerGuidePush = true
                } label: {
                    Image(systemName: "book.closed")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.cta)
                }
                .accessibilityLabel("Open runner guide")
            }
        }
    }

    @ViewBuilder
    private var runsStateContent: some View {
        if let _ = ordersStore.listenError {
            VStack(alignment: .leading, spacing: 12) {
                Text("Couldn’t load runs").font(.headline)
                Text("Looks like we’re having trouble loading your runs. Check your internet connection and pull down to try again.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        } else if ordersStore.isInitialLoadPending {
            RunsListSkeleton()
        } else if filteredActive.isEmpty, filteredPast.isEmpty, filteredAvailable.isEmpty, filteredPending.isEmpty {
            runsEmptyContent
        } else {
            runsListContent
        }
    }

    @ViewBuilder
    private var runsEmptyContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            if showFirstRunGuideCard { runnerAnnouncementsSection() }
            VStack(alignment: .leading, spacing: 12) {
                Text(selectedBuildingFilterToken == nil ? "No runs yet" : "No runs for this building")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text(
                    selectedBuildingFilterToken == nil
                        ? "When you accept a run from a notification or get assigned, it shows up here."
                        : "Try another building from the filter in the top right, or clear the filter."
                )
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func runsSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.title3.weight(.semibold))
            .foregroundStyle(RoomDropTheme.primaryLabel)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 10)
    }

    @ViewBuilder
    private var runsListContent: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if showFirstRunGuideCard {
                runnerAnnouncementsSection()
                    .padding(.bottom, 16)
            }
            if !filteredAvailable.isEmpty {
                runsSectionTitle("Available")
                VStack(spacing: 12) {
                    ForEach(filteredAvailable) { row in
                        Button { selectedOrder = OrderDetailDestination(id: row.id) } label: {
                            RunnerRunHandoffHeroCard(
                                row: row,
                                kind: .available,
                                transitionSourceID: RunsToolbarTransition.orderDetailCard(row.id),
                                namespace: namespace
                            )
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if !filteredPending.isEmpty && !ordersStore.hasActiveRun {
                runsSectionTitle("Awaiting Confirmation")
                    .padding(.top, filteredAvailable.isEmpty ? 0 : 28)
                VStack(spacing: 12) {
                    ForEach(filteredPending) { row in
                        PendingCommitCard(row: row) { orderId in
                            do {
                                try await RoomDropFunctionsService.commitToPendingDrop(orderId: orderId)
                                await ordersStore.refresh()
                            } catch {
                                withAnimation {
                                    commitErrorMessage = error.localizedDescription
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if !filteredActive.isEmpty {
                runsSectionTitle("Active")
                    .padding(.top, (filteredAvailable.isEmpty && filteredPending.isEmpty) ? 0 : 28)
                VStack(spacing: 12) {
                    ForEach(filteredActive) { row in
                        Button { selectedOrder = OrderDetailDestination(id: row.id) } label: {
                            RunnerRunHandoffHeroCard(
                                row: row,
                                kind: .active,
                                transitionSourceID: RunsToolbarTransition.orderDetailCard(row.id),
                                namespace: namespace
                            )
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            if !filteredPast.isEmpty {
                runsSectionTitle("Past")
                    .padding(.top, (filteredAvailable.isEmpty && filteredPending.isEmpty && filteredActive.isEmpty) ? 0 : 28)
                VStack(spacing: 12) {
                    ForEach(filteredPast) { row in
                        Button { selectedOrder = OrderDetailDestination(id: row.id) } label: {
                            CourierOrderRowView(row: row)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .matchedTransitionSource(id: RunsToolbarTransition.orderDetailCard(row.id), in: namespace)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func runnerAnnouncementsSection() -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Announcements")
                .font(.title3.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showFirstRunOnboardingCover = true
            } label: {
                RunnerFirstRunAnnouncementCard()
            }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: RunsToolbarTransition.runnerGuideCard, in: namespace)
            .accessibilityLabel("Open runner guide")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func syncRunsStoreListen() {
        guard courierCapability.showDeliveriesTab, let uid = Auth.auth().currentUser?.uid else {
            ordersStore.stop()
            return
        }
        let key = courierCapability.courierDocId ?? uid
        ordersStore.listen(courierDocId: key)
    }

    private func filteredRows(_ rows: [CourierOrderRow]) -> [CourierOrderRow] {
        if let selected = selectedBuildingFilterToken {
            return rows.filter { buildingToken(for: $0) == selected }
        }
        guard !accessibleBuildingTokens.isEmpty else { return rows }
        return rows.filter {
            guard let token = buildingToken(for: $0) else { return false }
            return accessibleBuildingTokens.contains(token)
        }
    }

    private func buildingToken(for row: CourierOrderRow) -> String? {
        if let rawID = row.dropBuildingId?.trimmingCharacters(in: .whitespacesAndNewlines), !rawID.isEmpty {
            let campus = row.campusId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "_"
            return "id|\(campus)|\(rawID)"
        }
        if let rawLabel = row.dropBuildingLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !rawLabel.isEmpty {
            return "label|\(rawLabel.lowercased())"
        }
        return nil
    }

    private func sanitizeBuildingFilterSelection() {
        guard let selected = selectedBuildingFilterToken else { return }
        if !buildingFilterOptions.contains(where: { $0.id == selected }) {
            selectedBuildingFilterToken = nil
        }
    }

    private func loadAccessibleBuildingFilters() async {
        guard courierCapability.showDeliveriesTab else {
            await MainActor.run {
                profileBuildingFilterOptions = []
                sanitizeBuildingFilterSelection()
            }
            return
        }

        do {
            let access = try await RoomDropFunctionsService.getRunnerAccessibleBuildings()
            let campus = access.campusId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !campus.isEmpty, !access.buildings.isEmpty else {
                await MainActor.run {
                    profileBuildingFilterOptions = []
                    sanitizeBuildingFilterSelection()
                }
                return
            }
            let options = access.buildings
                .map { building in
                    BuildingFilterOption(id: "id|\(campus)|\(building.buildingId)", title: building.title)
                }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

            await MainActor.run {
                profileBuildingFilterOptions = options
                sanitizeBuildingFilterSelection()
            }
        } catch {
            await MainActor.run {
                profileBuildingFilterOptions = []
                sanitizeBuildingFilterSelection()
            }
        }
    }
}

private struct RunsListSkeleton: View {
    private let cardCorner: CGFloat = 20

    private var mapTopClip: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(
                topLeading: cardCorner,
                bottomLeading: 0,
                bottomTrailing: 0,
                topTrailing: cardCorner
            ),
            style: .continuous
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(RoomDropTheme.groupedFill)
                .frame(width: 100, height: 22)
                .padding(.bottom, 2)

            skeletonHeroCard
            skeletonHeroCard
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var skeletonHeroCard: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(RoomDropTheme.groupedFill)
                .frame(height: 252)
                .frame(maxWidth: .infinity)
                .clipShape(mapTopClip)

            VStack(alignment: .leading, spacing: 14) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 160, height: 18)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(height: 14)
                    .frame(maxWidth: .infinity)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 140, height: 12)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.22), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

private enum RunnerRunCardKind {
    case available
    case active
}

private struct RunnerRunHandoffHeroCard: View {
    let row: CourierOrderRow
    let kind: RunnerRunCardKind
    let transitionSourceID: String
    let namespace: Namespace.ID

    private let cardCorner: CGFloat = 20
    private static let mapSpan = MKCoordinateSpan(latitudeDelta: 0.0025, longitudeDelta: 0.0025)

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: RunnerRunHandoffHeroCard.mapSpan)
    )

    private var mapTopClip: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            cornerRadii: RectangleCornerRadii(
                topLeading: cardCorner,
                bottomLeading: 0,
                bottomTrailing: 0,
                topTrailing: cardCorner
            ),
            style: .continuous
        )
    }

    private var pinCoordinate: CLLocationCoordinate2D {
        coordinateForRunnerOrderRow(row)
    }

    private var pinRegion: MKCoordinateRegion {
        MKCoordinateRegion(center: pinCoordinate, span: Self.mapSpan)
    }

    private var headline: String {
        switch kind {
        case .available: return "Earn \(RunnerAvailableRunCopy.earnAmount)"
        case .active: return "Active drop"
        }
    }

    private var detailLine: String {
        if let eta = row.etaText, !eta.isEmpty { return eta }
        if let m = row.merchantName, !m.isEmpty { return m }
        if let d = row.dropBuildingLabel, !d.isEmpty { return d }
        return row.status.replacingOccurrences(of: "_", with: " ")
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $mapPosition) {
                Marker("Drop-off", coordinate: pinCoordinate)
                    .tint(RoomDropTheme.cta)
            }
            .mapStyle(.standard)
            .frame(height: 252)
            .frame(maxWidth: .infinity)
            .clipShape(mapTopClip)
            .allowsHitTesting(false)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(headline)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                    if row.customerIsVip {
                        Text("VIP")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(RoomDropTheme.cta)
                            .clipShape(Capsule())
                    }
                    if kind == .available, let bonus = row.rushBonusCents, bonus > 0 {
                        Text("RUSH +$\(String(format: "%.2f", Double(bonus) / 100))")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.orange)
                            .clipShape(Capsule())
                    }
                    Spacer(minLength: 0)
                }

                Text(detailLine)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Group {
                    switch kind {
                    case .available:
                        Text("Claim drop")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeight)
                            .glassEffect(.regular.tint(RoomDropTheme.cta), in: .capsule)
                    case .active:
                        Text("View drop")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeight)
                            .glassEffect(.regular, in: .capsule)
                    }
                }
                .matchedTransitionSource(id: transitionSourceID, in: namespace)
                .padding(.top, 4)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
        .task(id: row.id) {
            await RoomDropCampusGeoCache.shared.loadIfNeeded(campusId: row.campusId)
            mapPosition = .region(pinRegion)
        }
    }
}

private func coordinateForRunnerOrderRow(_ row: CourierOrderRow) -> CLLocationCoordinate2D {
    RoomDropResidenceMapLocations.coordinate(campusId: row.campusId, buildingKey: row.dropBuildingId ?? "")
}

private struct PendingCommitCard: View {
    let row: CourierOrderRow
    let onCommit: (String) async -> Void

    @State private var isCommitting = false

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(row.dropBuildingLabel ?? row.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .lineLimit(1)
                    if row.customerIsVip {
                        Text("VIP")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoomDropTheme.cta)
                            .clipShape(Capsule())
                    }
                }
                Text("Awaiting order text")
                    .font(.caption)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            Spacer(minLength: 0)
            Button {
                guard !isCommitting else { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                isCommitting = true
                Task {
                    await onCommit(row.id)
                    isCommitting = false
                }
            } label: {
                Group {
                    if isCommitting {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Text("Commit")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 76, height: 34)
                .background(RoomDropTheme.cta)
                .clipShape(Capsule())
            }
            .disabled(isCommitting)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.22), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

private struct CourierOrderRowView: View {
    let row: CourierOrderRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.pastRunsHeadline)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text(row.pastRunsSubtitle)
                .font(.caption)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }
}
