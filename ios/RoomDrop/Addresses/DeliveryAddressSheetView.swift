import SwiftUI
import MapKit
import CoreLocation

struct DeliveryAddressSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var mapPosition: MapCameraPosition = .region(
        MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: RoomDropResidenceMapLocations.defaultSpan)
    )
    @State private var saved: [RoomDropSavedAddress] = []
    @State private var selectedAddressId: String?
    @State private var showAddAddress = false
    @State private var errorMessage: String?
    @State private var isLoadingAddresses = true

    private static let listCanvas = Color(red: 245 / 255, green: 245 / 255, blue: 245 / 255)

    private var selectedAddress: RoomDropSavedAddress? {
        guard let id = selectedAddressId else { return nil }
        return saved.first { $0.id == id }
    }

    private var sheetChrome: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Self.listCanvas
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    Map(position: $mapPosition, interactionModes: [.pan, .zoom]) {
                        if let addr = selectedAddress {
                            Marker(addr.buildingDisplayName, coordinate: RoomDropResidenceMapLocations.coordinate(campusId: addr.campusId, buildingKey: addr.buildingKey))
                                .tint(RoomDropTheme.cta)
                        }
                    }
                    .mapStyle(.standard)
                    .frame(height: geo.size.height * 0.5)
                    .ignoresSafeArea(edges: .top)
                    .clipped()

                    ScrollView {
                        VStack(spacing: 0) {
                            addAddressRow

                            if isLoadingAddresses && !showAddAddress {
                                VStack {
                                    Spacer().frame(height: 32)
                                    RoomDropSplashSpinner()
                                    Spacer().frame(height: 32)
                                }
                                .frame(maxWidth: .infinity)
                            } else if isLoadingAddresses && showAddAddress {
                                Color.clear.frame(height: 8)
                            } else if saved.isEmpty {
                                emptyAddressesPrompt
                                    .padding(.top, 20)
                            } else {
                                ForEach(Array(saved.enumerated()), id: \.element.id) { _, addr in
                                    addressRow(addr: addr)
                                        .padding(.top, 16)
                                    if addr.id != saved.last?.id {
                                        Divider()
                                            .padding(.horizontal, 16)
                                            .padding(.top, 16)
                                    }
                                }
                            }
                        }
                        .padding(.top, 20)
                        .padding(.bottom, geo.size.height * 0.14)
                    }
                    .scrollContentBackground(.hidden)
                    .contentMargins(.top, 0, for: .scrollContent)
                    .background(Self.listCanvas)
                }

                if #unavailable(iOS 26.0) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .frame(width: 44, height: 44)
                            .background(Color.white.opacity(0.92))
                            .clipShape(Circle())
                            .shadow(color: Color.black.opacity(0.1), radius: 4, x: 0, y: 2)
                    }
                    .padding(.leading, 16)
                    .padding(.top, geo.safeAreaInsets.top + 16)
                }
            }
        }
    }

    private var emptyAddressesPrompt: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("No saved addresses")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(RoomDropTheme.primaryLabel)
            Text("Add a campus building and room to request drops.")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .padding(.horizontal, 16)
    }

    private static let addressRowPillTrailingReserve: CGFloat = 132

    private func addressRow(addr: RoomDropSavedAddress) -> some View {
        let isSelected = addr.id == selectedAddressId
        return ZStack(alignment: .bottomTrailing) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                selectedAddressId = addr.id
                withAnimation(.easeInOut(duration: 0.28)) {
                    syncMapToSelectedAddress()
                }
            } label: {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(addr.buildingDisplayName)
                            .foregroundStyle(RoomDropTheme.primaryLabel)
                            .font(.system(size: 18, weight: .medium))
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .lineSpacing(2)
                            .frame(minHeight: 48, alignment: .topLeading)
                            .fixedSize(horizontal: false, vertical: true)

                        Text("Room \(addr.room)")
                            .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
                            .font(.system(size: 14, weight: .regular))
                            .lineLimit(1)
                            .frame(minHeight: 18, alignment: .leading)

                        Group {
                            if let line = RoomDropResidenceMapLocations.streetLine(campusId: addr.campusId, buildingKey: addr.buildingKey) {
                                streetLines(from: line)
                            }
                        }
                        .frame(minHeight: 40, alignment: .topLeading)
                    }
                    .padding(.trailing, Self.addressRowPillTrailingReserve)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding()
                .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
                .contentShape(Rectangle())
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(RoomDropTheme.cta.opacity(0.1))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(RoomDropTheme.cta, lineWidth: 2)
                            }
                    }
                }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(role: .destructive) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task { await deleteAddress(id: addr.id) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }

            if isSelected {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    Task { await confirmDeliverHere(addressId: addr.id) }
                } label: {
                    Text("Deliver here")
                        .font(.system(size: 14, weight: .semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.glassProminent)
                .tint(RoomDropTheme.cta)
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .padding(.bottom, 16)
            }
        }
        .padding(.horizontal, 16)
    }

    private func confirmDeliverHere(addressId: String) async {
        do {
            try await RoomDropAddressService.touchAddress(id: addressId)
            await MainActor.run {
                selectedAddressId = addressId
                dismiss()
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }

    @ViewBuilder
    private func streetLines(from full: String) -> some View {
        let parts = full.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
        if parts.count <= 1 {
            Text(full)
                .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
                .font(.system(size: 14, weight: .regular))
                .multilineTextAlignment(.leading)
        } else {
            let line1 = parts.dropLast().joined(separator: ", ")
            let line2 = parts.last ?? ""
            VStack(alignment: .leading, spacing: 2) {
                if !line1.isEmpty {
                    Text(line1)
                        .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
                        .font(.system(size: 14, weight: .regular))
                }
                if !line2.isEmpty {
                    Text(line2)
                        .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.6))
                        .font(.system(size: 14, weight: .regular))
                }
            }
        }
    }

    private var addAddressRow: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAddAddress = true
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Text("Add an address")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(RoomDropTheme.primaryLabel.opacity(0.35))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Capsule(style: .continuous)
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.06), radius: 4, x: 0, y: 2)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
    }

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                NavigationStack {
                    sheetChrome
                        .ignoresSafeArea(edges: .top)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("", systemImage: "xmark") {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    dismiss()
                                }
                            }
                        }
                        .toolbarBackground(.hidden, for: .navigationBar)
                }
            } else {
                NavigationStack {
                    sheetChrome
                        .toolbar(.hidden, for: .navigationBar)
                }
            }
        }
        .sheet(isPresented: $showAddAddress) {
            AddAddressSheetView(onSaved: { newId in
                Task {
                    try? await RoomDropAddressService.touchAddress(id: newId)
                    await loadSaved()
                    await MainActor.run {
                        selectedAddressId = newId
                        syncMapToSelectedAddress()
                    }
                }
            })
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .task { await loadSaved() }
    }

    private func syncMapToSelectedAddress() {
        if let addr = selectedAddress {
            mapPosition = .region(RoomDropResidenceMapLocations.region(campusId: addr.campusId, buildingKey: addr.buildingKey))
        } else {
            mapPosition = .region(
                MKCoordinateRegion(center: RoomDropResidenceMapLocations.defaultCampusCenter, span: RoomDropResidenceMapLocations.defaultSpan)
            )
        }
    }

    private func loadSaved() async {
        await MainActor.run { isLoadingAddresses = true }
        do {
            let list = try await RoomDropAddressService.fetchAddresses()
            let liveCampuses = try await RoomDropCampusCatalog.fetchLiveCampuses()
            let liveCampusIds = Set(liveCampuses.map { $0.id })
            var liveBuildingIdsByCampus: [String: Set<String>] = [:]
            for campus in liveCampuses {
                let bs = try await RoomDropCampusCatalog.fetchBuildings(campusId: campus.id)
                liveBuildingIdsByCampus[campus.id] = Set(bs.map { $0.id })
            }
            let filtered = list.filter { addr in
                guard let rawCampus = addr.campusId?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawCampus.isEmpty,
                      liveCampusIds.contains(rawCampus)
                else { return false }
                guard let ids = liveBuildingIdsByCampus[rawCampus] else { return false }
                return ids.contains(addr.buildingKey)
            }
            await MainActor.run {
                errorMessage = nil
                saved = filtered
                if selectedAddressId == nil || !filtered.contains(where: { $0.id == selectedAddressId }) {
                    selectedAddressId = filtered.first?.id
                }
                syncMapToSelectedAddress()
                isLoadingAddresses = false
            }
            if let cid = filtered.first?.campusId?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty {
                try? await RoomDropCampusCatalog.fetchBuildings(campusId: cid)
                await MainActor.run { syncMapToSelectedAddress() }
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                saved = []
                isLoadingAddresses = false
            }
        }
    }

    private func deleteAddress(id: String) async {
        do {
            try await RoomDropAddressService.deleteAddress(id: id)
            await MainActor.run {
                if selectedAddressId == id {
                    selectedAddressId = nil
                }
            }
            await loadSaved()
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }
}
