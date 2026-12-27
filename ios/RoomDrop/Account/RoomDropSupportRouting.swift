import Foundation

enum SupportContactChannel: String, CaseIterable {
    case phone
    case email
}

enum RoomDropSupportRouter {
    static let supportPhoneDisplay = "(555) 555-0100"
    static let supportPhoneTelURL = URL(string: "tel:+15555550100")!

    static let supportEmail = "support@example.com"

    static func suggestedChannel(forUserDescription text: String) -> SupportContactChannel {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .email }

        return heuristicChannel(trimmed)
    }

    private static func heuristicChannel(_ text: String) -> SupportContactChannel {
        let lower = text.lowercased()
        let phoneHints = [
            "urgent", "asap", "emergency", "911", "danger", "unsafe", "harass", "threat",
            "call me", "call now", "phone", "right now", "immediately", "help me now",
            "speak to someone", "talk to someone", "cant wait", "can't wait",
            "didn't get", "didnt get", "never got", "not delivered", "never arrived", "never showed",
            "missing order", "where is my", "where's my", "wheres my", "no show", "didn't arrive",
            "stolen", "wrong address", "can't find", "cant find", "runner", "still waiting",
        ]
        let emailHints = [
            "double charge", "charged twice", "duplicate charge", "billing", "statement",
            "refund policy", "receipt", "wrong amount",
            "bug", "glitch", "crash", "not working as expected", "didn't work as expected",
            "feature request", "feedback", "suggestion", "question about",
            "email", "past order", "yesterday", "last week",
        ]
        let p = phoneHints.filter { lower.contains($0) }.count
        let e = emailHints.filter { lower.contains($0) }.count
        if p > e { return .phone }
        if e > p { return .email }
        let tieBreakPhone = [
            "didn't get", "didnt get", "not delivered", "never arrived", "never got", "missing order",
            "no show", "where is my", "where's my order",
        ]
        if tieBreakPhone.contains(where: { lower.contains($0) }) { return .phone }
        return .email
    }
}
