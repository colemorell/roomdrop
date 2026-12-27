// Adapted from Balaji Venkatesh's CustomGlassTabBar sample.

import SwiftUI

private struct RoomDropCustomTabBar<TabItemView: View>: UIViewRepresentable {
    var size: CGSize
    var activeTint: Color = .primary
    var inActiveTint: Color = .primary.opacity(0.45)
    var barTint: Color = .gray.opacity(0.2)
    var tabs: [RoomDropTab]
    @Binding var activeTab: RoomDropTab
    @ViewBuilder var tabItemView: (RoomDropTab) -> TabItemView

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UISegmentedControl {
        let items = tabs.map(\.glassBarTitle)
        let control = UISegmentedControl(items: items)
        control.selectedSegmentIndex = selectedIndex

        for (index, tab) in tabs.enumerated() {
            let renderer = ImageRenderer(content: tabItemView(tab))
            renderer.scale = 2
            if let image = renderer.uiImage {
                control.setImage(image, forSegmentAt: index)
            }
        }

        DispatchQueue.main.async {
            for subview in control.subviews {
                if subview is UIImageView && subview != control.subviews.last {
                    subview.alpha = 0
                }
            }
        }

        control.selectedSegmentTintColor = UIColor(barTint)
        control.setTitleTextAttributes([.foregroundColor: UIColor(activeTint)], for: .selected)
        control.setTitleTextAttributes([.foregroundColor: UIColor(inActiveTint)], for: .normal)

        control.addTarget(context.coordinator, action: #selector(Coordinator.tabSelected(_:)), for: .valueChanged)
        return control
    }

    func updateUIView(_ uiView: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        let idx = selectedIndex
        guard idx >= 0, idx < uiView.numberOfSegments else { return }
        if uiView.selectedSegmentIndex != idx {
            uiView.selectedSegmentIndex = idx
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        size
    }

    private var selectedIndex: Int {
        let i = tabs.firstIndex(of: activeTab) ?? 0
        return min(max(i, 0), max(0, tabs.count - 1))
    }

    final class Coordinator: NSObject {
        var parent: RoomDropCustomTabBar
        init(parent: RoomDropCustomTabBar) {
            self.parent = parent
        }

        @objc func tabSelected(_ control: UISegmentedControl) {
            let i = control.selectedSegmentIndex
            guard i >= 0, i < parent.tabs.count else { return }
            parent.activeTab = parent.tabs[i]
        }
    }
}

extension RoomDropTab {
    fileprivate var glassBarTitle: String {
        switch self {
        case .home: return "Home"
        case .deliveries: return "Runs"
        case .orders: return "Drops"
        case .account: return "Account"
        }
    }

    fileprivate var glassBarSymbol: String {
        switch self {
        case .home: return "house"
        case .deliveries: return "figure.run"
        case .orders: return "takeoutbag.and.cup.and.straw"
        case .account: return "person.crop.circle"
        }
    }
}

private extension View {
    @ViewBuilder
    func blurFade(_ status: Bool) -> some View {
        compositingGroup()
            .blur(radius: status ? 0 : 10)
            .opacity(status ? 1 : 0)
    }
}

struct RoomDropGlassTabStrip: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @Binding var selectedTab: RoomDropTab
    var visibleTabs: [RoomDropTab]
    var showQuickAction: Bool
    var isViewDropQuickAction: Bool
    var dropRequestsPaused: Bool = false
    var requestQuickActionDisabled: Bool = false
    var showRunsPayoutBadge: Bool = false
    var showRunsNewDropBadge: Bool = false
    var showRunsUnreadChatBadge: Bool = false
    var onQuickAction: () -> Void

    private var glassTabStripMaxRowWidth: CGFloat? {
        horizontalSizeClass == .regular ? 580 : nil
    }

    private var quickActionTint: Color {
        if (dropRequestsPaused || requestQuickActionDisabled) && !isViewDropQuickAction { return Color.secondary }
        return RoomDropTheme.cta
    }

    private var quickActionAccessibilityLabel: String {
        if isViewDropQuickAction { return "View drop" }
        if requestQuickActionDisabled { return "Request a drop, unavailable while you have an active run" }
        return "Request a drop"
    }

    private var visibleTabsIdentity: String {
        visibleTabs.map { String(describing: $0) }.joined(separator: "|")
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                GlassEffectContainer(spacing: 10) {
                    barRow
                }
            } else {
                barRowFallback
            }
        }
        .frame(height: 55)
        .frame(maxWidth: glassTabStripMaxRowWidth ?? .infinity)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    @available(iOS 26.0, *)
    private var barRow: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                RoomDropCustomTabBar(
                    size: geo.size,
                    barTint: .gray.opacity(0.3),
                    tabs: visibleTabs,
                    activeTab: $selectedTab
                ) { tab in
                    runsTabSegmentLabel(tab: tab)
                }
                .id(visibleTabsIdentity)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .frame(height: 55)

            if showQuickAction {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onQuickAction()
                } label: {
                    ZStack {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .blurFade(!isViewDropQuickAction)
                        Image(systemName: "eye.fill")
                            .font(.system(size: 22, weight: .medium))
                            .blurFade(isViewDropQuickAction)
                    }
                    .foregroundStyle(.white)
                    .frame(width: 55, height: 55)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(quickActionTint).interactive(), in: .capsule)
                .animation(.smooth(duration: 0.55, extraBounce: 0), value: isViewDropQuickAction)
                .accessibilityLabel(quickActionAccessibilityLabel)
            }
        }
    }

    private var barRowFallback: some View {
        HStack(spacing: 10) {
            GeometryReader { geo in
                RoomDropCustomTabBar(
                    size: geo.size,
                    barTint: .gray.opacity(0.3),
                    tabs: visibleTabs,
                    activeTab: $selectedTab
                ) { tab in
                    runsTabSegmentLabel(tab: tab)
                }
                .id(visibleTabsIdentity)
                .background {
                    Capsule(style: .continuous)
                        .fill(.ultraThinMaterial)
                }
            }
            .frame(height: 55)

            if showQuickAction {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onQuickAction()
                } label: {
                    ZStack {
                        Image(systemName: "plus")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)
                            .blurFade(!isViewDropQuickAction)
                        Image(systemName: "eye.fill")
                            .font(.system(size: 22, weight: .medium))
                            .foregroundStyle(.white)
                            .blurFade(isViewDropQuickAction)
                    }
                    .frame(width: 55, height: 55)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background {
                    Capsule(style: .continuous)
                        .fill(quickActionTint.opacity(0.5))
                }
                .animation(.smooth(duration: 0.55, extraBounce: 0), value: isViewDropQuickAction)
                .accessibilityLabel(quickActionAccessibilityLabel)
            }
        }
    }

    @ViewBuilder
    private func runsTabSegmentLabel(tab: RoomDropTab) -> some View {
        let runsBadgeVisible = tab == .deliveries && (showRunsPayoutBadge || showRunsNewDropBadge || showRunsUnreadChatBadge)
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 3) {
                Image(systemName: tab.glassBarSymbol)
                    .font(.title3)
                Text(tab.glassBarTitle)
                    .font(.system(size: 10))
                    .fontWeight(.medium)
            }
            .symbolVariant(.fill)
            .frame(maxWidth: .infinity)
            if runsBadgeVisible {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                    .offset(x: 4, y: -2)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel(for: tab, runsBadgeVisible: runsBadgeVisible))
    }

    private func accessibilityLabel(for tab: RoomDropTab, runsBadgeVisible: Bool) -> String {
        guard tab == .deliveries else { return tab.glassBarTitle }
        if showRunsPayoutBadge {
            return "\(tab.glassBarTitle), add payout method"
        }
        if showRunsUnreadChatBadge {
            return "\(tab.glassBarTitle), unread customer message"
        }
        if runsBadgeVisible {
            return "\(tab.glassBarTitle), new run available"
        }
        return tab.glassBarTitle
    }
}
