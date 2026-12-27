import CryptoKit
import Foundation
import UIKit

enum RoomDropWhatsNewCache {
    private static let storageKey = "roomDropWhatsNewItems.v1"

    static func load() -> [WhatsNewOption] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([WhatsNewOption].self, from: data)
        else { return [] }
        return decoded
    }

    static func save(_ items: [WhatsNewOption]) {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

final class RoomDropRemoteImageCache: @unchecked Sendable {
    static let shared = RoomDropRemoteImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let ioQueue = DispatchQueue(label: "com.roomdrop.remoteImageCache.io")

    private init() {
        memory.countLimit = 48
    }

    private var folderURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("RoomDropRemoteImages", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private static func sha256Hex(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func fileURL(forRemoteURLString urlString: String) -> URL {
        folderURL.appendingPathComponent(Self.sha256Hex(urlString) + ".bin", isDirectory: false)
    }

    func uiImage(forRemoteURLString urlString: String) async -> UIImage? {
        let key = urlString as NSString
        if let hit = memory.object(forKey: key) {
            return hit
        }

        let diskURL = fileURL(forRemoteURLString: urlString)
        if let fromDisk = await loadFromDisk(url: diskURL) {
            memory.setObject(fromDisk, forKey: key)
            return fromDisk
        }

        guard let u = URL(string: urlString), u.scheme == "http" || u.scheme == "https" else {
            return nil
        }

        do {
            let (data, response) = try await URLSession.shared.data(from: u)
            if let http = response as? HTTPURLResponse, !(200 ... 299).contains(http.statusCode) {
                return nil
            }
            guard let raw = UIImage(data: data), raw.size.width > 0 else { return nil }
            let prepared = raw.preparingForDisplay() ?? raw

            ioQueue.async {
                try? data.write(to: diskURL, options: .atomic)
            }

            memory.setObject(prepared, forKey: key)
            return prepared
        } catch {
            return nil
        }
    }

    private func loadFromDisk(url: URL) async -> UIImage? {
        await withCheckedContinuation { cont in
            ioQueue.async {
                guard let data = try? Data(contentsOf: url),
                      let raw = UIImage(data: data),
                      raw.size.width > 0
                else {
                    cont.resume(returning: nil)
                    return
                }
                let prepared = raw.preparingForDisplay() ?? raw
                cont.resume(returning: prepared)
            }
        }
    }
}
