import SwiftUI
import SwiftData

/// Which part of Edit profile is showing.
enum EditProfileTab: Hashable {
    case identity, banner
}

/// Edit profile, a page of its own in two tabs. Identity: your avatar, with
/// your display name beside it, then a wild-thing emoji and a cozy background
/// color. Banner: the picture across the top of your Profile. Both edit
/// drafts; Done saves them together, and going back with changes asks first.
/// The whole page scrolls, tabs included.
struct ProfileLookPicker: View {
    var startTab: EditProfileTab = .identity
    /// The banner's real width over its height, so the crop window matches it.
    var bannerAspect: CGFloat = 358.0 / ProfileBannerMetrics.height

    @AppStorage("profileEmoji") private var storedEmoji = "🌿"
    @AppStorage("profileColorHex") private var storedColor = ProfileLookPicker.defaultColor
    @AppStorage(ProfileName.key) private var storedName = ""
    @AppStorage(BannerSettings.key) private var storedBanner = ""
    @Query(sort: \Catch.caughtAt, order: .reverse) private var catches: [Catch]
    @Environment(\.dismiss) private var dismiss

    @State private var tab: EditProfileTab = .identity
    @State private var look = 0
    @State private var emoji = "🌿"
    @State private var colorHex = ProfileLookPicker.defaultColor
    @State private var name = ""
    @State private var banner = BannerSettings()
    /// The banner as it opened, so an untouched banner isn't rewritten.
    @State private var bannerAtStart = BannerSettings()
    @State private var loaded = false
    @State private var confirmDiscard = false
    @FocusState private var nameFocused: Bool

    /// The default avatar background (a soft mint).
    static let defaultColor = 0xBFE3C8

    private let emojis = [
        "🌿","🍃","🌸","🌼","🌻","🍄","🌲","🌳",
        "🦊","🐰","🐿️","🦔","🦌","🐻","🐢","🐸",
        "🐦","🦉","🦅","🕊️","🦆","🦋","🐝","🐞",
        "🐳","🐬","🐙","🦭","🦩","🦚","🐾","🍁",
        "🌎","⛰️","🏕️","☀️","🌙","⭐️",
    ]
    /// Curated quick-pick presets.
    static let palette: [Int] = [
        0xBFE3C8, 0xBFDDF2, 0xF7C9D9, 0xD9CDF0,
        0xF8D2B8, 0xF6E7A8, 0xCBD6B0, 0xF6BCA8,
        0xC6CCF0, 0xB8E6E0, 0xF3C0C0, 0xDDD8CE,
    ]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasChanges: Bool {
        emoji != storedEmoji || colorHex != storedColor || cleanName != storedName || banner != bannerAtStart
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    tabBar
                        .padding(.horizontal)
                    switch tab {
                    case .identity: identity
                    case .banner:
                        BannerEditor(draft: $banner, emoji: emoji, colorHex: colorHex, bannerAspect: bannerAspect)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .navigationTitle("Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        // Our own back button, so leaving with changes can ask first.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    if hasChanges { confirmDiscard = true } else { close() }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Back")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { save(); close() }
                    .fontWeight(.bold)
            }
        }
        .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { close() }
            Button("Keep editing", role: .cancel) {}
        }
        .groveTabBarHidden()
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        tab = startTab
        emoji = storedEmoji
        colorHex = storedColor
        name = storedName
        banner = BannerEditor.draft(from: storedBanner, catches: catches)
        bannerAtStart = banner
    }

    private func save() {
        nameFocused = false
        storedEmoji = emoji
        storedColor = colorHex
        storedName = cleanName
        if banner != bannerAtStart { storedBanner = banner.stored }
    }

    private func close() {
        nameFocused = false
        dismiss()
    }

    // MARK: Identity | Banner

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton(.identity, title: "Identity", systemImage: "person")
            tabButton(.banner, title: "Banner", systemImage: "photo")
        }
        .padding(4)
        .background(Capsule().fill(.white.opacity(0.6)))
        .overlay(Capsule().stroke(Theme.ink.opacity(0.06), lineWidth: 1))
    }

    private func tabButton(_ id: EditProfileTab, title: String, systemImage: String) -> some View {
        let on = tab == id
        return Button {
            nameFocused = false
            withAnimation(.easeInOut(duration: 0.15)) { tab = id }
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.55))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if on { Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.12), radius: 6, y: 3) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Identity

    private var identity: some View {
        VStack(spacing: 22) {
            HStack(alignment: .bottom, spacing: 16) {
                ProfileAvatar(emoji: emoji, colorHex: colorHex, size: 84)
                    .shadow(color: Theme.ink.opacity(0.12), radius: 10, y: 6)
                nameField
                    .padding(.bottom, 4)
            }
            .padding(.horizontal)
            lookToggle
                .padding(.horizontal)
            if look == 0 { emojiGrid } else { colorGrid }
        }
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("DISPLAY NAME")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .padding(.leading, 6)
            HStack(spacing: 8) {
                TextField("Add a display name", text: $name)
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($nameFocused)
                    .onChange(of: name) { _, new in
                        if new.count > ProfileName.maxLength { name = String(new.prefix(ProfileName.maxLength)) }
                    }
                    .accessibilityLabel("Display name")
                Image(systemName: "pencil")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .accessibilityHidden(true)
            }
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .frame(height: 50)
            .background(Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.05), radius: 5, y: 3))
            .overlay(Capsule().stroke(nameFocused ? Theme.accent : Theme.ink.opacity(0.12),
                                      lineWidth: nameFocused ? 2 : 1.5))
            .contentShape(Capsule())
            .onTapGesture { nameFocused = true }
        }
    }

    /// Emoji | Color, each labelled by your current pick.
    private var lookToggle: some View {
        HStack(spacing: 4) {
            lookButton(0, label: "Emoji") {
                Text(emoji).font(.system(size: 22))
            }
            lookButton(1, label: "Color") {
                Circle()
                    .fill(Color(hex: UInt(colorHex)))
                    .frame(width: 24, height: 24)
                    .overlay(Circle().stroke(Theme.ink.opacity(0.12), lineWidth: 1))
            }
        }
        .padding(4)
        .background(Capsule().fill(Theme.ink.opacity(0.07)))
    }

    private func lookButton<Content: View>(_ index: Int, label: String,
                                           @ViewBuilder content: () -> Content) -> some View {
        let on = look == index
        return Button {
            nameFocused = false
            withAnimation(.easeInOut(duration: 0.15)) { look = index }
        } label: {
            content()
                .frame(maxWidth: .infinity, minHeight: 40)
                .background {
                    if on { Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.1), radius: 4, y: 2) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Grids

    private var emojiGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(emojis, id: \.self) { e in
                let on = emoji == e
                Button { emoji = e } label: {
                    Text(e)
                        .font(.system(size: 30))
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(on ? Theme.mint.opacity(0.5) : Color.white)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(on ? Theme.accent : Theme.ink.opacity(0.06), lineWidth: on ? 2 : 1)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    private var colorGrid: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Self.palette, id: \.self) { hex in
                let on = colorHex == hex
                Button { colorHex = hex } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(hex: UInt(hex)))
                            .frame(height: 62)
                        if on {
                            Image(systemName: "checkmark")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Theme.ink.opacity(0.55))
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(on ? Theme.accent : Theme.ink.opacity(0.08), lineWidth: on ? 2.5 : 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }
}

#Preview {
    NavigationStack { ProfileLookPicker() }
        .tint(Theme.accent)
        .fontDesign(.rounded)
}
