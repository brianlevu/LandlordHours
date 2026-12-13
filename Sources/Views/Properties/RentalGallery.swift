import SwiftUI

// MARK: - Rentals gallery (Brian, 2026-10-26; standard §1.4 exception)
//
// The Rentals tab with two or more rentals: a two-column gallery of house tiles. A browse and
// identity screen, so the house is the point. Tile: house at its stage (lit by `loggedToday`),
// the name (wraps at whole words), "88 of 100h", and one pace line. Gutters 20, tile radius 20,
// tile padding 12, 8 between house and words. From XXL the grid is one column and the tile
// lays the house beside the words (above them from AX1), so nothing clips.

/// The house still on a tile: the transparent lit or unlit still (lot included) scaled so the lot
/// fills the tile's width, sitting on the tile's own surface. No box, no crop: the frame is cut
/// where the art is already clear.
struct RentalTileHouse: View {
    let stage: CraftStage
    let lit: Bool

    @Environment(\.colorScheme) private var colorScheme
    private var dark: Bool { colorScheme == .dark }
    @Environment(\.houseCut) private var houseCut

    /// Measured on the five stills (alpha > 8): art spans x 0.085–0.949 and y 0.05–0.939 of the
    /// square, centred at x 0.5165, ground at y 0.939.
    private static let art = (centerX: 0.5165 as CGFloat, bottom: 0.94 as CGFloat)
    /// Art width over the frame's width, and the frame's height over its width. At 1.05 the
    /// tallest house (0.89 of the square) is 0.935 of the width, inside 0.95.
    private static let scale: CGFloat = 1.05
    static let heightRatio: CGFloat = 0.95

    var body: some View {
        Color.clear
            .aspectRatio(1 / Self.heightRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    let (side, center) = Self.placement(in: geo.size)
                    ZStack {
                        backlight(side: side, strength: Self.backlightStrength(stage)).position(center)
                        if stage == .complete, let houseCut {
                            // The small win's porch roof is in the air: its place on the still is cut
                            // out (INTEGRATION round 2 §7). The cut sits in the still's own group, so it
                            // erases the still and never the backlight behind it.
                            ZStack {
                                still(side: side, center: center)
                                Image(RentalTilePiece.completeCut)
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: side, height: side)
                                    .position(center)
                                    .blendMode(.destinationOut)
                                    .opacity(houseCut)
                                    .animation(.easeOut(duration: 0.15).delay(0.15), value: houseCut)
                            }
                            .compositingGroup()
                        } else {
                            still(side: side, center: center)
                        }
                    }
                }
            }
            .accessibilityHidden(true)
    }

    /// The still with its night exposure.
    @ViewBuilder private func still(side: CGFloat, center: CGPoint) -> some View {
                        Image(stage.assetName(lit: lit))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: side, height: side)
                            .brightness(dark ? Self.nightLift(stage) : 0)
                            .position(center)
                        if dark {
                            // Night exposure: the unlit still added onto itself (plus-lighter), so the
                            // house's own pixels brighten in proportion and its shadows stay dark.
                            Image(stage.assetName(lit: false))
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: side, height: side)
                                .opacity(Self.nightExposure(stage))
                                .blendMode(.plusLighter)
                                .position(center)
                        }
    }
}

private struct HouseCutKey: EnvironmentKey { static let defaultValue: Double? = nil }

extension EnvironmentValues {
    /// The complete stage's roof cut on `RentalTileHouse`: nil draws no cut; 0...1 is the cut's opacity
    /// while the small win's porch roof is in the air (`LogRecordCard`).
    var houseCut: Double? {
        get { self[HouseCutKey.self] }
        set { self[HouseCutKey.self] = newValue }
    }
}

extension RentalTileHouse {
    /// Where the still sits in a tile frame of `size`: its square side and its centre. Shared with
    /// `RentalTilePiece`, whose layers are registered to the same still, so the two cannot drift.
    static func placement(in size: CGSize) -> (side: CGFloat, center: CGPoint) {
        let side = size.width * scale
        return (side, CGPoint(x: size.width / 2 - side * (art.centerX - 0.5),
                              y: size.height - side * (art.bottom - 0.5)))
    }

    /// Night only (standard §H.4 `backlight`, the Today night page's recipe at the tile's art side):
    /// a cool light behind the lot, 0.50 → 0 inside 0.88 × side, plus a rim ellipse 0.34 → 0, both
    /// times `strength`. Roofed stages take the hero's 1.0; the framing stages draw none (any glow
    /// behind pale wood only lowers its contrast). Light mode draws none. The glow lights the tile
    /// around the house, not the house, so readability comes from `nightExposure`, not from here.
    static func backlightStrength(_ stage: CraftStage) -> Double { stage.isFraming ? 0 : 1.0 }

    /// Night only: the share of the unlit still added back onto the house (plus-lighter), an
    /// exposure lift of the house's own pixels. The unlit still is used in both states, so walls
    /// match lit and unlit and the lit windows keep their glow. Captured p99 art contrast on the
    /// #141C3F tile went from 2.10–2.12 (roofed, unlit) and 2.48–2.52 (framing) to ≥ 2.55
    /// (standard §1.4, gate rubric §6). Light mode adds none.
    static func nightExposure(_ stage: CraftStage) -> Double { stage.isFraming ? 0.12 : 0.30 }

    @ViewBuilder fileprivate func backlight(side: CGFloat, strength k: Double) -> some View {
        if dark, k > 0 {
            let glow = AdaptiveColors(colorScheme: colorScheme).backlight
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [glow.opacity(0.50 * k), glow.opacity(0.20 * k), glow.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: side * 0.44))
                    .frame(width: side * 0.88, height: side * 0.88)
                    .offset(y: side * 0.03)
                Circle()
                    .fill(RadialGradient(colors: [glow.opacity(0.34 * k), glow.opacity(0)],
                                         center: .center, startRadius: 0, endRadius: side * 0.46))
                    .frame(width: side * 0.92, height: side * 0.92)
                    .scaleEffect(y: 0.34)
                    .offset(y: side * 0.31)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
        }
    }

    /// The hero's night ambient lift for the stages without a moon rim (`CraftHouseView.nightLift`).
    fileprivate static func nightLift(_ stage: CraftStage) -> Double { CraftHouseView.nightLift(stage) }
}

struct RentalGallery: View {
    let tiles: [RentalTileModel]
    var open: (UUID) -> Void
    var edit: (UUID) -> Void
    var delete: (UUID) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    static let spacing: CGFloat = 20

    var body: some View {
        let columns = typeSize >= .xxLarge
            ? [GridItem(.flexible())]
            : [GridItem(.flexible(), spacing: Self.spacing), GridItem(.flexible())]
        LazyVGrid(columns: columns, alignment: .leading, spacing: Self.spacing) {
            ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                RentalTile(tile: tile) { open(tile.id) }
                    .contextMenu {
                        Button(RentalsText.open, systemImage: "house") { open(tile.id) }
                        Button(RentalsText.edit, systemImage: "pencil") { edit(tile.id) }
                        Button(RentalsText.delete, systemImage: "trash", role: .destructive) { delete(tile.id) }
                    }
                    .accessibilityAction(named: Text(RentalsText.edit)) { edit(tile.id) }
                    .accessibilityAction(named: Text(RentalsText.delete)) { delete(tile.id) }
                    .accessibilityIdentifier("properties.tile.\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("properties.gallery")
    }
}

struct RentalTile: View {
    let tile: RentalTileModel
    var action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    private var paceInk: Color {
        switch tile.pace.tone {
        case .positive: return colors.positive
        case .behind: return colors.behind
        case .neutral: return colors.textSecondary
        }
    }

    var body: some View {
        Button(action: action) {
            layout
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(colors.backgroundSecondary, in: shape)
                .overlay {
                    if colorScheme == .dark { shape.strokeBorder(colors.border, lineWidth: LHMetrics.hairline) }
                }
                .contentShape(shape)
        }
        .buttonStyle(LHButton.press)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tile.spoken)
        .accessibilityAddTraits(.isButton)
        .hoverEffect(.highlight)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: LHMetrics.cardRadius, style: .continuous) }

    @ViewBuilder private var layout: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                house.frame(width: 160)
                words
            }
        } else if typeSize >= .xxLarge {
            HStack(alignment: .center, spacing: 16) {
                house.frame(width: 128)
                words
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                house
                words
                Spacer(minLength: 0)
            }
        }
    }

    private var house: some View { RentalTileHouse(stage: tile.row.stage, lit: tile.row.lit) }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tile.row.name)
                .font(.headline)
                .foregroundStyle(colors.textPrimary)
            Text(tile.hoursLine)
                .font(.subheadline.monospacedDigit())
                .fontDesign(.rounded)
                .foregroundStyle(colors.textSecondary)
            Text(tile.pace.text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(paceInk)
        }
        .multilineTextAlignment(.leading)
    }
}

// MARK: - RentalTilePiece (Log time v2 Beam: the small win's timber piece)
//
// One piece of the rental's own house slides into its place on the tile still (art:
// Assets.xcassets/Craft/craft_piece_<stage>[-shadow], registered to `craft_<stage>-unlit`;
// timber-piece INTEGRATION.md). Drawn over a `RentalTileHouse` of the same frame:
//   - the piece slides from its start offset along its wall's normal (the rafter drops) to rest,
//     `AppAnimation.flow`, fading in over the first 0.12 s;
//   - the shadow layer fades in 0.15 s later (0.15 s ease-out), so it lands as the piece settles;
//   - Reduce Motion: no offset, both layers crossfade in (`AppAnimation.reduced`);
//   - dark: the still's night exposure (brightness lift + plus-lighter self-add), no backlight.
// It is a reward overlay, not a state: the still is the truth the next time the card shows.

struct RentalTilePiece: View {
    let stage: CraftStage
    /// The piece has landed (the small win's `winCounted`).
    let landed: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var dark: Bool { colorScheme == .dark }

    /// The start offset as a fraction of the still's side (INTEGRATION.md round 2 §4): each piece
    /// drops from above, about 12pt at the 132pt card; framing keeps its 9pt rafter.
    static func startOffset(_ stage: CraftStage) -> CGVector {
        switch stage {
        case .started: return CGVector(dx: 0.0005, dy: -0.0872)
        case .frame70: return CGVector(dx: -0.0039, dy: -0.0870)
        case .framing: return CGVector(dx: -0.0010, dy: -0.0646)
        case .half: return CGVector(dx: -0.0004, dy: -0.0873)
        case .complete: return CGVector(dx: 0.0029, dy: -0.0871)
        }
    }

    /// The complete stage's extra layers (§7): the still's roof, cut out while the porch roof is in
    /// the air, and the house without that roof painted over the cut.
    static let completeCut = "craft_piece_complete-cut"
    static let completeGap = "craft_piece_complete-gap"

    static func assetName(_ stage: CraftStage, shadow: Bool) -> String {
        "craft_piece_" + stage.rawValue.dropFirst("craft_".count) + (shadow ? "-shadow" : "")
    }

    var body: some View {
        Color.clear
            .aspectRatio(1 / RentalTileHouse.heightRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    let (side, center) = RentalTileHouse.placement(in: geo.size)
                    let start = Self.startOffset(stage)
                    ZStack {
                        if stage == .complete && !reduceMotion {
                            // The house without its porch roof, over the cut still, until the roof lands (§7).
                            layer(Self.completeGap, side: side)
                                .opacity(landed ? 0 : 1)
                                .animation(.easeOut(duration: 0.15).delay(0.15), value: landed)
                        }
                        layer(Self.assetName(stage, shadow: true), side: side)
                            .opacity(landed ? 1 : 0)
                            .animation(reduceMotion ? AppAnimation.reduced : .easeOut(duration: 0.15).delay(0.15), value: landed)
                        layer(Self.assetName(stage, shadow: false), side: side)
                            // Night: the porch roof is dark shingle on a dark house, so in flight it
                            // catches the light and settles to the still's exposure as it lands
                            // (gate r3: it read 1.1-1.4:1 against its surround). The cut is unchanged.
                            .brightness(flightLift)
                            .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.flow, value: landed)
                            .offset(x: landed || reduceMotion ? 0 : start.dx * side,
                                    y: landed || reduceMotion ? 0 : start.dy * side)
                            .animation(reduceMotion ? nil : AppAnimation.flow, value: landed)
                            .opacity(landed ? 1 : 0)
                            .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.feedback, value: landed)
                    }
                    .position(center)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Extra exposure on the piece while it is in the air: the complete stage in dark only.
    static let completeNightFlightLift = 0.32
    private var flightLift: Double {
        stage == .complete && dark && !landed && !reduceMotion ? Self.completeNightFlightLift : 0
    }

    /// One layer with the still's night treatment.
    private func layer(_ name: String, side: CGFloat) -> some View {
        ZStack {
            Image(name).resizable().interpolation(.high).scaledToFit()
                .brightness(dark ? RentalTileHouse.nightLift(stage) : 0)
            if dark {
                Image(name).resizable().interpolation(.high).scaledToFit()
                    .opacity(RentalTileHouse.nightExposure(stage))
                    .blendMode(.plusLighter)
            }
        }
        .frame(width: side, height: side)
    }
}
