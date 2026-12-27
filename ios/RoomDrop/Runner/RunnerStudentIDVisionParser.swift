import CoreGraphics
import UIKit
import Vision

enum RunnerStudentIDVisionParser {
    static func extractLikelyStudentIdNumber(from image: UIImage) async -> String? {
        guard let cgImage = image.cgImage else { return nil }
        return await Task.detached(priority: .userInitiated) {
            extractSync(cgImage: cgImage)
        }.value
    }

    nonisolated private static func extractSync(cgImage: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observations = request.results as? [VNRecognizedTextObservation] else { return nil }
        var lines: [String] = []
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            lines.append(top.string)
        }
        let blob = lines.joined(separator: "\n")
        return pickBestDigitCandidate(from: blob)
    }

    nonisolated private static func pickBestDigitCandidate(from text: String) -> String? {
        let pattern = "\\d{6,12}"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let matches = regex.matches(in: text, options: [], range: full)
        let candidates = matches.compactMap { m -> String? in
            guard let r = Range(m.range, in: text) else { return nil }
            return String(text[r])
        }
        guard !candidates.isEmpty else { return nil }
        let preferred = candidates.filter { (7...9).contains($0.count) }
        if let longest = preferred.max(by: { $0.count < $1.count }) {
            return longest
        }
        return candidates.max(by: { $0.count < $1.count })
    }
}
