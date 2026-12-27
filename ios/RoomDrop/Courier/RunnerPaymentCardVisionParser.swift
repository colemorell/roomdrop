import CoreGraphics
import UIKit
import Vision

struct PaymentCardScanResult {
    let cardNumber: String
    let expiry: String?
}

enum RunnerPaymentCardVisionParser {
    static func extractCardDetails(from image: UIImage) async -> PaymentCardScanResult? {
        guard let cgImage = image.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) {
            extractSync(cgImage: cgImage)
        }.value
    }

    nonisolated private static func extractSync(cgImage: CGImage) -> PaymentCardScanResult? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observations = request.results, !observations.isEmpty else { return nil }
        var lines: [String] = []
        for obs in observations {
            guard let recognized = obs as? VNRecognizedTextObservation,
                  let top = recognized.topCandidates(1).first else { continue }
            lines.append(top.string)
        }
        let blob = lines.joined(separator: "\n")
        guard let pan = pickBestPAN(from: blob) else { return nil }
        let expiry = pickExpiry(from: blob)
        return PaymentCardScanResult(cardNumber: pan, expiry: expiry)
    }

    nonisolated private static func pickBestPAN(from text: String) -> String? {
        let cleaned = text
            .replacingOccurrences(of: "-", with: "")

        let pattern = "(?:\\d[ ]?){13,19}"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = cleaned as NSString
        let matches = regex.matches(in: cleaned, options: [], range: NSRange(location: 0, length: ns.length))

        for m in matches {
            guard let range = Range(m.range, in: cleaned) else { continue }
            let digits = String(cleaned[range]).filter(\.isNumber)
            guard (13...19).contains(digits.count), luhnCheck(digits) else { continue }
            return digits
        }
        return nil
    }

    nonisolated private static func pickExpiry(from text: String) -> String? {
        let pattern = "\\b(0[1-9]|1[0-2])\\s?/\\s?(\\d{2}(?:\\d{2})?)\\b"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        for m in matches {
            guard m.numberOfRanges >= 3,
                  let monthRange = Range(m.range(at: 1), in: text),
                  let yearRange = Range(m.range(at: 2), in: text) else { continue }
            let month = String(text[monthRange])
            var year = String(text[yearRange])
            if year.count == 4 { year = String(year.suffix(2)) }
            return "\(month)/\(year)"
        }
        return nil
    }

    nonisolated static func luhnCheck(_ number: String) -> Bool {
        let digits = number.compactMap { $0.wholeNumberValue }
        guard digits.count >= 13 else { return false }
        var sum = 0
        for (i, digit) in digits.reversed().enumerated() {
            if i % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }
}
