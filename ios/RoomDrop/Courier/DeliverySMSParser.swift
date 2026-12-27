import Foundation

enum DeliverySMSParser {
    struct Parsed {
        var arrivalWindow: String?
    }

    private static let arrivalPatterns = [
        #"(?i)arrive between\s+([^.]+)\."#,
        #"(?i)meet your \w+ (?:around |between |at )?([^.]+)\."#,
    ]

    static func parse(_ raw: String) -> Parsed {
        let collapsed = raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let arrival = arrivalPatterns.lazy.compactMap { firstCapture(of: $0, in: collapsed) }.first
        return Parsed(arrivalWindow: arrival)
    }

    private static func firstCapture(of pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespaces)
    }
}
