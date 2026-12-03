import SwiftUI
import SwiftData

/// Choose and frame your Profile banner: a friend's photo you drag and pinch
/// into place, one of the soft Grove colors, or a fan of your latest friends.
/// Nothing changes until Done.
struct BannerEditor: View {
    /// The banner's real width over its height, so the crop window matches it.
    var bannerAspect: CGFloat = 358.0 / ProfileBannerMetrics.height

    @Query(sort: \Catch.caughtAt, order: .reverse) private var catches: [Catch]
    @AppStorage(BannerSettings.key) private var stored = ""
    @AppStorage("profileEmoji") private var profileEmoji = "🌿"
    @AppStorage("profileColorHex") private var profileColorHex = ProfileLookPicker.defaultColor
    @Environment(\.dismiss) private var dismiss
    @Environment(\.groveSheetClose) private var closePanel
    @State private var draft = BannerSettings()
    @State private var loaded = false
    /// The crop square's width, so the zoom slider frames the same window.
    @State private var cropSide: CGFloat = 358

    private var photoFriends: [Catch] { catches.filter { $0.photoData != nil } }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    top
                    sourceRow
                    switch draft.style {
                    case .photo:  EmptyView()
                    case .color:  colorChoices
                    case .latest: fanChoices
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 12)
            }
        }
        .groveSheetChrome(title: "Banner",
                          cancel: SheetAction(title: "Cancel") { close() },
                          confirm: SheetAction(title: "Done") { stored = draft.stored; close() })
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = BannerSettings(stored: stored)
            // Start a photo banner on the friend it's showing now.
            if draft.style == .photo, draft.friend.isEmpty, let friend = draft.photoFriend(in: catches) {
                draft.friend = friend.bannerKey
            }
        }
    }

    private func close() {
        if let closePanel { closePanel() } else { dismiss() }
    }

    // MARK: Top: the crop area, or a preview

    @ViewBuilder
    private var top: some View {
        if draft.style == .photo, let friend = draft.photoFriend(in: catches),
           let data = friend.photoData, let image = UIImage(data: data) {
            VStack(spacing: 14) {
                BannerCropArea(image: image, framing: cropBinding(for: friend), bannerAspect: bannerAspect)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { cropSide = $0 }
                zoomSlider(for: friend, image: image)
            }
        } else {
            preview
        }
    }

    /// The banner at its real shape, with your avatar sitting on it.
    private var preview: some View {
        VStack(alignment: .leading, spacing: 0) {
            BannerArt(settings: draft, catches: catches)
                .frame(height: ProfileBannerMetrics.height)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            ProfileAvatar(emoji: profileEmoji, colorHex: profileColorHex, size: 80)
                .padding(.leading, 14)
                .padding(.top, -40)
        }
        .accessibilityHidden(true)
    }

    /// Your framing, starting from where Grove would focus.
    private func cropBinding(for friend: Catch) -> Binding<PhotoFraming> {
        Binding(
            get: { draft.crop ?? BannerFocus.quick(for: friend) },
            set: { draft.crop = $0 }
        )
    }

    private func zoomSlider(for friend: Catch, image: UIImage) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "minus.magnifyingglass")
            Slider(value: Binding(
                get: { (draft.crop ?? BannerFocus.quick(for: friend)).zoom },
                set: { zoom in
                    var framing = draft.crop ?? BannerFocus.quick(for: friend)
                    framing.zoom = zoom
                    draft.crop = framing.clamped(photo: image.size, in: BannerCropArea.window(width: cropSide, aspect: bannerAspect))
                }
            ), in: 1...3)
            .tint(Theme.accent)
            .accessibilityLabel("Zoom")
            Image(systemName: "plus.magnifyingglass")
        }
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(Theme.ink.opacity(0.45))
        .padding(.horizontal, 6)
    }

    // MARK: What fills it

    private var sourceRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Choose")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    tile("Color", selected: draft.style == .color) {
                        draft.color.gradient
                    } action: { draft.style = .color }
                    tile("Latest", selected: draft.style == .latest) {
                        LatestTileArt()
                    } action: { draft.style = .latest }
                    ForEach(photoFriends) { friend in
                        tile(friend.displayName,
                             selected: draft.style == .photo && draft.friend == friend.bannerKey) {
                            if let data = friend.photoData, let image = UIImage(data: data) {
                                FriendPhoto(image: image, framing: friend.framing)
                            }
                        } action: {
                            if draft.friend != friend.bannerKey { draft.crop = nil }
                            draft.friend = friend.bannerKey
                            draft.style = .photo
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }
            .padding(.horizontal, -16)
        }
    }

    private func tile<Art: View>(_ name: String, selected: Bool,
                                 @ViewBuilder art: () -> Art,
                                 action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            VStack(spacing: 5) {
                art()
                    .frame(width: 68, height: 68)
                    .clipShape(shape)
                    .overlay(shape.stroke(selected ? Theme.accent : .clear, lineWidth: 3))
                Text(name)
                    .font(.system(.caption, design: .rounded, weight: .bold))
                    .foregroundStyle(selected ? Theme.accent : Theme.ink.opacity(0.65))
                    .lineLimit(1)
                    .frame(width: 68)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Color

    private var colorChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Grove colors")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 14) {
                ForEach(BannerColor.allCases) { color in
                    swatch(color, size: 56, selected: draft.color == color, showsName: true) {
                        draft.color = color
                    }
                }
            }
        }
    }

    private func swatch(_ color: BannerColor, size: CGFloat, selected: Bool, showsName: Bool,
                        action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { action() }
        } label: {
            VStack(spacing: 5) {
                Circle()
                    .fill(color.gradient)
                    .frame(width: size, height: size)
                    .overlay {
                        if selected && showsName {
                            Image(systemName: "checkmark")
                                .font(.system(size: size * 0.32, weight: .bold))
                                .foregroundStyle(Theme.ink.opacity(0.7))
                        }
                    }
                    .padding(3)
                    .overlay(Circle().stroke(selected ? Theme.accent : .clear, lineWidth: 2.5))
                if showsName {
                    Text(color.name)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .foregroundStyle(selected ? Theme.accent : Theme.ink.opacity(0.65))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Latest friends

    private var fanChoices: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Show")
                pills([("Latest friends", BannerFanSource.latest), ("Favorites", .favorites)],
                      selection: $draft.fanSource)
            }
            if draft.fanSource == .latest {
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("Cards")
                    pills([("3", 3), ("5", 5)], selection: $draft.fanCount)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Backdrop")
                HStack(spacing: 0) {
                    ForEach(BannerColor.allCases) { color in
                        swatch(color, size: 28, selected: draft.backdrop == color, showsName: false) {
                            draft.backdrop = color
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            Label(draft.fanSource == .latest
                  ? "Updates by itself whenever you meet someone new. The newest friend sits in the middle."
                  : "Changes when you change your favorite friends.",
                  systemImage: "arrow.triangle.2.circlepath")
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.6))
        }
        .padding()
        .softCard()
    }

    private func pills<Value: Hashable>(_ options: [(String, Value)], selection: Binding<Value>) -> some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { option in
                let on = selection.wrappedValue == option.1
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selection.wrappedValue = option.1 }
                } label: {
                    Text(option.0)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background { if on { Capsule().fill(.white).shadow(color: Theme.ink.opacity(0.1), radius: 4, y: 2) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Theme.ink.opacity(0.06)))
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .tracking(0.5)
            .foregroundStyle(Theme.ink.opacity(0.5))
            .padding(.leading, 4)
    }
}

/// The Latest tile: three little tilted cards.
private struct LatestTileArt: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xEEFBF5), Color(hex: 0xEEF6FF), Color(hex: 0xF4F0FF)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            card(Theme.lavender).rotationEffect(.degrees(-10)).offset(x: -11, y: 4)
            card(Theme.sky).rotationEffect(.degrees(9)).offset(x: 11, y: 4)
            card(Theme.mint).frame(width: 22, height: 29).offset(y: -2)
        }
    }

    private func card(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(color)
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(.white, lineWidth: 2))
            .frame(width: 20, height: 26)
    }
}

// MARK: - Crop area

/// A square you drag and pinch a photo around in. The banner's shape sits
/// across the middle with a thirds grid; the rest of the photo shows dimmed
/// around it, so there's room to work.
struct BannerCropArea: View {
    let image: UIImage
    @Binding var framing: PhotoFraming
    let bannerAspect: CGFloat

    @State private var dragStart: PhotoFraming?
    @State private var pinchStart: PhotoFraming?

    static func window(width: CGFloat, aspect: CGFloat) -> CGSize {
        CGSize(width: width, height: width / aspect)
    }

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width
            let window = Self.window(width: side, aspect: bannerAspect)
            let top = (side - window.height) / 2
            let placed = framing.layout(photo: image.size, in: window)
            let windowShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

            ZStack(alignment: .topLeading) {
                Theme.ink
                // Sized to the square so a zoomed-in photo can't push the
                // overlays out of place.
                Image(uiImage: image)
                    .resizable()
                    .frame(width: placed.size.width, height: placed.size.height)
                    .offset(x: placed.origin.x, y: top + placed.origin.y)
                    .frame(width: side, height: side, alignment: .topLeading)
                    .clipped()
                // Dim everything outside the banner.
                Path { path in
                    path.addRect(CGRect(x: 0, y: 0, width: side, height: side))
                    path.addPath(windowShape.path(in: CGRect(x: 0, y: top, width: window.width, height: window.height)))
                }
                .fill(Color.black.opacity(0.58), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                thirds(window)
                    .offset(y: top)
                windowShape
                    .stroke(.white, lineWidth: 2)
                    .frame(width: window.width, height: window.height)
                    .offset(y: top)
                Text("YOUR BANNER")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .tracking(0.6)
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: side)
                    .offset(y: 14)
                Label("Drag to move · pinch to zoom", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(Capsule().fill(.white.opacity(0.16)))
                    .frame(width: side)
                    .offset(y: side - 48)
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
            .gesture(drag(window: window, placed: placed.size).simultaneously(with: pinch(window: window)))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Banner photo. Drag to move, pinch to zoom.")
    }

    private func thirds(_ window: CGSize) -> some View {
        Path { path in
            for i in 1...2 {
                let x = window.width * CGFloat(i) / 3, y = window.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: window.height))
                path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: window.width, y: y))
            }
        }
        .stroke(.white.opacity(0.45), lineWidth: 1)
        .frame(width: window.width, height: window.height)
        .allowsHitTesting(false)
    }

    private func drag(window: CGSize, placed: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStart ?? framing
                if dragStart == nil { dragStart = framing }
                var next = start
                next.centerX = start.centerX - value.translation.width / placed.width
                next.centerY = start.centerY - value.translation.height / placed.height
                framing = next.clamped(photo: image.size, in: window)
            }
            .onEnded { _ in dragStart = nil }
    }

    private func pinch(window: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? framing
                if pinchStart == nil { pinchStart = framing }
                var next = start
                next.zoom = min(max(start.zoom * value.magnification, 1), 3)
                framing = next.clamped(photo: image.size, in: window)
            }
            .onEnded { _ in pinchStart = nil }
    }
}
