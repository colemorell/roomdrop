import SwiftUI

struct AddAddressSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var campuses: [RoomDropCampusSummary] = []
    @State private var selectedCampusId: String?
    @State private var buildings: [RoomDropBuildingSummary] = []
    @State private var selectedBuildingId: String = ""
    @State private var room = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var catalogLoading = true

    var onSaved: ((String) -> Void)?

    private static let sheetCanvas = Color(red: 245 / 255, green: 245 / 255, blue: 245 / 255)

    var body: some View {
        NavigationStack {
            Group {
                if catalogLoading {
                    VStack(spacing: 16) {
                        RoomDropSplashSpinner()
                        Text("Loading campuses…")
                            .font(.subheadline)
                            .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            RoomDropCampusBuildingPickerFields(
                                campuses: campuses,
                                buildings: buildings,
                                selectedCampusId: $selectedCampusId,
                                selectedBuildingId: $selectedBuildingId,
                                onCampusChange: {
                                    Task { await reloadBuildingsForSelectedCampus() }
                                }
                            )

                            Text("Room / apartment #")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(RoomDropTheme.primaryLabel)
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.white)
                                    .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.black.opacity(0.12), lineWidth: 1)
                                TextField("e.g. 204", text: $room)
                                    .padding(.horizontal, 16)
                                    .foregroundStyle(RoomDropTheme.primaryLabel)
                            }
                            .frame(height: 56)
                        }
                        .padding(20)
                    }
                    .scrollContentBackground(.hidden)
                    .background(Self.sheetCanvas)
                }
            }
            .navigationTitle("Add address")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await saveAddress() }
                    }
                    .disabled(
                        isSaving
                        || room.trimmingCharacters(in: .whitespaces).isEmpty
                        || campuses.isEmpty
                        || selectedCampusId == nil
                        || buildings.isEmpty
                        || selectedBuildingId.isEmpty
                    )
                }
            }
            .alert("Couldn’t save", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .task {
            await loadCatalog()
        }
    }

    private func loadCatalog() async {
        catalogLoading = true
        defer { catalogLoading = false }
        do {
            let live = try await RoomDropCampusCatalog.fetchLiveCampuses()
            if live.isEmpty {
                await MainActor.run {
                    campuses = []
                    buildings = []
                    selectedCampusId = nil
                    selectedBuildingId = ""
                }
                return
            }
            campuses = live
            let initialCampus = live[0].id
            selectedCampusId = initialCampus
            try await fetchBuildingsForCampus(initialCampus)
        } catch {
            await MainActor.run {
                campuses = []
                buildings = []
                selectedCampusId = nil
                selectedBuildingId = ""
                errorMessage = "Could not load university catalog. Please try again."
            }
        }
    }

    private func reloadBuildingsForSelectedCampus() async {
        guard let cid = selectedCampusId else { return }
        do {
            try await fetchBuildingsForCampus(cid)
        } catch {
            await MainActor.run {
                buildings = []
                selectedBuildingId = ""
                errorMessage = "Could not load buildings for the selected university."
            }
        }
    }

    private func fetchBuildingsForCampus(_ campusId: String) async throws {
        let list = try await RoomDropCampusCatalog.fetchBuildings(campusId: campusId)
        if list.isEmpty {
            await MainActor.run {
                buildings = []
                selectedBuildingId = ""
            }
            return
        }
        buildings = list
        if !list.contains(where: { $0.id == selectedBuildingId }) {
            selectedBuildingId = list[0].id
        }
    }

    private func saveAddress() async {
        isSaving = true
        defer { isSaving = false }
        guard let b = buildings.first(where: { $0.id == selectedBuildingId }) else {
            await MainActor.run { errorMessage = "Pick a building." }
            return
        }
        let campusForDoc: String? = {
            let cid = b.campusId.trimmingCharacters(in: .whitespacesAndNewlines)
            return cid.isEmpty ? nil : cid
        }()
        do {
            let newId = try await RoomDropAddressService.saveAddress(
                campusId: campusForDoc,
                buildingKey: b.id,
                buildingDisplayName: b.title,
                room: room
            )
            await MainActor.run {
                onSaved?(newId)
                dismiss()
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}
