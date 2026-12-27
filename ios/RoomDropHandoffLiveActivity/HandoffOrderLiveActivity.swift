import ActivityKit
import RoomDropLiveActivityKit
import SwiftUI
import WidgetKit

struct HandoffOrderLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HandoffOrderAttributes.self) { context in
            HandoffLiveActivityLockScreenView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.88))
                .activitySystemActionForegroundColor(RoomDropBrandColors.cta)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(alignment: .top) {
                        Image("LiveActivityWordmark")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 14)
                            .frame(maxWidth: 160, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 18)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HandoffLiveActivityProgressContent(state: context.state)
                        .padding(.top, 4)
                        .padding(.leading, 18)
                        .padding(.trailing, 12)
                }
            } compactLeading: {
                Image("LiveActivityIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
            } compactTrailing: {
                Text(compactTrailingText(for: context.state.phase))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(RoomDropBrandColors.cta)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            } minimal: {
                Image("LiveActivityIcon")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 14, height: 14)
            }
        }
    }

    private func compactTrailingText(for phase: Int) -> String {
        switch min(max(phase, 0), 2) {
        case 0: return "Matching"
        case 1: return "On the way"
        default: return "Done"
        }
    }
}

private struct HandoffLiveActivityLockScreenView: View {
    var state: HandoffOrderAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image("LiveActivityWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 16)
                    .frame(maxWidth: 180, alignment: .leading)
                Spacer(minLength: 0)
            }
            HandoffLiveActivityProgressContent(state: state)
        }
        .padding(.leading, 24)
        .padding(.trailing, 16)
        .padding(.vertical, 14)
    }
}

struct HandoffLiveActivityProgressContent: View {
    var state: HandoffOrderAttributes.ContentState

    private var phase: Int { min(max(state.phase, 0), 2) }

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.stepTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(state.stepSubtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)

            ThreeStepHandoffProgressRow(phase: phase)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ThreeStepHandoffProgressRow: View {
    var phase: Int
    private let cta = RoomDropBrandColors.cta
    private let track = Color.white.opacity(0.35)

    private var clamped: Int { min(max(phase, 0), 2) }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            stepDot(index: 0, symbol: "bag.fill")
            connector(fromStep: 0)
            stepDot(index: 1, symbol: "figure.walk")
            connector(fromStep: 1)
            stepDot(index: 2, symbol: "checkmark.circle.fill")
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func stepDot(index: Int, symbol: String) -> some View {
        let filled = clamped >= index
        return ZStack {
            Circle()
                .fill(filled ? cta : Color.white)
                .frame(width: 30, height: 30)
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(filled ? Color.white : cta)
        }
        .accessibilityLabel(accessibilityLabel(index: index))
    }

    private func connector(fromStep: Int) -> some View {
        let progressedPast = clamped > fromStep
        return Capsule()
            .fill(progressedPast ? cta : track)
            .frame(height: 4)
            .frame(maxWidth: 44)
            .padding(.horizontal, 2)
    }

    private func accessibilityLabel(index: Int) -> String {
        switch index {
        case 0: return "Finding runner"
        case 1: return "Handoff in progress"
        default: return "Delivered"
        }
    }
}
