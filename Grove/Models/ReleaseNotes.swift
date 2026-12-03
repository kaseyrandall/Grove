import Foundation

/// What's new in each version, in Grove's own voice. The What's New sheet and
/// the "Grove just got new features" notification read from here, so adding a
/// release's highlights is the only step when shipping a version with news.
/// A version with no entry (a bug-fix build) updates quietly.
struct ReleaseNotes: Identifiable, Equatable {
    struct Item: Identifiable, Equatable {
        let emoji: String
        let title: String
        let detail: String
        /// Where tapping the update notification goes, when this is the
        /// release's headline (first) item.
        var destination: Destination? = nil
        var id: String { title }
    }

    /// Places a notification can open.
    enum Destination: String {
        case fieldGuide, profile, settings
    }

    /// Marketing version, e.g. "1.2".
    let version: String
    let items: [Item]
    var id: String { version }

    static func forVersion(_ version: String) -> ReleaseNotes? {
        all.first { $0.version == version }
    }

    static let all: [ReleaseNotes] = [
        ReleaseNotes(version: "1.4", items: [
            Item(emoji: "🖼️", title: "A fresh new Profile",
                 detail: "A big banner up top: frame a friend's photo, pick a Grove color, or fan out your latest friends.",
                 destination: .profile),
            Item(emoji: "🏅", title: "Achievements on your Profile",
                 detail: "See what you've unlocked next to your favorite friends, and how close you are to the next one."),
            Item(emoji: "🕰️", title: "See what you've been up to",
                 detail: "The new Activity tab lists every friend you've met lately, newest first."),
        ]),
        ReleaseNotes(version: "1.3", items: [
            Item(emoji: "🐾", title: "Lots of new friends to meet",
                 detail: "Opossums, chipmunks, toads, herons, moose and many more have joined the Field Guide.",
                 destination: .fieldGuide),
            Item(emoji: "💛", title: "A Profile that's yours",
                 detail: "Give yourself a name, pin your three favorite friends, and see who you met lately.",
                 destination: .profile),
            Item(emoji: "🎁", title: "News when Grove updates",
                 detail: "A heads-up when a new version is out, and a peek at what's new once you update."),
            Item(emoji: "☁️", title: "iCloud backup in Settings",
                 detail: "See whether your Grove is backed up, or turn iCloud backup off to keep it on this iPhone only."),
        ]),
        ReleaseNotes(version: "1.2", items: [
            Item(emoji: "☁️", title: "Backed up to iCloud",
                 detail: "Your Grove lives in your own iCloud now, so it comes back on a new phone or after reinstalling."),
            Item(emoji: "🎉", title: "A cozier catch celebration",
                 detail: "Name your new friend right on the spot, then pick who it is and where it lives."),
            Item(emoji: "🏡", title: "You choose where friends live",
                 detail: "Any friend can move into any zone. Change it any time from Edit."),
            Item(emoji: "🌱", title: "Inviting empty zones",
                 detail: "Empty zones suggest who might visit and where to look."),
        ]),
    ]
}

extension String {
    /// Whether this version string is newer than `other`, comparing each
    /// number in turn ("1.10" is newer than "1.9"; "1.2" and "1.2.0" match).
    func isNewerVersion(than other: String) -> Bool {
        let mine = split(separator: ".").map { Int($0) ?? 0 }
        let theirs = other.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(mine.count, theirs.count) {
            let a = i < mine.count ? mine[i] : 0
            let b = i < theirs.count ? theirs[i] : 0
            if a != b { return a > b }
        }
        return false
    }
}
