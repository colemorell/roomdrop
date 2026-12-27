import Foundation

struct ConnectOnboardingDraft: Codable {
    var firstName: String?
    var lastName: String?
    var addressCity: String?
    var addressState: String?
    var payoutMethod: String?
    var lastStepRawValue: Int?
}

enum RunnerConnectOnboardingDraftStore {
    private static let suiteName = "com.roomdrop.connectOnboardingDraft"

    private static func key(for uid: String) -> String { "draft_\(uid)" }

    static func load(uid: String) -> ConnectOnboardingDraft? {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: key(for: uid)) else { return nil }
        return try? JSONDecoder().decode(ConnectOnboardingDraft.self, from: data)
    }

    static func save(_ draft: ConnectOnboardingDraft, uid: String) {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: key(for: uid))
    }

    static func clear(uid: String) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        defaults.removeObject(forKey: key(for: uid))
    }
}
