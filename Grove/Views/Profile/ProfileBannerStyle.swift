import SwiftUI
import Vision

// What fills the top of the Profile: one friend's photo you frame yourself,
// a soft Grove color, or a fan of your latest (or favorite) friends.

enum BannerStyle: String, Codable, CaseIterable {
    case photo, color, latest
}

/// The soft colors a banner (or the fan's backdrop) can wear, named after the
/// zones. Each is a little stronger than its zone's card so buttons and your
/// avatar still read on top.
enum BannerColor: String, Codable, CaseIterable, Identifiable {
    case grove, home, garden, pond, coast, meadow, woods, treetops, wilds

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var gradient: LinearGradient {
        LinearGradient(colors: hexes.map { Color(hex: $0) },
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var hexes: [UInt] {
        switch self {
        case .grove:    return [0x9FE8C8, 0xA9D8FF, 0xC9B6FF]
        case .home:     return [0xFFEFE6, 0xFFB3C7]
        case .garden:   return [0xEEF6DB, 0x9FE8C8]
        case .pond:     return [0xDCF1FF, 0xA9D8FF]
        case .coast:    return [0xFFF0D4, 0xB8E4EC]
        case .meadow:   return [0xF4F6D9, 0xFFD98A]
        case .woods:    return [0xDCF0DC, 0xA8D8B0]
        case .treetops: return [0xDDEFFF, 0xC9B6FF]
        case .wilds:    return [0xFCE9C9, 0xF6C98A]
        }
    }
}

/// Which friends the fan shows.
enum BannerFanSource: String, Codable, CaseIterable {
    case latest, favorites
}

/// Everything the banner remembers. It's a handful of small settings (never a
/// picture), kept as one string in UserDefaults and mirrored to iCloud by
/// `ProfileSync`, like your name and look.
struct BannerSettings: Codable, Equatable {
    var style: BannerStyle = .photo
    /// The friend whose photo fills the banner (`Catch.bannerKey`); empty
    /// means "pick for me": your first favorite with a photo, else your newest.
    var friend: String = ""
    /// Your own framing of that photo; nil lets Grove focus on the friend.
    var cropX: Double?
    var cropY: Double?
    var cropZoom: Double?
    var color: BannerColor = .grove
    var fanSource: BannerFanSource = .latest
    var fanCount: Int = 3
    var backdrop: BannerColor = .grove

    static let key = "profileBanner"

    init() {}

    init(stored: String) {
        self = (try? JSONDecoder().decode(BannerSettings.self, from: Data(stored.utf8))) ?? BannerSettings()
    }

    var stored: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    var crop: PhotoFraming? {
        get {
            guard let cropX, let cropY, let cropZoom else { return nil }
            return PhotoFraming(centerX: cropX, centerY: cropY, zoom: cropZoom)
        }
        set {
            cropX = newValue?.centerX
            cropY = newValue?.centerY
            cropZoom = newValue?.zoom
        }
    }

    /// The friend whose photo fills a photo banner.
    func photoFriend(in catches: [Catch]) -> Catch? {
        let withPhotos = catches.filter { $0.photoData != nil }
        if !friend.isEmpty, let chosen = withPhotos.first(where: { $0.bannerKey == friend }) {
            return chosen
        }
        return Favorites.of(withPhotos).first ?? withPhotos.max { $0.caughtAt < $1.caughtAt }
    }

    /// The friends on the fan, the one for the middle card first: your newest,
    /// or your favorites (falling back to your newest until you've pinned two).
    func fanFriends(in catches: [Catch]) -> [Catch] {
        let withPhotos = catches.filter { $0.photoData != nil }
        let favorites = Favorites.of(withPhotos)
        if fanSource == .favorites, favorites.count >= 2 { return favorites }
        let count = fanSource == .favorites ? 3 : fanCount
        return Array(withPhotos.sorted { $0.caughtAt > $1.caughtAt }.prefix(count))
    }
}

extension Catch {
    /// The same on every device (SwiftData's own identifiers are local to
    /// each), so the banner can remember a friend through iCloud.
    var bannerKey: String { "\(speciesID)@\(Int(caughtAt.timeIntervalSince1970))" }
}

// MARK: - The banner's picture

/// Draws a banner from its settings: the Profile's banner and the editor's
/// previews both use it. Fills whatever frame it's given; clip it at the call
/// site.
struct BannerArt: View {
    let settings: BannerSettings
    let catches: [Catch]

    var body: some View {
        switch settings.style {
        case .photo:
            if let friend = settings.photoFriend(in: catches) {
                BannerPhoto(friend: friend, crop: settings.crop)
            } else {
                BannerColor.grove.gradient
            }
        case .color:
            settings.color.gradient
        case .latest:
            ZStack {
                settings.backdrop.gradient
                BannerFan(friends: settings.fanFriends(in: catches))
            }
        }
    }
}

/// One friend's photo across the banner: your own framing if you've set one,
/// otherwise centred on the friend's face, more or less (see `BannerFocus`).
struct BannerPhoto: View {
    let friend: Catch
    let crop: PhotoFraming?
    @State private var focus: PhotoFraming?

    var body: some View {
        if let data = friend.photoData, let image = UIImage(data: data) {
            FriendPhoto(image: image, framing: crop ?? focus ?? BannerFocus.quick(for: friend))
                .task(id: friend.bannerKey) {
                    guard crop == nil else { return }
                    focus = await BannerFocus.find(for: friend)
                }
        } else {
            BannerColor.grove.gradient
        }
    }
}

/// Finds the part of a friend's photo worth centring a wide banner on.
enum BannerFocus {
    @MainActor private static var found: [String: PhotoFraming] = [:]

    /// What's known right away: an earlier answer, else the upper third of
    /// the photo (across from the friend's own crop), where faces usually are.
    @MainActor static func quick(for friend: Catch) -> PhotoFraming {
        if let known = found[friend.bannerKey] { return known }
        return PhotoFraming(centerX: friend.framing?.centerX ?? 0.5, centerY: 0.3)
    }

    /// Where the eye goes first in the photo, found once by Vision and kept.
    @MainActor static func find(for friend: Catch) async -> PhotoFraming {
        let key = friend.bannerKey
        if let known = found[key] { return known }
        guard let data = friend.photoData else { return quick(for: friend) }
        let point = await Task.detached(priority: .utility) { salientPoint(in: data) }.value
        let answer = point.map { PhotoFraming(centerX: $0.x, centerY: $0.y) } ?? quick(for: friend)
        found[key] = answer
        return answer
    }

    /// A point near the top of the most attention-grabbing region, 0…1 from
    /// the top-left: a wide banner shows a thin slice of a tall subject, and
    /// an animal's face is usually in its upper part.
    private static func salientPoint(in data: Data) -> CGPoint? {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else { return nil }
        let request = VNGenerateAttentionBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage,
                                            orientation: CGImagePropertyOrientation(image.imageOrientation))
        guard (try? handler.perform([request])) != nil,
              let box = request.results?.first?.salientObjects?.first?.boundingBox else { return nil }
        // Vision measures from the bottom-left.
        return CGPoint(x: box.midX, y: min(0.42, 1 - box.maxY + box.height * 0.25))
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// Your friends as a fan of photo cards: the middle one tall and level, the
/// others tilted outward and tucked behind, all centred on the banner.
struct BannerFan: View {
    let friends: [Catch]

    /// Each card: offset from the centre, top, size, tilt, and stacking order.
    private struct Spot { let dx, top, width, height, angle, z: Double }

    private var spots: [Spot] {
        friends.count > 3
            ? [Spot(dx: 0, top: 14, width: 92, height: 118, angle: 0, z: 5),
               Spot(dx: -70, top: 30, width: 84, height: 108, angle: -7, z: 3),
               Spot(dx: 70, top: 30, width: 84, height: 108, angle: 7, z: 4),
               Spot(dx: -130, top: 56, width: 78, height: 100, angle: -13, z: 1),
               Spot(dx: 130, top: 56, width: 78, height: 100, angle: 13, z: 2)]
            : [Spot(dx: 0, top: 16, width: 100, height: 128, angle: 0, z: 3),
               Spot(dx: -82, top: 36, width: 92, height: 118, angle: -9, z: 1),
               Spot(dx: 82, top: 36, width: 92, height: 118, angle: 9, z: 2)]
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(Array(zip(friends, spots).enumerated()), id: \.offset) { _, pair in
                    let (friend, spot) = pair
                    card(friend)
                        .frame(width: spot.width, height: spot.height)
                        .rotationEffect(.degrees(spot.angle))
                        .position(x: geo.size.width / 2 + spot.dx, y: spot.top + spot.height / 2)
                        .zIndex(spot.z)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func card(_ friend: Catch) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            shape.fill(friend.species.rarity.tint.opacity(0.35))
            if let data = friend.photoData, let image = UIImage(data: data) {
                FriendPhoto(image: image, framing: friend.framing)
            }
        }
        .clipShape(shape)
        .overlay(shape.stroke(.white, lineWidth: 3))
        .shadow(color: Theme.ink.opacity(0.18), radius: 9, y: 6)
    }
}
