import Combine
import FirebaseFirestore
import OSLog
import SwiftUI

struct CourierOrderRow: Identifiable, Equatable {
    let id: String
    let status: String
    let campusId: String?
    let dropBuildingId: String?
    let dropBuildingLabel: String?
    let merchantName: String?
    let etaText: String?
    let updatedAt: Date?
    let rushBonusCents: Int?
    let customerIsVip: Bool

    init(id: String, data: [String: Any]) {
        self.id = id
        status = data["status"] as? String ?? ""
        campusId = (data["campusId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        dropBuildingId = (data["dropBuildingId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        dropBuildingLabel = data["dropBuildingLabel"] as? String
        merchantName = data["merchantName"] as? String
        etaText = data["etaText"] as? String
        rushBonusCents = data["rushBonusCents"] as? Int
        customerIsVip = data["customerIsVip"] as? Bool ?? false
        if let ts = data["updatedAt"] as? Timestamp {
            updatedAt = ts.dateValue()
        } else if let ms = data["updatedAt"] as? Double {
            updatedAt = Date(timeIntervalSince1970: ms / 1000)
        } else if let num = data["updatedAt"] as? NSNumber {
            updatedAt = Date(timeIntervalSince1970: num.doubleValue / 1000)
        } else {
            updatedAt = nil
        }
    }

    var title: String {
        if let m = merchantName, !m.isEmpty { return m }
        if let d = dropBuildingLabel, !d.isEmpty { return d }
        return "Order"
    }

    var pastRunsHeadline: String {
        switch status {
        case "delivered": return "Delivered"
        case "canceled": return "Canceled"
        default:
            return status.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    var subtitle: String {
        var parts: [String] = []
        if let d = dropBuildingLabel, !d.isEmpty { parts.append(d) }
        parts.append(status.replacingOccurrences(of: "_", with: " "))
        return parts.joined(separator: " · ")
    }

    var pastRunsSubtitle: String {
        var parts: [String] = []
        if let d = dropBuildingLabel, !d.isEmpty {
            parts.append(d)
        } else if let m = merchantName, !m.isEmpty {
            parts.append(m)
        }
        if let eta = etaText, !eta.isEmpty {
            parts.append(eta)
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if let u = updatedAt {
            return u.formatted(date: .abbreviated, time: .shortened)
        }
        return ""
    }

    var isTerminal: Bool {
        status == "delivered" || status == "canceled"
    }
}

@MainActor
final class CourierOrdersStore: ObservableObject {
    @Published private(set) var active: [CourierOrderRow] = []
    @Published private(set) var past: [CourierOrderRow] = []
    @Published private(set) var available: [CourierOrderRow] = []
    @Published private(set) var pending: [CourierOrderRow] = []
    @Published var listenError: String?
    @Published private(set) var isInitialLoadPending = false

    var hasActiveRun: Bool { !active.isEmpty }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "RoomDrop", category: "CourierOrdersStore")

    private var loadTask: Task<Void, Never>?
    private var lastCourierDocId: String?
    private var assignmentListener: ListenerRegistration?
    private var pollCancellable: AnyCancellable?
    private var debounceTask: Task<Void, Never>?

    private var assignedFirstLoad = false
    private var availableFirstLoad = false

    func listen(courierDocId: String) {
        stopListenersOnly()
        lastCourierDocId = courierDocId
        listenError = nil
        isInitialLoadPending = true
        assignedFirstLoad = false
        availableFirstLoad = false
        pending = []

        let db = Firestore.firestore()

        assignmentListener = db.collection("assignments")
            .whereField("courierId", isEqualTo: courierDocId)
            .addSnapshotListener { [weak self] _, _ in
                guard let self else { return }
                Task { @MainActor in self.scheduleDebouncedReloadFromAssignments() }
            }

        pollCancellable = Timer.publish(every: 5.0, tolerance: 0.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.loadAssigned()
                    await self?.loadAvailable()
                    await self?.loadPending()
                }
            }

        loadTask = Task {
            async let assignedDone = loadAssigned()
            async let availableDone = loadAvailable()
            async let pendingDone = loadPending()
            _ = await (assignedDone, availableDone, pendingDone)
        }
    }

    func refresh() async {
        await loadAssigned()
        await loadAvailable()
        await loadPending()
    }

    func stop() {
        stopListenersOnly()
        loadTask?.cancel()
        loadTask = nil
        lastCourierDocId = nil
        active = []
        past = []
        available = []
        pending = []
        listenError = nil
        isInitialLoadPending = false
        assignedFirstLoad = false
        availableFirstLoad = false
    }

    private func stopListenersOnly() {
        debounceTask?.cancel()
        debounceTask = nil
        assignmentListener?.remove()
        assignmentListener = nil
        pollCancellable?.cancel()
        pollCancellable = nil
        loadTask?.cancel()
        loadTask = nil
    }

    private func updateInitialLoadPending() {
        if assignedFirstLoad && availableFirstLoad {
            isInitialLoadPending = false
        }
    }

    private func scheduleDebouncedReloadFromAssignments() {
        debounceTask?.cancel()
        debounceTask = Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            await loadAssigned()
            await loadAvailable()
        }
    }

    private func loadAssigned() async {
        guard lastCourierDocId != nil else {
            if !assignedFirstLoad {
                assignedFirstLoad = true
                updateInitialLoadPending()
            }
            return
        }

        do {
            let raw = try await RoomDropFunctionsService.listCourierOrdersPayload()
            var rows: [CourierOrderRow] = []
            for item in raw {
                guard let id = item["id"] as? String else { continue }
                let data = (item["data"] as? [String: Any]) ?? [:]
                rows.append(CourierOrderRow(id: id, data: data))
            }
            active = rows.filter { !$0.isTerminal }
            past = rows.filter(\.isTerminal)
            Self.log.info("loadAssigned: total=\(rows.count, privacy: .public) active=\(self.active.count, privacy: .public) past=\(self.past.count, privacy: .public)")
            if hasActiveRun {
                Self.log.info("loadAssigned: hasActiveRun=true — clearing available + pending")
                available = []
                pending = []
            }
            listenError = nil
        } catch {
            let tech = RoomDropFunctionsDiagnostics.technicalSummary(for: error)
            Self.log.error("listCourierOrders failed: \(error.localizedDescription, privacy: .public) — \(tech, privacy: .public)")
            if active.isEmpty && past.isEmpty {
                listenError = tech.isEmpty ? error.localizedDescription : "\(error.localizedDescription)\n\(tech)"
            }
        }

        if !assignedFirstLoad {
            assignedFirstLoad = true
            updateInitialLoadPending()
        }
    }

    private func loadPending() async {
        guard lastCourierDocId != nil else { return }
        guard !hasActiveRun else {
            pending = []
            return
        }
        do {
            let raw = try await RoomDropFunctionsService.listPendingDropsForRunnerPayload()
            var rows: [CourierOrderRow] = []
            for item in raw {
                guard let id = item["id"] as? String else { continue }
                let data = (item["data"] as? [String: Any]) ?? [:]
                rows.append(CourierOrderRow(id: id, data: data))
            }
            pending = hasActiveRun ? [] : rows
            Self.log.info("loadPending: count=\(rows.count, privacy: .public)")
        } catch {
            let tech = RoomDropFunctionsDiagnostics.technicalSummary(for: error)
            Self.log.error("listPendingDropsForRunner failed: \(error.localizedDescription, privacy: .public) — \(tech, privacy: .public)")
        }
    }

    private func loadAvailable() async {
        defer {
            if !availableFirstLoad {
                availableFirstLoad = true
                updateInitialLoadPending()
            }
        }
        guard lastCourierDocId != nil else { return }
        do {
            let raw = try await RoomDropFunctionsService.listAvailableCourierOrdersPayload()
            var rows: [CourierOrderRow] = []
            for item in raw {
                guard let id = item["id"] as? String else { continue }
                let data = (item["data"] as? [String: Any]) ?? [:]
                rows.append(CourierOrderRow(id: id, data: data))
            }
            available = hasActiveRun ? [] : rows
            Self.log.info("loadAvailable: count=\(rows.count, privacy: .public) hasActiveRun=\(self.hasActiveRun, privacy: .public)")
        } catch {
            let tech = RoomDropFunctionsDiagnostics.technicalSummary(for: error)
            Self.log.error("listAvailableCourierOrders failed: \(error.localizedDescription, privacy: .public) — \(tech, privacy: .public)")
        }
    }
}
