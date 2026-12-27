import SwiftUI

struct RoomDropSplashSpinner: View {
    enum Palette {
        case brand
        case onCTA
    }

    var caption: String? = nil
    var palette: Palette = .brand
    var diameter: CGFloat = 38

    private var trackColor: Color {
        switch palette {
        case .brand: RoomDropTheme.cta.opacity(0.25)
        case .onCTA: Color.white.opacity(0.35)
        }
    }

    private var arcColor: Color {
        switch palette {
        case .brand: RoomDropTheme.cta
        case .onCTA: Color.white
        }
    }

    private var lineWidth: CGFloat {
        max(2, min(5, diameter * (4 / 38)))
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(trackColor, lineWidth: lineWidth)

                TimelineView(.animation(minimumInterval: 1.0 / 45.0, paused: false)) { context in
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(
                            arcColor,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(
                            .degrees(
                                context.date.timeIntervalSinceReferenceDate
                                    .truncatingRemainder(dividingBy: 1.0) * 360.0
                            ),
                            anchor: .center
                        )
                }
            }
            .frame(width: diameter, height: diameter)
            .compositingGroup()

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.secondaryLabel75)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
