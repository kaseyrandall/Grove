import SwiftUI

// The top of the Profile: a banner photo, your avatar and name, a few
// headline numbers, and the tabs below them.

// MARK: Banner

/// A wide, rounded banner: your first favorite friend's photo (or newest
/// photo), else a soft wash. The Settings button sits in its corner.
struct ProfileBanner<Corner: View>: View {
    let catches: [Catch]
    @ViewBuilder var corner: () -> Corner

    private var height: CGFloat { 170 }

    /// The friend whose photo fills the banner.
    private var coverFriend: Catch? {
        let withPhotos = catches.filter { $0.photoData != nil }
        return Favorites.of(withPhotos).first ?? withPhotos.max { $0.caughtAt < $1.caughtAt }
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let friend = coverFriend, let data = friend.photoData, let image = UIImage(data: data) {
                FriendPhoto(image: image, framing: friend.framing)
            } else {
                LinearGradient(colors: [Theme.mint, Theme.sky, Theme.lavender],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            // A light shade at the top so the corner button reads on any photo.
            LinearGradient(colors: [Theme.ink.opacity(0.22), .clear],
                           startPoint: .top, endPoint: .center)
                .allowsHitTesting(false)
            corner()
                .padding(12)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Theme.ink.opacity(0.10), radius: 10, y: 5)
    }
}

/// A round white button for the banner's corner.
struct BannerButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Circle().fill(.white.opacity(0.94)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: Avatar

/// Your look (emoji on its color) in a softly rounded square.
struct ProfileAvatar: View {
    let emoji: String
    let colorHex: Int
    var size: CGFloat = 92

    var body: some View {
        Text(emoji)
            .font(.system(size: size * 0.48))
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .fill(Color(hex: UInt(colorHex)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(Theme.cream, lineWidth: 5)
            )
            .accessibilityHidden(true)
    }
}

// MARK: Headline numbers

/// Kinds met, level and day streak: a teaser of the Journal, which keeps the
/// details.
struct ProfileStatTiles: View {
    let stats: PlayerStats

    var body: some View {
        HStack(spacing: 8) {
            tile("\(stats.uniqueSpecies)", "kinds")
            tile("Lv \(stats.level)", "level")
            tile("\(stats.currentStreak)", "day streak")
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(.title3, design: .rounded, weight: .heavy))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
            Text(label)
                .font(.system(.caption, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.ink.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white))
        .shadow(color: Theme.ink.opacity(0.05), radius: 6, y: 3)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Tabs

enum ProfileTab: String, CaseIterable, Identifiable {
    case collection, activity

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var systemImage: String {
        switch self {
        case .collection: return "leaf.fill"
        case .activity:   return "clock.arrow.circlepath"
        }
    }
}

/// Pill tabs: the chosen one sits on a white pill.
struct ProfileTabPicker: View {
    @Binding var selection: ProfileTab
    @Namespace private var pill

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ProfileTab.allCases) { tab in
                let on = tab == selection
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { selection = tab }
                } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if on {
                                Capsule().fill(.white)
                                    .shadow(color: Theme.ink.opacity(0.10), radius: 5, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(.white.opacity(0.6)))
        .overlay(Capsule().stroke(Theme.ink.opacity(0.06), lineWidth: 1))
    }
}

// MARK: Activity

/// What you've been up to, newest first: every friend you met.
struct ProfileActivityList: View {
    let catches: [Catch]
    static let limit = 30

    var body: some View {
        let recent = catches.sorted { $0.caughtAt > $1.caughtAt }.prefix(Self.limit)
        VStack(spacing: 0) {
            ForEach(Array(recent.enumerated()), id: \.element.persistentModelID) { i, friend in
                NavigationLink {
                    GuideEntryView(friend: friend)
                } label: {
                    row(friend)
                }
                .buttonStyle(.plain)
                if i < recent.count - 1 {
                    Divider().padding(.leading, 76)
                }
            }
        }
        .padding(.vertical, 6)
        .softCard()
    }

    private func row(_ friend: Catch) -> some View {
        HStack(spacing: 12) {
            thumb(friend)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(friend))
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(detail(friend))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.55))
            }
            Spacer(minLength: 6)
            Text(RecentFriendsCard.when(friend.caughtAt))
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.45))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func thumb(_ friend: Catch) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(friend.species.rarity.tint.opacity(0.35))
            if let data = friend.photoData, let image = UIImage(data: data) {
                FriendPhoto(image: image, framing: friend.framing)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                SpeciesGlyph(species: friend.species, size: 26)
            }
        }
        .frame(width: 50, height: 50)
    }

    private func title(_ friend: Catch) -> String {
        friend.displayName == friend.species.name
            ? "Met a \(friend.species.name)"
            : "Met \(friend.displayName) the \(friend.species.name)"
    }

    private func detail(_ friend: Catch) -> String {
        let zone = friend.effectiveZone.shortName
        return friend.isFirstSighting ? "\(zone) · a new kind" : zone
    }
}
