import SwiftUI

struct AccountProfileSheet: View {
    enum PresentationStyle: Equatable {
        case standard
        case homeToolbar
    }

    @Environment(\.dismiss) private var dismiss

    var presentationStyle: PresentationStyle = .standard

    var body: some View {
        NavigationStack {
            AccountProfileDetailView(
                presentationContext: presentationStyle == .homeToolbar ? .sheetFromHomeToolbar : .sheetStandard
            )
            .toolbar {
                if presentationStyle == .standard {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            dismiss()
                        }
                        .foregroundStyle(RoomDropTheme.cta)
                    }
                }
            }
        }
    }
}
