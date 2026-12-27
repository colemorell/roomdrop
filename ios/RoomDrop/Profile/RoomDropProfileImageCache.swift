import Combine
import CryptoKit
import SwiftUI
import UIKit
import FirebaseFirestore

@MainActor
final class RoomDropProfileImageCache: ObservableObject {
    static let shared = RoomDropProfileImageCache()

    @Published private(set) var image: UIImage?
    private(set) var currentPhotoURL: String?

    private var lastRemoteProfileCheck: Date?
    private let remoteProfileCheckMinInterval: TimeInterval = 90

    private init() {}

    func loadFromUserDocumentIfNeeded() async {
        guard let ref = RoomDropService.userDocumentRef() else { return }

        if let last = lastRemoteProfileCheck,
           Date().timeIntervalSince(last) < remoteProfileCheckMinInterval,
           image != nil,
           currentPhotoURL != nil {
            return
        }

        guard let data = try? await ref.getDocument().data(),
              let urlStr = data["profilePhotoUrl"] as? String,
              let url = URL(string: urlStr),
              !urlStr.isEmpty else {
            image = nil
            currentPhotoURL = nil
            lastRemoteProfileCheck = Date()
            return
        }

        lastRemoteProfileCheck = Date()

        if currentPhotoURL == urlStr, image != nil {
            return
        }

        if let diskImage = Self.loadFromDisk(urlString: urlStr) {
            image = diskImage
            currentPhotoURL = urlStr
            return
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            try? Self.saveToDisk(data: data, urlString: urlStr)
            if let img = UIImage(data: data) {
                image = img
                currentPhotoURL = urlStr
            }
        } catch {
            if image == nil {
                image = nil
                currentPhotoURL = nil
            }
        }
    }

    func applyUploadedPhoto(_ img: UIImage, url: String) {
        image = img
        currentPhotoURL = url
        lastRemoteProfileCheck = Date()
        if let data = img.jpegData(compressionQuality: 0.92) {
            try? Self.saveToDisk(data: data, urlString: url)
        }
    }

    func clearSession() {
        image = nil
        currentPhotoURL = nil
        lastRemoteProfileCheck = nil
        RoomDropProfilePhotoFadeRegistry.clearForSignOut()
        Self.clearDiskCacheDirectory()
    }

    private static var diskCacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("RoomDropProfilePhotos", isDirectory: true)
    }

    private static func fileURL(for urlString: String) -> URL {
        let name = sha256Hex(urlString) + ".dat"
        return diskCacheDirectory.appendingPathComponent(name)
    }

    private static func sha256Hex(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func ensureCacheDir() {
        try? FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
    }

    private static func saveToDisk(data: Data, urlString: String) throws {
        ensureCacheDir()
        let dest = fileURL(for: urlString)
        try data.write(to: dest, options: .atomic)
    }

    private static func loadFromDisk(urlString: String) -> UIImage? {
        let dest = fileURL(for: urlString)
        guard let data = try? Data(contentsOf: dest) else { return nil }
        return UIImage(data: data)
    }

    private static func clearDiskCacheDirectory() {
        try? FileManager.default.removeItem(at: diskCacheDirectory)
    }
}
