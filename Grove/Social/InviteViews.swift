import MessageUI
import SwiftData
import SwiftUI

// MARK: - Invite friends

/// Choose what followers see, then make the invite link.
struct InviteFriendsView: View {
    /// Closes the whole invite flow, back to the Profile.
    var onFinish: () -> Void = {}

    @Query(sort: \Catch.caughtAt, order: .reverse) private var catches: [Catch]
    @AppStorage(ShowcaseOptions.key) private var storedOptions = ""
    @ObservedObject private var showcase = ShowcaseShare.shared
    @State private var options = ShowcaseOptions()
    @State private var loaded = false
    @State private var inviteURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            InviteBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Invite friends to your Grove")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Text("You choose what your friends see, and it stays up to date as you meet new animals.")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.75))
                    }
                    .padding(.horizontal, 4)

                    InviteSectionLabel("Pick what to share")
                        .padding(.top, 6)
                    VStack(spacing: 0) {
                        toggleRow("My collection", systemImage: "square.grid.2x2.fill", tint: 0xE4FAF0, ink: 0x3FB989,
                                  isOn: $options.collection)
                        Divider().padding(.leading, 66)
                        toggleRow("Field Guide progress", systemImage: "book.fill", tint: 0xE6F3FF, ink: 0x4E8DF5,
                                  isOn: $options.guide)
                        Divider().padding(.leading, 66)
                        toggleRow("Favorites", systemImage: "heart.fill", tint: 0xFFE3EC, ink: 0xFF7EA6,
                                  isOn: $options.favorites)
                        Divider().padding(.leading, 66)
                        toggleRow("Recently met", systemImage: "clock.fill", tint: 0xEFE8FF, ink: 0x9B7FE0,
                                  isOn: $options.recent)
                    }
                    .inviteCard()

                    VStack(spacing: 0) {
                        toggleRow("Include my photos",
                                  detail: options.photos ? "Friends see the photos you took"
                                                         : "Off: friends see an icon of each animal",
                                  systemImage: "photo", tint: 0xFFF1D6, ink: 0xC9922E,
                                  isOn: $options.photos)
                        Divider().padding(.leading, 66)
                        // Always private, so it's a fact, not a switch.
                        HStack(spacing: 14) {
                            rowIcon("mappin.and.ellipse", tint: 0xE4FAF0, ink: 0x3FB989)
                            Text("Animal location")
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            Label("Never shared", systemImage: "lock.fill")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(Theme.ink.opacity(0.55))
                                .fixedSize()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                    }
                    .inviteCard()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: makeInvite) {
                ZStack {
                    if showcase.isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Text(showcase.isSharing ? "Show invite link" : "Create invite link")
                    }
                }
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(Theme.accent).shadow(color: Theme.accent.opacity(0.35), radius: 11, y: 10))
            }
            .buttonStyle(.plain)
            .disabled(showcase.isWorking || nothingChosen)
            .opacity(nothingChosen ? 0.5 : 1)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .navigationTitle("Invite friends")
        .navigationBarTitleDisplayMode(.inline)
        .groveTabBarHidden()
        .navigationDestination(item: $inviteURL) { url in
            InviteReadyView(url: url, options: options, onDone: onFinish)
        }
        .alert("Couldn't make an invite", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            options = ShowcaseOptions(stored: storedOptions)
        }
    }

    private var nothingChosen: Bool {
        !options.collection && !options.guide && !options.favorites && !options.recent
    }

    private func makeInvite() {
        storedOptions = options.stored
        let snapshot = ShowcaseSnapshot(catches: catches, options: options)
        #if DEBUG
        // `-GroveSampleInvite`: skip iCloud and show Invite ready with a sample link.
        if ProcessInfo.processInfo.arguments.contains("-GroveSampleInvite") {
            inviteURL = URL(string: "https://www.icloud.com/share/0SampleInviteLink")
            return
        }
        #endif
        Task {
            do {
                inviteURL = try await showcase.createInvite(snapshot: snapshot)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func rowIcon(_ systemImage: String, tint: UInt, ink: UInt) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Color(hex: ink))
            .frame(width: 36, height: 36)
            .background(Circle().fill(Color(hex: tint)))
    }

    private func toggleRow(_ title: String, detail: String? = nil, systemImage: String,
                           tint: UInt, ink: UInt, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 14) {
                rowIcon(systemImage, tint: tint, ink: ink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                    if let detail {
                        Text(detail)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.6))
                    }
                }
            }
        }
        .tint(Theme.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Invite ready

/// The link is made: a preview of the invite, and ways to send it.
struct InviteReadyView: View {
    let url: URL
    let options: ShowcaseOptions
    var onDone: () -> Void = {}

    @Query(sort: \Catch.caughtAt, order: .reverse) private var catches: [Catch]
    @AppStorage(ProfileName.key) private var profileName = ""
    @State private var sheet: SendSheet?
    @State private var copied = false

    private enum SendSheet: String, Identifiable {
        case messages, mail, more
        var id: String { rawValue }
    }

    private var message: String { "Follow my Grove! \(url.absoluteString)" }

    var body: some View {
        ZStack {
            InviteBackground()
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 6) {
                        Text("Send your invite link")
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Text("Anyone with this link can follow your Grove. You can remove people later.")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.ink.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 300)
                    }
                    .padding(.top, 6)

                    preview
                    Text("This is how your invite looks in Messages.")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink.opacity(0.6))

                    HStack(spacing: 10) {
                        target("Messages", systemImage: "message.fill", fill: 0x5BD36B) {
                            sheet = MFMessageComposeViewController.canSendText() ? .messages : .more
                        }
                        target("AirDrop", systemImage: "airplayaudio", fill: 0x5AA9F0) { sheet = .more }
                        target("Mail", systemImage: "envelope.fill", fill: 0x4E8DF5) {
                            sheet = MFMailComposeViewController.canSendMail() ? .mail : .more
                        }
                        target(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "link",
                               fill: 0xB3A9C0) {
                            UIPasteboard.general.url = url
                            withAnimation { copied = true }
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onDone) {
                Text("Done")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.08), radius: 9, y: 6))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .navigationTitle("Invite ready")
        .navigationBarTitleDisplayMode(.inline)
        .groveTabBarHidden()
        .sheet(item: $sheet) { which in
            switch which {
            case .messages: MessageComposer(body: message).ignoresSafeArea()
            case .mail: MailComposer(subject: "Follow my Grove", body: message).ignoresSafeArea()
            case .more: ActivitySheet(items: [url]).presentationDetents([.medium, .large])
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            InvitePreviewArt(catches: catches, photos: options.photos)
                .frame(height: 150)
                .frame(maxWidth: .infinity)
                .clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text("Follow \(ProfileName.display(profileName))'s Grove")
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text(previewLine)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Theme.ink.opacity(0.12), radius: 15, y: 12)
    }

    private var previewLine: String {
        var parts = ["\(catches.count) \(catches.count == 1 ? "animal" : "animals")"]
        if options.guide {
            parts.append("\(PlayerStats(catches: catches).uniqueSpecies) of \(CreatureCatalog.all.count) kinds")
        }
        return parts.joined(separator: " · ")
    }

    private func target(_ name: String, systemImage: String, fill: UInt,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 58, height: 58)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: fill))
                        .shadow(color: Theme.ink.opacity(0.1), radius: 7, y: 6))
                Text(name)
                    .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Invite card on the Profile

/// Shown on your Profile until you invite someone or dismiss it.
struct InviteCard: View {
    let catches: [Catch]
    let onInvite: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                tile(art(0), fill: 0xDCEBFA, ring: false).rotationEffect(.degrees(-8)).offset(x: -10, y: -4)
                tile(art(1), fill: 0xF4F0FF, ring: true).rotationEffect(.degrees(7)).offset(x: 10, y: 8)
            }
            .frame(width: 62, height: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text("Invite friends to your Grove")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text("Share the animals you've met. Where you found them stays private.")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.ink.opacity(0.7))
                Button(action: onInvite) {
                    Text("Invite friends")
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Capsule().fill(Theme.accent))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .padding(.trailing, 28)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xEEFBF5), Color(hex: 0xEEF6FF)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
            .stroke(Color(hex: 0x9FE8C8).opacity(0.6), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(Theme.ink.opacity(0.7))
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(.white.opacity(0.8)))
            }
            .buttonStyle(.plain)
            .padding(10)
            .accessibilityLabel("Dismiss")
        }
    }

    /// Your two newest kinds, or a pair of Grove regulars before you've met anyone.
    private func art(_ index: Int) -> Species {
        let kinds = catches.sorted { $0.caughtAt > $1.caughtAt }.map(\.species).reduce(into: [Species]()) { if !$0.contains($1) { $0.append($1) } }
        if index < kinds.count { return kinds[index] }
        let fallback = CreatureCatalog.all.filter { $0.id != Species.mystery.id }
        return fallback[min(index, fallback.count - 1)]
    }

    private func tile(_ species: Species, fill: UInt, ring: Bool) -> some View {
        SpeciesGlyph(species: species, size: 22)
            .frame(width: 42, height: 42)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: fill)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.white, lineWidth: ring ? 3 : 0))
    }
}

// MARK: - Shared pieces

/// Three of your favorite (or newest) friends on a Grove wash: the invite's
/// picture, here and in Messages.
struct InvitePreviewArt: View {
    let catches: [Catch]
    let photos: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [Color(hex: 0x9FE8C8), Color(hex: 0xA9D8FF), Color(hex: 0xC9B6FF)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // Centred down the picture, each a little off the line.
                let middle = (geo.size.height - 82) / 2
                ForEach(Array(picks.enumerated()), id: \.offset) { i, friend in
                    let spots: [(CGFloat, CGFloat)] = [(0.07, 0), (0.40, -12), (0.70, 6)]
                    circle(friend)
                        .offset(x: w * spots[i].0, y: middle + spots[i].1)
                }
            }
        }
    }

    private var picks: [Catch] {
        let favorites = Favorites.of(catches)
        var chosen = Array(favorites.prefix(3))
        for friend in catches where chosen.count < 3 && !chosen.contains(where: { $0 === friend }) {
            chosen.append(friend)
        }
        return chosen
    }

    private func circle(_ friend: Catch) -> some View {
        ZStack {
            Circle().fill(.white)
            if photos, let data = friend.photoData, let image = UIImage(data: data) {
                FriendPhoto(image: image, framing: friend.framing)
                    .clipShape(Circle())
            } else {
                SpeciesGlyph(species: friend.species, size: 40)
            }
        }
        .frame(width: 82, height: 82)
        .overlay(Circle().stroke(.white, lineWidth: 4))
    }
}

struct InviteBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0xFFF7EF), Color(hex: 0xF3EEFF)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

struct InviteSectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .heavy, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(Theme.ink.opacity(0.6))
            .padding(.horizontal, 4)
    }
}

private extension View {
    func inviteCard() -> some View {
        background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.white)
            .shadow(color: Theme.ink.opacity(0.08), radius: 9, y: 6))
    }
}

// MARK: - Sending

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct MessageComposer: UIViewControllerRepresentable {
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }
    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                          didFinishWith result: MessageComposeResult) { dismiss() }
    }
}

private struct MailComposer: UIViewControllerRepresentable {
    let subject: String
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.setSubject(subject)
        controller.setMessageBody(body, isHTML: false)
        controller.mailComposeDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) { dismiss() }
    }
}
