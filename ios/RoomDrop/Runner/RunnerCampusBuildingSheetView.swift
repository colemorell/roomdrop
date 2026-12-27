import SwiftUI

struct RunnerCampusBuildingSheetView: View {
    @Environment(\.dismiss) private var dismiss

    var initialCampusId: String?
    var initialBuildingId: String?

    var onSaved: (() -> Void)?

    @State private var campuses: [RoomDropCampusSummary] = []
    @State private var selectedCampusId: String?
    @State private var buildings: [RoomDropBuildingSummary] = []
    @State private var selectedBuildingId: String = ""
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var catalogLoading = true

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
                            Text("This updates where you run and which building you hold keys for.")
                                .font(.subheadline)
                                .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.65))
                                .fixedSize(horizontal: false, vertical: true)

                            RoomDropCampusBuildingPickerFields(
                                campuses: campuses,
                                buildings: buildings,
                                selectedCampusId: $selectedCampusId,
                                selectedBuildingId: $selectedBuildingId,
                                onCampusChange: {
                                    Task { await reloadBuildingsForSelectedCampus() }
                                }
                            )
                        }
                        .padding(20)
                    }
                    .scrollContentBackground(.hidden)
                    .background(Self.sheetCanvas)
                }
            }
            .navigationTitle("University & building")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task { await save() }
                    }
                    .disabled(
                        isSaving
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
            let preferredCampus = initialCampusId.flatMap { id in live.first(where: { $0.id == id })?.id }
                ?? live[0].id
            await MainActor.run {
                campuses = live
                selectedCampusId = preferredCampus
            }
            try await fetchBuildingsForCampus(preferredCampus, preferredBuildingId: initialBuildingId)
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
            try await fetchBuildingsForCampus(cid, preferredBuildingId: nil)
        } catch {
            await MainActor.run {
                buildings = []
                selectedBuildingId = ""
                errorMessage = "Could not load buildings for the selected university."
            }
        }
    }

    private func fetchBuildingsForCampus(_ campusId: String, preferredBuildingId: String?) async throws {
        let list = try await RoomDropCampusCatalog.fetchBuildings(campusId: campusId)
        await MainActor.run {
            if list.isEmpty {
                buildings = []
                selectedBuildingId = ""
                return
            }
            buildings = list
            let prefer = preferredBuildingId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !prefer.isEmpty, list.contains(where: { $0.id == prefer }) {
                selectedBuildingId = prefer
            } else if !list.contains(where: { $0.id == selectedBuildingId }) {
                selectedBuildingId = list[0].id
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        guard let b = buildings.first(where: { $0.id == selectedBuildingId }) else {
            await MainActor.run { errorMessage = "Pick a building." }
            return
        }
        let campus = b.campusId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !campus.isEmpty else {
            await MainActor.run { errorMessage = "Invalid campus." }
            return
        }
        do {
            try await RunnerApplicationService.updateRunnerResidence(
                residenceKey: b.id,
                residenceDisplayName: b.title
            )
            try await RoomDropFunctionsService.setRunnerHeldKeys(
                campusId: campus,
                heldKeyBuildingIds: [b.id]
            )
            await MainActor.run {
                onSaved?()
                dismiss()
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}
