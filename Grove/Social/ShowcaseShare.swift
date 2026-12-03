import CloudKit
import SwiftData
import SwiftUI
import UIKit

/// What a follower sees: chosen on Invite friends, kept with the share.
struct ShowcaseOptions: Codable, Equatable {
    var collection = true
    var guide = true
    var favorites = true
    var recent = true
    /// Off by default: followers see each friend's art instead.
    var photos = false

    static let key = "showcaseOptions"

    init() {}
    init(stored: String) {
        self = (try? JSONDecoder().decode(Self.self, from: Data(stored.utf8))) ?? Self()
    }
    var stored: String {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// Your shared Grove ("Following"): a small, separate copy of what you choose
/// to show, in a record zone of its own in your iCloud, shared by an invite
/// link. It's never the SwiftData store (SwiftData can't share), and it never
/// holds where you met anyone.
///
/// Records in the "Showcase" zone:
/// - `Showcase` (one, named "showcase"): your name, avatar, counts and options.
/// - `ShowcaseFriend` (one per shared friend): kind, name, when you met, and a
///   photo only if you chose to include photos.
/// The whole zone is shared read-only with anyone who has the link.
@MainActor
final class ShowcaseShare: ObservableObject {
    static let shared = ShowcaseShare()

    static let containerID = "iCloud.com.kaseyrandall.grove"
    static let zoneID = CKRecordZone.ID(zoneName: "Showcase", ownerName: CKCurrentUserDefaultName)
    private static let rootName = "showcase"
    private static let urlKey = "showcaseShareURL"
    /// How many of your newest friends "Recently met" shares.
    static let recentLimit = 12

    private let container = CKContainer(identifier: containerID)
    private var database: CKDatabase { container.privateCloudDatabase }

    /// The invite link, once you've made one.
    @Published private(set) var shareURL: URL? =
        UserDefaults.standard.string(forKey: urlKey).flatMap(URL.init(string:))
    @Published private(set) var isWorking = false

    var isSharing: Bool { shareURL != nil }

    enum ShareError: LocalizedError {
        case noAccount, restricted, unavailable
        var errorDescription: String? {
            switch self {
            case .noAccount:   "Sign in to iCloud in Settings to invite friends."
            case .restricted:  "iCloud is limited on this iPhone (for example by Screen Time), so Grove can't make an invite."
            case .unavailable: "iCloud isn't available right now. Try again in a moment."
            }
        }
    }

    // MARK: Invite

    /// Make (or reuse) your invite link, after copying in what followers see.
    func createInvite(snapshot: ShowcaseSnapshot) async throws -> URL {
        isWorking = true
        defer { isWorking = false }
        try await checkAccount()
        try await ensureZone()
        try await publish(snapshot)
        let share = try await zoneShare(title: snapshot.inviteTitle, thumbnail: snapshot.thumbnail)
        guard let url = share.url else { throw ShareError.unavailable }
        shareURL = url
        UserDefaults.standard.set(url.absoluteString, forKey: Self.urlKey)
        return url
    }

    /// Bring the shared copy up to date, if you're sharing. Quiet on failure:
    /// it simply tries again next time.
    func refreshIfSharing(snapshot: @autoclosure () -> ShowcaseSnapshot) async {
        guard isSharing, !isWorking else { return }
        let snap = snapshot()
        do { try await publish(snap) } catch {
            CloudSyncMonitor.log("showcase refresh failed: \(error)")
        }
    }

    // MARK: CloudKit

    private func checkAccount() async throws {
        switch try await container.accountStatus() {
        case .available: return
        case .noAccount: throw ShareError.noAccount
        case .restricted: throw ShareError.restricted
        default: throw ShareError.unavailable
        }
    }

    private func ensureZone() async throws {
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zoneID)], deleting: [])
    }

    /// Write the root and friend records, and remove friends no longer shown.
    private func publish(_ snapshot: ShowcaseSnapshot) async throws {
        let rootID = CKRecord.ID(recordName: Self.rootName, zoneID: Self.zoneID)
        let root = CKRecord(recordType: "Showcase", recordID: rootID)
        root["name"] = snapshot.name
        root["emoji"] = snapshot.emoji
        root["colorHex"] = snapshot.colorHex
        root["friendCount"] = snapshot.friendCount
        root["kindCount"] = snapshot.options.guide ? snapshot.kindCount : nil
        root["kindTotal"] = snapshot.options.guide ? snapshot.kindTotal : nil
        root["level"] = snapshot.level
        root["streak"] = snapshot.streak
        root["showsCollection"] = snapshot.options.collection
        root["showsGuide"] = snapshot.options.guide
        root["showsFavorites"] = snapshot.options.favorites
        root["showsRecent"] = snapshot.options.recent
        root["showsPhotos"] = snapshot.options.photos
        root["updatedAt"] = Date.now

        var records: [CKRecord] = [root]
        var tempFiles: [URL] = []
        defer { tempFiles.forEach { try? FileManager.default.removeItem(at: $0) } }
        for friend in snapshot.friends {
            let id = CKRecord.ID(recordName: "friend-" + friend.key, zoneID: Self.zoneID)
            let record = CKRecord(recordType: "ShowcaseFriend", recordID: id)
            record["speciesID"] = friend.speciesID
            record["name"] = friend.name
            record["metAt"] = friend.metAt
            record["favoritedAt"] = friend.favoritedAt
            record.parent = CKRecord.Reference(recordID: rootID, action: .none)
            if let photo = friend.photo {
                let file = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
                try photo.write(to: file)
                tempFiles.append(file)
                record["photo"] = CKAsset(fileURL: file)
            }
            records.append(record)
        }

        // Friends shared before but not now (released, or the options changed).
        let keep = Set(records.map(\.recordID))
        let existing = try await friendRecordIDs()
        let stale = existing.filter { !keep.contains($0) }

        // CloudKit takes up to 400 changes a request.
        var saving = records[...]
        var deleting = stale[...]
        while !saving.isEmpty || !deleting.isEmpty {
            let saveBatch = Array(saving.prefix(200)); saving = saving.dropFirst(200)
            let deleteBatch = Array(deleting.prefix(200)); deleting = deleting.dropFirst(200)
            _ = try await database.modifyRecords(saving: saveBatch, deleting: deleteBatch,
                                                 savePolicy: .allKeys, atomically: false)
        }
    }

    /// Every friend record in the zone, read as zone changes (no query
    /// indexes needed).
    private func friendRecordIDs() async throws -> [CKRecord.ID] {
        var ids: [CKRecord.ID] = []
        var token: CKServerChangeToken?
        var moreComing = true
        while moreComing {
            let changes = try await database.recordZoneChanges(inZoneWith: Self.zoneID, since: token,
                                                               desiredKeys: [], resultsLimit: nil)
            for (id, result) in changes.modificationResultsByID {
                if case .success(let modification) = result,
                   modification.record.recordType == "ShowcaseFriend" { ids.append(id) }
            }
            token = changes.changeToken
            moreComing = changes.moreComing
        }
        return ids
    }

    /// The zone's share: the existing one, or a new read-only link share.
    private func zoneShare(title: String, thumbnail: Data?) async throws -> CKShare {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: Self.zoneID)
        let share: CKShare
        if let existing = try? await database.record(for: shareID) as? CKShare {
            share = existing
        } else {
            share = CKShare(recordZoneID: Self.zoneID)
        }
        share.publicPermission = .readOnly
        share[CKShare.SystemFieldKey.title] = title
        if let thumbnail { share[CKShare.SystemFieldKey.thumbnailImageData] = thumbnail }
        let result = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .allKeys)
        if case .success(let saved as CKShare) = result.saveResults[shareID] { return saved }
        return share
    }
}

// MARK: - What gets copied

/// Your Grove as followers will see it, gathered on the main actor so the
/// upload doesn't touch SwiftData.
struct ShowcaseSnapshot {
    struct Friend {
        let key: String
        let speciesID: String
        let name: String
        let metAt: Date
        let favoritedAt: Date?
        let photo: Data?
    }

    let name: String
    let emoji: String
    let colorHex: Int
    let options: ShowcaseOptions
    let friendCount: Int
    let kindCount: Int
    let kindTotal: Int
    let level: Int
    let streak: Int
    let friends: [Friend]
    let thumbnail: Data?

    var inviteTitle: String { "Follow \(name)'s Grove" }

    @MainActor
    init(catches: [Catch], options: ShowcaseOptions) {
        let defaults = UserDefaults.standard
        name = ProfileName.display(defaults.string(forKey: ProfileName.key) ?? "")
        emoji = defaults.string(forKey: "profileEmoji") ?? "🌿"
        colorHex = defaults.object(forKey: "profileColorHex") as? Int ?? ProfileLookPicker.defaultColor
        self.options = options
        let stats = PlayerStats(catches: catches)
        friendCount = catches.count
        kindCount = stats.uniqueSpecies
        kindTotal = CreatureCatalog.all.count
        level = stats.level
        streak = stats.currentStreak

        let newestFirst = catches.sorted { $0.caughtAt > $1.caughtAt }
        var chosen: [Catch] = []
        if options.collection {
            chosen = newestFirst
        } else {
            if options.favorites { chosen += Favorites.of(catches) }
            if options.recent { chosen += newestFirst.prefix(ShowcaseShare.recentLimit) }
        }
        var seen = Set<String>()
        friends = chosen.compactMap { friend in
            guard seen.insert(friend.bannerKey).inserted else { return nil }
            return Friend(key: friend.bannerKey.replacingOccurrences(of: "@", with: "-"),
                          speciesID: friend.speciesID,
                          name: friend.displayName,
                          metAt: friend.caughtAt,
                          favoritedAt: options.favorites ? friend.favoritedAt : nil,
                          photo: options.photos ? Self.sharedPhoto(friend.photoData) : nil)
        }
        thumbnail = Self.thumbnail(catches: newestFirst, photos: options.photos)
    }

    /// A smaller copy of a friend's photo for followers.
    private static func sharedPhoto(_ data: Data?) -> Data? {
        guard let data, let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 900 / longest)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// The picture Messages shows with the invite: the same three friends as
    /// the preview on Invite ready (photos only if you chose to share them).
    @MainActor
    private static func thumbnail(catches: [Catch], photos: Bool) -> Data? {
        let art = InvitePreviewArt(catches: catches, photos: photos)
            .frame(width: 300, height: 300)
        let renderer = ImageRenderer(content: art)
        renderer.scale = 2
        return renderer.uiImage?.pngData()
    }
}
