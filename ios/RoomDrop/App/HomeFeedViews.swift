import MapKit
import SwiftUI
import UIKit

enum DeliveryAppLinks {
    static var homeURL: URL {
        let configured = Bundle.main.object(forInfoDictionaryKey: "DeliveryAppURL") as? String
        return configured.flatMap(URL.init(string:)) ?? URL(string: "https://example.com")!
    }

    static func searchURL(query: String) -> URL {
        homeURL.appending(queryItems: [URLQueryItem(name: "query", value: query)])
    }
}

struct AroundCampusArticleSection: Hashable, Codable {
    let heading: String
    let body: String
}

struct AroundCampusItem: Identifiable, Hashable {
    let id: String
    let title: String
    let cardBody: String
    let imageUrl: String
    let articleSections: [AroundCampusArticleSection]
    let placeName: String
    let sortIndex: Int

    var orderURL: URL {
        DeliveryAppLinks.searchURL(query: placeName)
    }

    init?(documentId: String, data: [String: Any]) {
        guard
            let title = data["title"] as? String, !title.isEmpty,
            data["published"] as? Bool == true
        else { return nil }

        let rawSections = data["articleSections"] as? [[String: Any]] ?? []
        let sections = rawSections.compactMap { s -> AroundCampusArticleSection? in
            guard let body = s["body"] as? String, !body.isEmpty else { return nil }
            return AroundCampusArticleSection(
                heading: s["heading"] as? String ?? "",
                body: body
            )
        }

        self.id = documentId
        self.title = title
        self.cardBody = data["cardBody"] as? String ?? ""
        self.imageUrl = data["imageUrl"] as? String ?? ""
        self.articleSections = sections
        self.placeName = data["placeName"] as? String ?? title
        self.sortIndex = data["sortIndex"] as? Int ?? 0
    }
}

struct GuestUpsellCard: View {
    var onCreateAccount: () -> Void

    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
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
        VStack(spacing: 0) {
            Image("roomdrop-thmb")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .clipped()
                .clipShape(heroTopClip)
                .accessibilityLabel("RoomDrop")

            VStack(alignment: .leading, spacing: 12) {
                Text("Sign up to order")
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text("Add your phone to request drops delivered to your room.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCreateAccount()
                    } label: {
                        Text("Create account")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)

                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct GuestWhatIsRoomDropCard: View {
    var onLearnMore: () -> Void

    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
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
        VStack(spacing: 0) {
            Image("food-delivered")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity)
                .frame(height: heroHeight)
                .clipped()
                .clipShape(heroTopClip)
                .accessibilityLabel("Food delivered")

            VStack(alignment: .leading, spacing: 12) {
                Text("What is RoomDrop?")
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text("Order from any delivery app and a student runner brings it to your door. Tap Learn more for the steps.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onLearnMore()
                    } label: {
                        Text("Learn more")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)

                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct WelcomeFreeDropCalloutCard: View {
    private let cardCorner: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("You've got a free drop")
                .font(.headline)
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text("Claim it with the button on your drop card — we're comping your first run.")
                .font(.subheadline)
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct WelcomeFreeDropSheet: View {
    var onClaimFreeDrop: () -> Void

    @Environment(\.dismiss) private var dismiss

    private let heroHeight: CGFloat = 280

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Image("campus-runner")
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: heroHeight)
                        .clipped()
                        .accessibilityLabel("RoomDrop welcome offer")

                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Your first one's on us")
                                .font(.headline)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Text(
                                "We're covering the drop fee for your first order — no card hold for this run. You'll still order in your delivery app as usual; we match you with a student runner who brings everything to your door."
                            )
                            .font(.body)
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(
                            "When you check out in your delivery app, enter the RoomDrop phone number we give you in the gift field so we can track your delivery and connect a runner — same flow as always, just comped this time."
                        )
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                        Text(
                            "After this welcome drop, a $3.99 hold applies on future orders — we'll walk you through it when you pay with Apple Pay."
                        )
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            onClaimFreeDrop()
                        } label: {
                            Text("Claim free drop")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                        .padding(.top, 4)

                        Color.clear.frame(height: 12)
                    }
                    .roomDropMagazineArticleColumn()
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .background(RoomDropTheme.background)
            .ignoresSafeArea(edges: .top)
            .navigationTitle("Welcome offer")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(RoomDropTheme.cta)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}

enum RoomDropHandoffCardTransition {
    static let sourceId = "roomdrop-handoff-drop-card"
}

private struct RoomDropHandoffCardSourceModifier: ViewModifier {
    var namespace: Namespace.ID?
    var sourceId: String?

    func body(content: Content) -> some View {
        if let namespace, let sourceId {
            content.matchedTransitionSource(id: sourceId, in: namespace)
        } else {
            content
        }
    }
}

struct HomeDropOffSection: View {
    var activeDrop: ActiveHomeDrop?
    var buildingKey: String?
    var selectedAddress: RoomDropSavedAddress?
    var onOpenDeliveryAddress: () -> Void
    var onRequestDrop: () -> Void
    var onResumeActiveDrop: () -> Void
    var isPaymentProcessing: Bool = false
    var runnersAvailable: Bool = true
    var dropRequestsPaused: Bool = false
    var courierHasActiveRun: Bool = false
    var primaryRequestDropTitle: String = "Request a drop"
    var handoffTransitionNamespace: Namespace.ID? = nil
    var handoffTransitionSourceId: String? = nil

    private let cardCorner: CGFloat = 20

    private var requestDropTint: Color {
        if dropRequestsPaused || !runnersAvailable || courierHasActiveRun { return Color.secondary }
        return RoomDropTheme.cta
    }

    private var pinRegion: MKCoordinateRegion {
        Self.makePinRegion(buildingKey: buildingKey, selectedAddress: selectedAddress)
    }

    private static func makePinRegion(buildingKey: String?, selectedAddress: RoomDropSavedAddress?) -> MKCoordinateRegion {
        if let addr = selectedAddress {
            return RoomDropResidenceMapLocations.homeCardRegion(campusId: addr.campusId, buildingKey: addr.buildingKey)
        }
        if let buildingKey {
            return RoomDropResidenceMapLocations.homeCardRegion(campusId: nil, buildingKey: buildingKey)
        }
        return MKCoordinateRegion(
            center: RoomDropResidenceMapLocations.defaultCampusCenter,
            span: RoomDropResidenceMapLocations.homeCardMapSpan
        )
    }

    private var pinCoordinate: CLLocationCoordinate2D {
        if let addr = selectedAddress {
            return RoomDropResidenceMapLocations.coordinate(campusId: addr.campusId, buildingKey: addr.buildingKey)
        }
        if let buildingKey {
            return RoomDropResidenceMapLocations.coordinate(campusId: nil, buildingKey: buildingKey)
        }
        return RoomDropResidenceMapLocations.defaultCampusCenter
    }

    @ObservedObject private var campusGeoCache: RoomDropCampusGeoCache
    @State private var mapPosition: MapCameraPosition
    @State private var showNoRunnersSheet: Bool

    init(
        activeDrop: ActiveHomeDrop? = nil,
        buildingKey: String?,
        selectedAddress: RoomDropSavedAddress?,
        onOpenDeliveryAddress: @escaping () -> Void,
        onRequestDrop: @escaping () -> Void,
        onResumeActiveDrop: @escaping () -> Void,
        isPaymentProcessing: Bool = false,
        runnersAvailable: Bool = true,
        dropRequestsPaused: Bool = false,
        courierHasActiveRun: Bool = false,
        primaryRequestDropTitle: String = "Request a drop",
        handoffTransitionNamespace: Namespace.ID? = nil,
        handoffTransitionSourceId: String? = nil
    ) {
        self.activeDrop = activeDrop
        self.buildingKey = buildingKey
        self.selectedAddress = selectedAddress
        self.onOpenDeliveryAddress = onOpenDeliveryAddress
        self.onRequestDrop = onRequestDrop
        self.onResumeActiveDrop = onResumeActiveDrop
        self.isPaymentProcessing = isPaymentProcessing
        self.runnersAvailable = runnersAvailable
        self.dropRequestsPaused = dropRequestsPaused
        self.courierHasActiveRun = courierHasActiveRun
        self.primaryRequestDropTitle = primaryRequestDropTitle
        self.handoffTransitionNamespace = handoffTransitionNamespace
        self.handoffTransitionSourceId = handoffTransitionSourceId
        _campusGeoCache = ObservedObject(wrappedValue: RoomDropCampusGeoCache.shared)
        _mapPosition = State(initialValue: .region(Self.makePinRegion(buildingKey: buildingKey, selectedAddress: selectedAddress)))
        _showNoRunnersSheet = State(initialValue: false)
    }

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
        VStack(spacing: 0) {
            Map(position: $mapPosition) {
                Marker("Drop-off", coordinate: pinCoordinate)
                    .tint(RoomDropTheme.cta)
            }
            .mapStyle(.standard)
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .clipShape(mapTopClip)
            .allowsHitTesting(true)

            VStack(alignment: .leading, spacing: 14) {
                if activeDrop == nil {
                    if let addr = selectedAddress {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(addr.buildingDisplayName)
                                    .font(.headline)
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                                Text("—")
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                                Text(addr.room)
                                    .font(.headline)
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                            }
                            Button(action: onOpenDeliveryAddress) {
                                Text("Change address")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.cta)
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Add a delivery address to request drops.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button(action: onOpenDeliveryAddress) {
                                Text("Add address")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(RoomDropTheme.cta)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let drop = activeDrop {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Drop in progress")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Text(Self.activeDropSubtitle(drop))
                            .font(.subheadline)
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if drop.tipWindowOpen {
                            TipWindowCard(
                                orderId: drop.orderId,
                                runnerFirstName: drop.runnerFirstName
                            )
                        }

                        Button(action: onResumeActiveDrop) {
                            Text("View Drop")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                        .padding(.top, 4)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            if isPaymentProcessing { return }
                            if courierHasActiveRun {
                                onRequestDrop()
                                return
                            }
                            if dropRequestsPaused {
                                onRequestDrop()
                            } else if !runnersAvailable {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                showNoRunnersSheet = true
                            } else {
                                onRequestDrop()
                            }
                        } label: {
                            Group {
                                if isPaymentProcessing {
                                    RoomDropSplashSpinner(palette: .onCTA, diameter: 28)
                                } else {
                                    Text(primaryRequestDropTitle)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(requestDropTint)
                        .disabled(isPaymentProcessing)
                    }
                }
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
        .modifier(RoomDropHandoffCardSourceModifier(namespace: handoffTransitionNamespace, sourceId: handoffTransitionSourceId))
        .onAppear { mapPosition = .region(pinRegion) }
        .onChange(of: buildingKey) { _, _ in
            mapPosition = .region(pinRegion)
        }
        .onChange(of: selectedAddress?.id) { _, _ in
            mapPosition = .region(pinRegion)
        }
        .onChange(of: campusGeoCache.updateCount) { _, _ in
            mapPosition = .region(pinRegion)
        }
        .sheet(isPresented: $showNoRunnersSheet) {
            NoRunnersAvailableSheet()
        }
    }

    private static func activeDropSubtitle(_ drop: ActiveHomeDrop) -> String {
        if let eta = drop.etaText, !eta.isEmpty { return eta }
        if let m = drop.merchantName, !m.isEmpty { return m }
        if let d = drop.dropBuildingLabel, !d.isEmpty { return d }
        return drop.status.replacingOccurrences(of: "_", with: " ")
    }
}

struct HomeRateRunnerBannerCard: View {
    var firstName: String
    var selfieUrl: String?
    var transitionNamespace: Namespace.ID
    var transitionSourceId: String
    var onRate: () -> Void

    private let cardCorner: CGFloat = 20

    private var displayFirst: String {
        let t = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Your runner" : t
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            runnerAvatar
            VStack(alignment: .leading, spacing: 6) {
                Text("Rate your runner")
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Text(displayFirst)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
            }
            Spacer(minLength: 8)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onRate()
            } label: {
                Text("Rate")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
            }
            .buttonStyle(.glassProminent)
            .tint(RoomDropTheme.cta)
            .matchedTransitionSource(id: transitionSourceId, in: transitionNamespace)
            .accessibilityLabel("Rate \(displayFirst)")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .clipShape(RoundedRectangle(cornerRadius: cardCorner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }

    private var runnerAvatar: some View {
        Group {
            if let s = selfieUrl, let url = URL(string: s) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        Circle()
                            .fill(RoomDropTheme.groupedFill)
                            .overlay {
                                Image(systemName: "person.fill")
                                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                            }
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(RoomDropTheme.groupedFill)
                    .frame(width: 56, height: 56)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    }
            }
        }
        .accessibilityHidden(true)
    }
}

struct WhatsNewArticleSection: Hashable, Codable {
    let heading: String
    let body: String
}

struct WhatsNewOption: Identifiable, Hashable, Codable {
    let id: String
    let title: String
    let cardBody: String
    let imageUrl: String
    let articleSections: [WhatsNewArticleSection]
    let ctaLabel: String?
    let ctaUrl: String?
    let sortIndex: Int

    init?(documentId: String, data: [String: Any]) {
        guard
            let title = data["title"] as? String,
            let cardBody = data["cardBody"] as? String,
            let imageUrl = data["imageUrl"] as? String,
            data["published"] as? Bool == true
        else { return nil }
        let rawSections = data["articleSections"] as? [[String: Any]] ?? []
        let sections = rawSections.compactMap { s -> WhatsNewArticleSection? in
            guard let body = s["body"] as? String, !body.isEmpty else { return nil }
            return WhatsNewArticleSection(
                heading: s["heading"] as? String ?? "",
                body: body
            )
        }
        guard !sections.isEmpty else { return nil }
        self.id = documentId
        self.title = title
        self.cardBody = cardBody
        self.imageUrl = imageUrl
        self.articleSections = sections
        self.ctaLabel = data["ctaLabel"] as? String
        self.ctaUrl = data["ctaUrl"] as? String
        self.sortIndex = data["sortIndex"] as? Int ?? 0
    }
}

struct WhatsNewArticleView: View {
    let item: WhatsNewOption
    @Environment(\.openURL) private var openURL

    private let heroHeight: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                WhatsNewHeroImage(url: item.imageUrl, height: heroHeight)

                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(item.articleSections.enumerated()), id: \.offset) { _, section in
                        VStack(alignment: .leading, spacing: 8) {
                            if !section.heading.isEmpty {
                                Text(section.heading)
                                    .font(.headline)
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                            }
                            Text(section.body)
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let label = item.ctaLabel, !label.isEmpty,
                       let urlString = item.ctaUrl, let url = URL(string: urlString) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            openURL(url)
                        } label: {
                            Text(label)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                        .padding(.top, 8)
                    }

                    Color.clear.frame(height: 12)
                }
                .roomDropMagazineArticleColumn()
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.visible)
        .background(RoomDropTheme.background)
        .ignoresSafeArea(edges: .top)
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .toolbarBackground(.hidden, for: .navigationBar)
        .tint(RoomDropTheme.cta)
    }
}

struct FirstDropRequestEducationSheet: View {
    var onAgreeContinue: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("How RoomDrop works")
                            .font(.headline)
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                        Text(
                            "A $3.99 hold will appear on your card when you place your order. If you tip your runner after delivery, we'll charge the tip separately — so your card is never held for more than you've agreed to pay."
                        )
                        .font(.body)
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(
                        "If something goes wrong and we can't get your order to you, you may need to pick it up yourself. That's rare, but the $3.99 hold makes sure everyone's covered either way."
                    )
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(
                        "When you check out in your delivery app, enter the RoomDrop phone number we give you into the Send as gift field. We get your delivery updates, match you with a student runner, and they bring it straight to your door."
                    )
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                    Text(
                        "Track your order in the app, and we'll reach out if anything comes up. Welcome to RoomDrop."
                    )
                    .font(.body)
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                    Text("By tapping Continue, you agree to [RoomDrop's Terms of Service](https://roomdrop.example.com/legal/terms-of-service).")
                        .font(.footnote)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .tint(RoomDropTheme.cta)

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        onAgreeContinue()
                    } label: {
                        Text("I understand — continue")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .padding(.top, 4)
                }
                .roomDropMagazineArticleColumn()
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .background(RoomDropTheme.background)
            .navigationTitle("Request a drop")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(RoomDropTheme.cta)
        }
    }
}

struct NoRunnersAvailableSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let heroHeight: CGFloat = 280
    private static let shareURL = URL(string: "https://roomdrop.example.com")!

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Image("100-points")
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: heroHeight)
                        .clipped()
                        .accessibilityLabel("Not available for your building yet")

                    VStack(alignment: .leading, spacing: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("We can't match a runner yet")
                                .font(.headline)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Text("RoomDrop works when another student who lives in your building is online to claim deliveries. If nobody's available, the button stays off until coverage improves.")
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("What you can do")
                                .font(.headline)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            Text("Check back later—runners hop on throughout the day. You can also change your delivery address if you were trying a building we don't staff yet.")
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Text("We need more runners who actually live in your building so they can meet you quickly. Share RoomDrop with people you think would want to make some quick cash—every new runner helps your building stay covered.")
                            .font(.body)
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)

                        ShareLink(
                            item: Self.shareURL,
                            subject: Text("RoomDrop"),
                            message: Text("Earn money and become a runner on RoomDrop.")
                        ) {
                            Text("Share app")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                        .padding(.top, 4)

                        Color.clear.frame(height: 12)
                    }
                    .roomDropMagazineArticleColumn()
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.visible)
            .background(RoomDropTheme.background)
            .ignoresSafeArea(edges: .top)
            .navigationTitle("Request a drop")
            .navigationBarTitleDisplayMode(.inline)
            .liquidGlassNavigationBarChrome()
            .toolbarBackground(.hidden, for: .navigationBar)
            .tint(RoomDropTheme.cta)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("", systemImage: "xmark") {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .accessibilityLabel("Close")
                }
            }
        }
    }
}

private struct WhatsNewHeroImage: View {
    let url: String
    let height: CGFloat

    @State private var displayImage: UIImage?
    @State private var loadFailed = false
    @State private var revealOpacity: Double = 0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoomDropTheme.groupedFill
                if let ui = displayImage {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: height, alignment: .center)
                        .opacity(revealOpacity)
                } else if loadFailed {
                    Image(systemName: "photo")
                        .font(.title2)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                }
            }
            .frame(width: geo.size.width, height: height)
            .clipped()
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .task(id: url) {
            await loadAndReveal()
        }
    }

    private func loadAndReveal() async {
        await MainActor.run {
            displayImage = nil
            loadFailed = false
            revealOpacity = 0
        }
        guard let img = await RoomDropRemoteImageCache.shared.uiImage(forRemoteURLString: url) else {
            await MainActor.run { loadFailed = true }
            return
        }
        await MainActor.run {
            displayImage = img
            withAnimation(.easeIn(duration: 0.38)) {
                revealOpacity = 1
            }
        }
    }
}

struct WhatsNewCard: View {
    let item: WhatsNewOption
    var onLearnMore: () -> Void

    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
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
        VStack(spacing: 0) {
            WhatsNewHeroImage(url: item.imageUrl, height: heroHeight)
                .clipShape(heroTopClip)

            VStack(alignment: .leading, spacing: 12) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text(item.cardBody)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onLearnMore()
                    } label: {
                        Text("Learn more")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)

                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct AroundCampusArticleView: View {
    let item: AroundCampusItem

    @Environment(\.openURL) private var openURL

    private let heroHeight: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                WhatsNewHeroImage(url: item.imageUrl, height: heroHeight)

                VStack(alignment: .leading, spacing: 20) {
                    Text("Campus picks")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)

                    ForEach(Array(item.articleSections.enumerated()), id: \.offset) { _, section in
                        VStack(alignment: .leading, spacing: 8) {
                            if !section.heading.isEmpty {
                                Text(section.heading)
                                    .font(.headline)
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                            }
                            Text(section.body)
                                .font(.body)
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        openURL(item.orderURL)
                    } label: {
                        Text("Open delivery app")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)
                    .padding(.top, 8)
                    .accessibilityHint("Opens your delivery app with search filled in for this spot.")

                    Color.clear.frame(height: 12)
                }
                .roomDropMagazineArticleColumn()
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.visible)
        .background(RoomDropTheme.background)
        .ignoresSafeArea(edges: .top)
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .liquidGlassNavigationBarChrome()
        .toolbarBackground(.hidden, for: .navigationBar)
        .tint(RoomDropTheme.cta)
    }
}

struct RunnerPayoutReminderHomeCard: View {
    @EnvironmentObject private var courierCapability: CourierCapability
    @EnvironmentObject private var connect: RunnerConnectStatusStore

    private let cardCorner: CGFloat = 16

    @State private var opening = false
    @State private var openError: String?
    @State private var safariPresentation: RunnerPayoutReminderPresentedURL?
    @State private var showNativeOnboarding = false

    var body: some View {
        Group {
            if connect.shouldShowPayoutSetupReminder(courierCapability: courierCapability) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(homePayoutReminderTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(RoomDropTheme.primaryLabel)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(subtitleText)
                        .font(.subheadline)
                        .foregroundStyle(RoomDropTheme.secondaryLabel75)
                        .fixedSize(horizontal: false, vertical: true)

                    if let openError {
                        Text(openError)
                            .font(.caption)
                            .foregroundStyle(.red.opacity(0.9))
                    }

                    if showsPrimaryButton {
                        Button {
                            performPrimaryAction()
                        } label: {
                            HStack(spacing: 8) {
                                if opening { RoomDropSplashSpinner(palette: .onCTA, diameter: 22) }
                                Text(primaryButtonTitle)
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(RoomDropTheme.cta)
                        .disabled(opening)
                    }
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
        }
        .sheet(item: $safariPresentation) { item in
            RoomDropConnectSafariView(url: item.url)
        }
        .navigationDestination(isPresented: $showNativeOnboarding) {
            RunnerConnectOnboardingFlowView(onComplete: {
                showNativeOnboarding = false
            })
        }
    }

    private var homePayoutReminderTitle: String {
        if connect.usesNativePayoutOnboarding,
           connect.stripeConnectAccountId != nil,
           connect.connectDraftTosDone,
           !connect.stripePayoutsEnabled {
            return "Payout verification"
        }
        if connect.usesNativePayoutOnboarding,
           connect.stripeConnectAccountId != nil,
           !connect.connectDraftTosDone {
            return "Finish payout setup"
        }
        return "Add your payout method"
    }

    private var showsPrimaryButton: Bool {
        guard connect.usesNativePayoutOnboarding else { return true }
        if let acct = connect.stripeConnectAccountId, !acct.isEmpty,
           connect.connectDraftTosDone,
           !connect.stripeRequirementsPastDue {
            return false
        }
        return true
    }

    private var subtitleText: String {
        if connect.usesNativePayoutOnboarding,
           connect.stripeConnectAccountId != nil,
           connect.connectDraftTosDone,
           !connect.stripeRequirementsPastDue {
            return "Stripe is verifying your payout account — we'll notify you when it's ready."
        }
        if connect.usesNativePayoutOnboarding,
           connect.stripeConnectAccountId != nil,
           !connect.connectDraftTosDone {
            return "Finish payout setup on Runs or tap below to continue."
        }
        return "Run and earn first — finish payout setup on Runs when you're ready to receive money in your bank."
    }

    private var primaryButtonTitle: String {
        if connect.usesNativePayoutOnboarding {
            if connect.stripeRequirementsPastDue { return "Update payout details" }
            if connect.stripeConnectAccountId != nil, !connect.connectDraftTosDone {
                return "Continue payout setup"
            }
            return "Add payout method"
        }
        if connect.stripePayoutsEnabled && connect.stripeConnectAccountId != nil {
            return "View payout dashboard"
        }
        if connect.stripeConnectAccountId != nil {
            return "Add bank account"
        }
        return "Add payout method"
    }

    private func performPrimaryAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if connect.usesNativePayoutOnboarding {
            RoomDropConnectDiagnostics.logPresentingNativeOnboarding(reason: "RunnerPayoutReminderHomeCard")
            showNativeOnboarding = true
            return
        }
        RoomDropConnectDiagnostics.logExpressHostedButtonTapped(buttonTitle: primaryButtonTitle)
        Task { await openExpressAction() }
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
            await MainActor.run { safariPresentation = RunnerPayoutReminderPresentedURL(url: url) }
        } catch {
            await MainActor.run { openError = error.localizedDescription }
        }
    }
}

private struct RunnerPayoutReminderPresentedURL: Identifiable {
    let id = UUID()
    let url: URL
}

struct AroundCampusCard: View {
    let item: AroundCampusItem
    var onLearnMore: () -> Void

    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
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
        VStack(spacing: 0) {
            WhatsNewHeroImage(url: item.imageUrl, height: heroHeight)
                .clipShape(heroTopClip)

            VStack(alignment: .leading, spacing: 12) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text(item.cardBody)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onLearnMore()
                    } label: {
                        Text("Learn more")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(RoomDropTheme.cta)

                    Spacer(minLength: 0)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
    }
}

struct AroundCampusCardCompact: View {
    let item: AroundCampusItem
    var onLearnMore: () -> Void

    private let cardCorner: CGFloat = 20
    private let heroHeight: CGFloat = 148

    private var heroTopClip: UnevenRoundedRectangle {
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
        VStack(spacing: 0) {
            WhatsNewHeroImage(url: item.imageUrl, height: heroHeight)
                .clipShape(heroTopClip)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 12) {
                Text(item.title)
                    .font(.headline)
                    .foregroundStyle(RoomDropTheme.primaryLabel)

                Text(item.cardBody)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onLearnMore()
                } label: {
                    Text("Learn more")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: RoomDropTheme.ctaCapsuleHeightCompact)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(RoomDropTheme.cardStrokeLineWidth)
        .background(RoomDropTheme.background)
        .overlay {
            RoundedRectangle(cornerRadius: cardCorner, style: .continuous)
                .strokeBorder(RoomDropTheme.primaryLabel.opacity(0.5), lineWidth: RoomDropTheme.cardStrokeLineWidth)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title). \(item.cardBody)")
        .accessibilityHint("Opens article. Double tap Learn more.")
    }
}

struct AroundCampusHandoffCarouselTile: View {
    let item: AroundCampusItem
    var onTap: () -> Void

    private let corner: CGFloat = 14
    private let width: CGFloat = 148
    private let height: CGFloat = 212

    private var subtitleLine: String {
        let parts = item.cardBody.split { $0.isWhitespace || $0.isNewline }.map(String.init)
        guard !parts.isEmpty else { return "" }
        return parts.prefix(3).joined(separator: " ")
    }

    @State private var displayImage: UIImage?
    @State private var revealOpacity: Double = 0

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onTap()
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoomDropTheme.groupedFill

                if let ui = displayImage {
                    Image(uiImage: ui)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .clipped()
                        .opacity(revealOpacity)
                        .allowsHitTesting(false)
                }

                LinearGradient(
                    colors: [Color.white.opacity(0), Color.white],
                    startPoint: UnitPoint(x: 0.5, y: 0.32),
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.black)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if !subtitleLine.isEmpty {
                        Text(subtitleLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.black.opacity(0.82))
                            .lineLimit(1)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
            }
            .frame(width: width, height: height)
            .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.12), lineWidth: 1)
                    .allowsHitTesting(false)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 6, x: 0, y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title). \(item.cardBody)")
        .task(id: item.imageUrl) {
            guard let img = await RoomDropRemoteImageCache.shared.uiImage(forRemoteURLString: item.imageUrl) else { return }
            await MainActor.run {
                displayImage = img
                withAnimation(.easeIn(duration: 0.3)) { revealOpacity = 1 }
            }
        }
    }
}
