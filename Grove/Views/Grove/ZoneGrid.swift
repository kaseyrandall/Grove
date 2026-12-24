import SwiftUI

/// The zones of a Grove: a busy zone across the full width, the rest in two
/// balanced columns. Shared by the Grove page and the Profile's Collection
/// tab, so the two always match.
struct ZoneGrid: View {
    let catches: [Catch]
    /// Drives the staggered entrance; pass `true` to show without one.
    var shown = true

    var body: some View {
        VStack(spacing: 12) {
            // A busy zone gets the full width to itself.
            ForEach(wideZones, id: \.zone) { item in
                animatedZoneCard(item)
            }
            HStack(alignment: .top, spacing: 12) {
                masonryColumn(masonry.left)
                masonryColumn(masonry.right)
            }
        }
    }

    // MARK: Masonry

    /// Split the zones into two independently-flowing columns, kept as close in
    /// height as possible. We assign the tallest zones first, each into whichever
    /// column is currently shorter (the "longest-processing-time" rule) — this
    /// balances far better than walking the zones in order, which tended to pile
    /// the short cards into one column. Each column is then shown back in natural
    /// zone order. Unlike a `LazyVGrid`, this packs a tall, busy zone beside a
    /// short one without a locked-row gap, and stays balanced as zones fill up.
    private var masonry: (left: [(index: Int, zone: Habitat)], right: [(index: Int, zone: Habitat)]) {
        let wide = Set(wideZones.map(\.zone))
        let zones = Habitat.ordered.enumerated()
            .map { (index: $0.offset, zone: $0.element) }
            .filter { !wide.contains($0.zone) }
        var left: [(index: Int, zone: Habitat)] = []
        var right: [(index: Int, zone: Habitat)] = []
        var leftWeight = 0.0, rightWeight = 0.0
        for item in zones.sorted(by: { weight(of: $0.zone) > weight(of: $1.zone) }) {
            if leftWeight <= rightWeight {
                left.append(item); leftWeight += weight(of: item.zone)
            } else {
                right.append(item); rightWeight += weight(of: item.zone)
            }
        }
        left.sort { $0.index < $1.index }
        right.sort { $0.index < $1.index }
        return (left, right)
    }

    /// Approximate rendered height of a zone card (in points), used only to
    /// balance the two masonry columns so they stay close in height as zones
    /// fill up. The old estimate under-counted both empty cards (their "quiet
    /// spot" line makes them nearly as tall as a small full card) and busy ones
    /// (a column is only wide enough for ~2 avatars per row, not 3), which left
    /// the columns ragged. This tracks the real layout much more closely.
    private func weight(of zone: Habitat) -> Double {
        let residents = catches.filter { $0.effectiveZone == zone }.count
        let base = 80.0                                    // header + padding + inter-card gap
        guard residents > 0 else { return base + 72 }      // + visitor hints and the where-to-look line
        let rows = (Double(residents) / 2.0).rounded(.up)  // ~2 avatars per column-width row
        return base + rows * 66                             // + each avatar row
    }

    /// Zones with this many friends or more span the full width (above the
    /// two columns), so a busy zone isn't a long, narrow strip.
    static let wideZoneThreshold = 8

    private var wideZones: [(index: Int, zone: Habitat)] {
        Habitat.ordered.enumerated()
            .map { (index: $0.offset, zone: $0.element) }
            .filter { item in
                catches.filter { $0.effectiveZone == item.zone }.count >= Self.wideZoneThreshold
            }
    }

    private func masonryColumn(_ items: [(index: Int, zone: Habitat)]) -> some View {
        VStack(spacing: 12) {
            ForEach(items, id: \.zone) { item in
                animatedZoneCard(item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func animatedZoneCard(_ item: (index: Int, zone: Habitat)) -> some View {
        ZoneCard(zone: item.zone, catches: catches)
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 26)
            .animation(
                .spring(response: 0.55, dampingFraction: 0.82)
                .delay(0.1 + Double(item.index) * 0.07),
                value: shown
            )
    }
}
