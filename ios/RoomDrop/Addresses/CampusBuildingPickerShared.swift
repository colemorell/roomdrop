import SwiftUI

struct RoomDropCampusBuildingPickerFields: View {
    let campuses: [RoomDropCampusSummary]
    let buildings: [RoomDropBuildingSummary]
    @Binding var selectedCampusId: String?
    @Binding var selectedBuildingId: String
    var onCampusChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("University")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            if campuses.isEmpty {
                Text("No live universities are available right now. Please contact support.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.65))
            } else {
                Menu {
                    ForEach(campuses) { campus in
                        Button(campus.name) {
                            selectedCampusId = campus.id
                            onCampusChange()
                        }
                    }
                } label: {
                    pickerMenuLabel(title: selectedCampusName)
                        .modifier(RoomDropPickerGlassChromeModifier())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("University")
            }

            Text("Building")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            if buildings.isEmpty {
                Text("No buildings available for this university.")
                    .font(.subheadline)
                    .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.65))
            } else {
                Menu {
                    ForEach(buildings) { building in
                        Button(building.title) {
                            selectedBuildingId = building.id
                        }
                    }
                } label: {
                    pickerMenuLabel(title: selectedBuildingName)
                        .modifier(RoomDropPickerGlassChromeModifier())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Building")
            }
        }
    }

    private var selectedCampusName: String {
        if let selectedCampusId,
           let c = campuses.first(where: { $0.id == selectedCampusId }) {
            return c.name
        }
        return campuses.first?.name ?? "Select university"
    }

    private var selectedBuildingName: String {
        if let b = buildings.first(where: { $0.id == selectedBuildingId }) {
            return b.title
        }
        return buildings.first?.title ?? "Select building"
    }

    @ViewBuilder
    private func pickerMenuLabel(title: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(RoomDropTheme.primaryLabel)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .minimumScaleFactor(0.88)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(RoomDropTheme.secondaryLabel75)
                .layoutPriority(2)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct RoomDropPickerGlassChromeModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(0.06), radius: 3, x: 0, y: 1)
        }
    }
}
