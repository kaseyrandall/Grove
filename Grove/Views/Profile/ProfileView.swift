import SwiftUI
import SwiftData

/// The player's profile: who they are (name, look, how their story began),
/// their favorite and newest friends, and achievements. Progress numbers
/// live in the Journal. Settings sit behind the gear in the top-right; DEBUG
/// builds add the developer test tools. Account/social features will grow from here.
struct ProfileView: View {
    @Query private var catches: [Catch]
    @Environment(\.modelContext) private var context

    /// The player's chosen avatar look (emoji + background). The pencil on the
    /// avatar opens Edit profile, where the name lives too.
    @AppStorage("profileEmoji") private var profileEmoji = "🌿"
    @AppStorage("profileColorHex") private var profileColorHex = ProfileLookPicker.defaultColor
    @AppStorage(ProfileName.key) private var profileName = ""
    @State private var showLookPicker = false
    @State private var showSettings = false
    @State private var showFavoritesPicker = false
    @State private var showInvite = false
    /// The invite card stays until you invite someone or close it; then
    /// Invite sits beside Edit.
    @AppStorage("inviteCardDismissed") private var inviteCardDismissed = false
    @ObservedObject private var showcase = ShowcaseShare.shared
    /// The tab Edit profile opens on: Identity from Edit, Banner from the banner.
    @State private var editStart: EditProfileTab = .identity
    /// The banner's width, so the editor's crop window matches its shape.
    @State private var bannerWidth: CGFloat = 358
    @ObservedObject private var router = AppRouter.shared

    /// The open Duo in landscape: the menu on the left page, the chosen
    /// section on the right.
    @Environment(\.groveIsSpread) private var isSpread
    @Environment(\.groveFoldX) private var foldX
    @State private var section: ProfileSection = .achievements
    @State private var tab: ProfileTab = .collection

    private var stats: PlayerStats { PlayerStats(catches: catches) }

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                if isSpread {
                    spreadLayout
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // Kinds, level and streak live in the Journal, so
                            // your own Profile leaves them out. A visited
                            // Profile will show them (ProfileStatTiles).
                            profileTop
                            ProfileTabPicker(selection: $tab)
                            // Your Grove has its own page, so the Profile
                            // doesn't repeat the zones.
                            switch tab {
                            case .collection:
                                FavoriteFriendsCard(catches: catches) { showFavoritesPicker = true }
                                achievementsCard
                            case .activity:
                                if catches.isEmpty {
                                    activityEmpty
                                } else {
                                    ProfileActivityList(catches: catches)
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                        .padding(.bottom)
                    }
                    .statusBarFade()
                }
            }
            .clearsGroveTabBar()
            // Kept for the back button on pushed pages; the page draws its
            // own title, with Settings beside it (see `PageTitle`).
            .navigationTitle("Profile")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showSettings) { SettingsView() }
            .navigationDestination(isPresented: $showLookPicker) {
                ProfileLookPicker(startTab: editStart, bannerAspect: bannerWidth / ProfileBannerMetrics.height)
            }
            .navigationDestination(isPresented: $showInvite) {
                InviteFriendsView { showInvite = false }
            }
            // A notification asked for Settings.
            .onAppear { openSettingsIfAsked(router.pending) }
            .onChange(of: router.pending) { _, place in openSettingsIfAsked(place) }
            #if DEBUG
            // Test hooks: `-GroveProfileSection settings|about` opens that
            // section; `-GroveOpenLook` opens Edit profile.
            .onAppear {
                let args = ProcessInfo.processInfo.arguments
                // Once per launch, so coming back from Edit profile doesn't reopen it.
                if !Self.openedEditForTesting {
                    Self.openedEditForTesting = true
                    if args.contains("-GroveOpenLook") { editProfile() }
                    if args.contains("-GroveOpenBanner") { editProfile(.banner) }
                    if args.contains("-GroveOpenInvite") { showInvite = true }
                }
                // `-GroveSampleFavorites` pins your three rarest friends.
                if args.contains("-GroveSampleFavorites"), Favorites.of(catches).isEmpty {
                    let rarest = catches.sorted { $0.species.rarity > $1.species.rarity }.prefix(Favorites.limit)
                    for (i, friend) in rarest.enumerated() { friend.favoritedAt = .now.addingTimeInterval(Double(i)) }
                    try? context.save()
                }
                if let i = args.firstIndex(of: "-GroveProfileSection"), i + 1 < args.count {
                    section = args[i + 1] == "settings" ? .settings : args[i + 1] == "about" ? .about : .achievements
                    if section == .settings, !isSpread { showSettings = true }
                }
            }
            #endif
            .groveSheet(isPresented: $showFavoritesPicker) {
                FavoritesPicker()
            }
        }
    }

    #if DEBUG
    private static var openedEditForTesting = false
    #endif

    private func editProfile(_ start: EditProfileTab = .identity) {
        editStart = start
        showLookPicker = true
    }

    private func openSettingsIfAsked(_ place: ReleaseNotes.Destination?) {
        switch place {
        case .settings: router.pending = nil; if !isSpread { showSettings = true }
        case .profile:  router.pending = nil
        default:        break
        }
    }

    // MARK: Spread (the open Duo in landscape)

    /// Your profile and a menu on the left page; the chosen section opens on
    /// the right — the list-and-detail layout Apple uses for Mail on the Duo.
    /// Each page scrolls on its own.
    private var spreadLayout: some View {
        GeometryReader { geo in
            let pages = DuoSpread.pageWidths(in: geo.frame(in: .global), foldX: foldX,
                                             leading: 16, trailing: 16)
            HStack(alignment: .top, spacing: DuoSpread.foldGutter * 2) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        spreadTitle("Profile")
                        headerCard
                        FavoriteFriendsCard(catches: catches) { showFavoritesPicker = true }
                        sectionMenu
                    }
                    .padding(.vertical)
                }
                .frame(width: pages.leading)

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        spreadTitle(section.title)
                        switch section {
                        case .achievements: AchievementsContent()
                        case .settings:     SettingsContent(showsAbout: false)
                        case .about:        AboutContent()
                        }
                    }
                    .padding(.vertical)
                }
                .frame(width: pages.trailing)
            }
            .padding(.horizontal, 16)
            .frame(width: geo.size.width, alignment: .topLeading)
        }
    }

    private func spreadTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 30, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.ink)
    }

    /// The left page's menu: picking a row opens that section on the right.
    private var sectionMenu: some View {
        let unlocked = AchievementCatalog.all.filter { $0.isUnlocked(stats) }.count
        return VStack(spacing: 2) {
            sectionRow(.achievements, icon: "medal.fill",
                       subtitle: "\(unlocked) of \(AchievementCatalog.all.count) unlocked")
            sectionRow(.settings, icon: "gearshape.fill", subtitle: nil)
            sectionRow(.about, icon: "leaf.fill", subtitle: nil)
        }
        .padding(8)
        .softCard()
    }

    private func sectionRow(_ row: ProfileSection, icon: String, subtitle: String?) -> some View {
        let selected = section == row
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { section = row }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.menuTitle)
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.6))
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(selected ? Theme.accent : Theme.ink.opacity(0.25))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.12) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Top (banner, avatar, name, story)

    private var profileTop: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProfileBanner(catches: catches, onTap: { editProfile(.banner) }) {
                BannerButton(systemImage: "gearshape.fill", label: "Settings") { showSettings = true }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bannerWidth = $0 }
            // The avatar rides up over the banner's bottom edge; Edit sits
            // clear of it, with room above.
            HStack(alignment: .top) {
                Button { editProfile() } label: {
                    ProfileAvatar(emoji: profileEmoji, colorHex: profileColorHex)
                }
                .buttonStyle(.plain)
                .padding(.leading, 14)
                Spacer()
                HStack(spacing: 8) {
                    Button { editProfile() } label: {
                        Label("Edit", systemImage: "pencil")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Capsule().fill(Theme.accent.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit profile")
                    if !showsInviteCard {
                        Button { showInvite = true } label: {
                            Label("Invite", systemImage: "person.badge.plus")
                                .font(.system(.subheadline, design: .rounded, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(height: 40)
                                .background(Capsule().fill(Theme.accent)
                                    .shadow(color: Theme.accent.opacity(0.28), radius: 7, y: 6))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Invite friends")
                    }
                }
                .padding(.top, 58)
            }
            .padding(.top, -52)
            VStack(alignment: .leading, spacing: 6) {
                Text(ProfileName.display(profileName))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                ProfileStoryLine(catches: catches, alignment: .leading)
            }
            .padding(.horizontal, 4)
            if showsInviteCard {
                InviteCard(catches: catches) {
                    showInvite = true
                } onDismiss: {
                    withAnimation { inviteCardDismissed = true }
                }
                .padding(.top, 4)
            }
        }
    }

    private var showsInviteCard: Bool { !inviteCardDismissed && !showcase.isSharing }

    // MARK: Header (the open Duo's spread keeps the card)

    private var headerCard: some View {
        VStack(spacing: 12) {
            // Tapping the avatar opens Edit profile too; the pencil in the
            // corner is the visible way in.
            Button {
                editProfile()
            } label: {
                ZStack {
                    Circle().fill(Color(hex: UInt(profileColorHex))).frame(width: 96, height: 96)
                    Text(profileEmoji).font(.system(size: 44))
                }
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            Text(ProfileName.display(profileName))
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            ProfileStoryLine(catches: catches)
                .padding(.top, 2)
        }
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .overlay(alignment: .topTrailing) {
            Button {
                editProfile()
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(Theme.cream))
            }
            .buttonStyle(.plain)
            .padding(12)
            .accessibilityLabel("Edit profile")
        }
        .softCard()
    }

    // MARK: Achievements — your trophy shelf

    /// How many badge dots to preview inline before collapsing to "+N".
    private let badgePreviewCap = 5

    private var achievementsCard: some View {
        let unlocked = AchievementCatalog.all.filter { $0.isUnlocked(stats) }
        return NavigationLink {
            AchievementsView()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    Text("🎖").font(.system(size: 40))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Achievements")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Text("\(unlocked.count) of \(AchievementCatalog.all.count) unlocked")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.ink.opacity(0.3))
                }

                badgePreviewRow(unlocked: unlocked)
                if let next = nextAchievement {
                    nextUp(next)
                }
            }
            .padding()
            .frame(maxWidth: .infinity)
            .softCard()
        }
        .buttonStyle(.plain)
    }

    /// The locked badge you're closest to (one you count toward, not a
    /// one-off), shown as what's next.
    private var nextAchievement: Achievement? {
        AchievementCatalog.all
            .filter { !$0.isUnlocked(stats) && $0.goal > 1 }
            .max { $0.progress(stats) < $1.progress(stats) }
    }

    private func nextUp(_ achievement: Achievement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Next up: \(achievement.title)")
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("\(Int(achievement.measure(stats))) of \(Int(achievement.goal))")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                Capsule().fill(Theme.gold.opacity(0.35))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color(hex: 0xF5B84A))
                            .frame(width: max(8, geo.size.width * achievement.progress(stats)))
                    }
            }
            .frame(height: 8)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: 0xFFF8EC)))
        .accessibilityElement(children: .combine)
    }

    /// The Activity tab before your first friend.
    private var activityEmpty: some View {
        Text("Friends you meet show up here, newest first.")
            .font(.system(.subheadline, design: .rounded))
            .foregroundStyle(Theme.ink.opacity(0.55))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 28)
            .softCard()
    }

    /// A row of the badges you've unlocked — or a dimmed teaser of what's out
    /// there when you're just getting started.
    @ViewBuilder
    private func badgePreviewRow(unlocked: [Achievement]) -> some View {
        HStack(spacing: 8) {
            if unlocked.isEmpty {
                ForEach(AchievementCatalog.all.prefix(badgePreviewCap)) { achievement in
                    badgeDot(achievement.emoji, unlocked: false)
                }
            } else {
                ForEach(unlocked.prefix(badgePreviewCap)) { achievement in
                    badgeDot(achievement.emoji, unlocked: true)
                }
                if unlocked.count > badgePreviewCap {
                    Text("+\(unlocked.count - badgePreviewCap)")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.ink.opacity(0.55))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.ink.opacity(0.06)))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func badgeDot(_ emoji: String, unlocked: Bool) -> some View {
        ZStack {
            Circle()
                .fill(unlocked ? Theme.gold.opacity(0.5) : Theme.ink.opacity(0.06))
                .frame(width: 40, height: 40)
            Text(emoji)
                .font(.system(size: 20))
                .grayscale(unlocked ? 0 : 1)
                .opacity(unlocked ? 1 : 0.4)
        }
    }
}

#Preview {
    ProfileView()
        .modelContainer(for: Catch.self, inMemory: true)
        .tint(Theme.accent)
        .fontDesign(.rounded)
}

/// The sections the Profile spread can show on its right page.
private enum ProfileSection {
    case achievements, settings, about

    /// The row's name in the menu.
    var menuTitle: String {
        switch self {
        case .achievements: return "Achievements"
        case .settings:     return "Settings & Preferences"
        case .about:        return "About Grove"
        }
    }

    /// The right page's title.
    var title: String {
        switch self {
        case .achievements: return "Achievements"
        case .settings:     return "Settings"
        case .about:        return "About"
        }
    }
}
