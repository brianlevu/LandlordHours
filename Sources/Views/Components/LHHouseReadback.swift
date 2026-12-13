import SwiftUI

// MARK: - LHHouseReadback (standard §1.30, Log time v2 "Beam")
//
// The rental's own house as the record card's object, on the production Rentals tile recipe
// (`RentalTileHouse`: the transparent still, night exposure and the backlight in dark).
//   - Before Log: the house as it stands, windows dark. When this log would cross a stage, the next
//     stage is drafted behind it (its still × `drafting` at 60%).
//   - On Log (`celebrating`): a crossed stage swaps with `stageFade` (opacity + 0.97 → 1), and the lit
//     still fades over the unlit one (`windows` 0.40) after `windowsDelay`.
//   - Reduce Motion: crossfades only.
// It only ever shows the rental's own stage.

struct LHHouseReadback: View {
    let before: CraftStage
    let after: CraftStage
    var celebrating = false
    /// Seconds after `celebrating` turns on before the windows light (the moment uses 0.25).
    var windowsDelay: Double = 0.25
    var width: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cardNightLift = 0.09

    var crosses: Bool { before != after }
    private var shown: CraftStage { celebrating && crosses ? after : before }

    var body: some View {
        ZStack {
            if crosses && !celebrating {
                // What this log adds, drafted behind the house as it is.
                RentalTileHouse(stage: after, lit: false)
                    .colorMultiply(AdaptiveColors(colorScheme: colorScheme).drafting)
                    .opacity(0.6)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            ZStack {
                RentalTileHouse(stage: shown, lit: false)
                RentalTileHouse(stage: shown, lit: true)
                    .opacity(celebrating ? 1 : 0)
                    .animation(reduceMotion ? AppAnimation.windowsReduced : AppAnimation.windows.delay(windowsDelay),
                               value: celebrating)
            }
            .id(shown)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: CraftMotion.stageFadeStartScale)))
        }
        .frame(width: width)
        // The card is a lighter navy than the Rentals page the tile recipe was tuned on: lift the
        // night exposure a step so the house reads as a house, not a smudge (gate r1, dark).
        .brightness(colorScheme == .dark ? Self.cardNightLift : 0)
        .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.stageFade, value: shown)
        .accessibilityElement()
        .accessibilityLabel(CraftHouseView.accessibilityLabel(stage: shown, lit: celebrating))
    }
}
