import SwiftUI
import UIKit

enum RoomDropProfilePhotoFadeRegistry {
    private static let key = "roomDrop.profilePhotoURLFadeCompleted"

    private static var revealed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
        set {
            let capped = Array(newValue.prefix(40))
            UserDefaults.standard.set(capped, forKey: key)
        }
    }

    static func hasRevealed(url: String) -> Bool {
        revealed.contains(url)
    }

    static func markRevealed(url: String) {
        var s = revealed
        s.insert(url)
        revealed = s
    }

    static func clearForSignOut() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

struct RoomDropProfilePhotoImage: View {
    let image: UIImage?
    let photoIdentity: String?
    var placeholderStyle: PlaceholderStyle = .secondary

    enum PlaceholderStyle {
        case secondary
        case cta
        case handoffLarge
    }

    @State private var photoOpacity: CGFloat = 0

    var body: some View {
        ZStack {
            placeholder
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .opacity(photoOpacity)
            }
        }
        .onAppear { applyOpacityForCurrentState(animated: true) }
        .onChange(of: photoIdentity) { _, new in
            if new == nil {
                photoOpacity = 0
            } else {
                applyOpacityForCurrentState(animated: true)
            }
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        switch placeholderStyle {
        case .secondary:
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        case .cta:
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(RoomDropTheme.cta)
        case .handoffLarge:
            Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 44))
                .foregroundStyle(RoomDropTheme.cta)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func applyOpacityForCurrentState(animated: Bool) {
        guard let img = image, let id = photoIdentity, !id.isEmpty else {
            photoOpacity = 0
            return
        }

        if RoomDropProfilePhotoFadeRegistry.hasRevealed(url: id) {
            photoOpacity = 1
            return
        }

        if animated {
            photoOpacity = 0
            withAnimation(.easeIn(duration: 0.38)) {
                photoOpacity = 1
            }
            RoomDropProfilePhotoFadeRegistry.markRevealed(url: id)
        } else {
            photoOpacity = 1
            RoomDropProfilePhotoFadeRegistry.markRevealed(url: id)
        }
    }
}
