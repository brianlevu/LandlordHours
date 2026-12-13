import SwiftUI

// MARK: - LHDurationNumerals and LHDurationBeam (standard §1.28, Log time v2 "Beam", round-4 values)
//
// Promoted from the approved design sandbox (design/log-time-v2 @ 34ba73de, LogV2R3Components).
//
//   LHDurationNumerals  the duration in the hero numeral (§1.14 amendment: Fraunces 600 tabular, 84 at
//                       default, 54 at AX) with SF unit letters: "1 h 30 m". Unset = "0 h 00 m" in the
//                       quiet ink, so the space never collapses and the question reads "fill this in".
//   LHDurationBeam      a timber beam on a blueprint ruler, centred under the numerals at the card's
//                       full inner width and clipped to it, with 10% edge fades. 24pt per 15 minutes
//                       (1h = 96pt). Drag sideways: timber is built, the dashed drafting outline is
//                       not yet. Snaps to 15 minutes with a selection haptic per step; VoiceOver
//                       adjusts ±15 minutes. The 3pt `action` reading line spans the ticks and the beam
//                       only, so an hour label is never under it. Height 80 at default; it grows
//                       with the label's text size so the labels stay clear of the line.
//
// The arithmetic is in `LHDurationMath` (unit-tested). Labels are passed in by the caller so the
// strings live in the caller's String Catalog table.

enum LHDurationMath {
    /// One step: 15 minutes.
    static let step: Double = 0.25
    /// Production's range (`LogForm.maxHours`): 0–24h.
    static let maxHours: Double = 24
    /// 24pt per 15 minutes (round 4).
    static let pointsPerQuarter: CGFloat = 24
    static var pointsPerHour: CGFloat { pointsPerQuarter * 4 }

    /// Snaps to the nearest 15 minutes, clamped to 0…`max`.
    static func snap(_ hours: Double, max: Double = maxHours) -> Double {
        guard hours.isFinite else { return 0 }
        return Swift.min(Swift.max(0, (hours / step).rounded() * step), max)
    }

    /// One adjustable-action step (±15 minutes), clamped.
    static func stepped(_ hours: Double, up: Bool, max: Double = maxHours) -> Double {
        snap(hours + (up ? step : -step), max: max)
    }

    /// The value under the reading line after a drag of `translation` points that began at `start`
    /// hours. Dragging left builds (the ruler moves left under the fixed line).
    static func dragged(from start: Double, translation: CGFloat, max: Double = maxHours) -> Double {
        snap(start - Double(translation / pointsPerHour), max: max)
    }
}

// MARK: Numerals

struct LHDurationNumerals: View {
    /// nil = not set yet ("0 h 00 m" in the quiet ink).
    var hours: Double?
    /// 84 at default (the hero numeral); 56 while "Which rental?" holds the space.
    var size: CGFloat = 84
    /// "Time not set" (spoken when `hours` is nil).
    var notSetLabel: String
    /// Spoken value, e.g. "1 hour 30 minutes".
    var spokenValue: String

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    /// 54 at accessibility sizes, as the Today numeral does (§1.14).
    private var numeralSize: CGFloat { typeSize.isAccessibilitySize ? min(size, 54) : size }

    var body: some View {
        let total = hours.map { Int(($0 * 60).rounded()) }
        let ink = total == nil ? colors.textTertiary : colors.textPrimary
        let unitInk = total == nil ? colors.textTertiary : colors.textSecondary
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(verbatim: "\((total ?? 0) / 60)")
                .font(LHFont.heroNumeral(size: numeralSize))
                .foregroundStyle(ink)
                .contentTransition(.numericText(value: Double((total ?? 0) / 60)))
            Text(verbatim: "h").font(.title2.weight(.medium)).foregroundStyle(unitInk)
            Text(verbatim: String(format: "%02d", (total ?? 0) % 60))
                .font(LHFont.heroNumeral(size: numeralSize))
                .foregroundStyle(ink)
                .contentTransition(.numericText(value: Double((total ?? 0) % 60)))
                .padding(.leading, 6)
            Text(verbatim: "m").font(.title2.weight(.medium)).foregroundStyle(unitInk)
        }
        .tracking(-1.5)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .animation(reduceMotion ? nil : AppAnimation.standard, value: total)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total == nil ? notSetLabel : spokenValue)
    }
}

// MARK: Beam

struct LHDurationBeam: View {
    var hours: Double
    var maxHours: Double = LHDurationMath.maxHours
    /// "Time" (the control's name for VoiceOver).
    var label: String
    /// The spoken value ("1 hour").
    var spokenValue: String
    var onChange: (Double) -> Void
    /// A drag ended (for analytics: drags and the final step).
    var onDragEnded: (Double) -> Void = { _ in }

    @State private var dragStart: Double?
    @Environment(\.colorScheme) private var colorScheme
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    /// The hour labels' line height; the ruler grows with it so the labels never meet the line.
    @ScaledMetric(relativeTo: .caption) private var labelLine: CGFloat = 16

    // Vertical layout: ticks 4–18, beam 20–46, reading line 0–52 (ticks and beam only), labels below.
    private static let beamY: CGFloat = 20, beamH: CGFloat = 26, lineH: CGFloat = 52
    /// Round 4: 80pt tall at the default text size.
    static let height: CGFloat = 80

    private var labelY: CGFloat { Self.lineH + 6 + labelLine / 2 }
    private var totalHeight: CGFloat { max(Self.height, Self.lineH + 10 + labelLine) }

    var body: some View {
        GeometryReader { geo in
            let cx = geo.size.width / 2
            let perHour = LHDurationMath.pointsPerHour
            let origin = cx - CGFloat(hours) * perHour
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    let full = CGRect(x: origin, y: Self.beamY, width: CGFloat(maxHours) * perHour, height: Self.beamH)
                    ctx.stroke(Path(roundedRect: full, cornerRadius: LHMetrics.tagRadius), with: .color(colors.drafting),
                               style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    let built = CGRect(x: origin, y: Self.beamY, width: CGFloat(hours) * perHour, height: Self.beamH)
                    if built.width > 0 {
                        ctx.fill(Path(roundedRect: built, cornerRadius: LHMetrics.tagRadius), with: .color(colors.timber))
                        for gy in [Self.beamY + 9, Self.beamY + 17] where built.width > 12 {
                            var p = Path()
                            p.move(to: CGPoint(x: built.minX + 6, y: gy))
                            p.addLine(to: CGPoint(x: built.maxX - 6, y: gy))
                            ctx.stroke(p, with: .color(colors.timberInk.opacity(0.28)), lineWidth: 1)
                        }
                    }
                    for q in 0...Int(maxHours * 4) {
                        let x = origin + CGFloat(q) * LHDurationMath.pointsPerQuarter
                        guard x > -20, x < size.width + 20 else { continue }
                        let hour = q % 4 == 0
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: Self.beamY - (hour ? 16 : 8)))
                        p.addLine(to: CGPoint(x: x, y: Self.beamY - 2))
                        ctx.stroke(p, with: .color(colors.draftingInk.opacity(hour ? 1 : 0.6)), lineWidth: hour ? 1.5 : 1)
                        if hour {
                            let text = q == 0 ? "0" : "\(q / 4)h"
                            ctx.draw(Text(verbatim: text).font(.caption).foregroundStyle(colors.textSecondary),
                                     at: CGPoint(x: x, y: labelY), anchor: .center)
                        }
                    }
                }
                // The reading line spans the ticks and the beam only; the labels stay clear of it.
                Capsule().fill(colors.action).frame(width: 3, height: Self.lineH).position(x: cx, y: Self.lineH / 2)
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.caption2)
                    .imageScale(.small)
                    .foregroundStyle(colors.action)
                    .position(x: cx, y: 1)
                    .accessibilityHidden(true)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                         .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
        }
        .frame(height: totalHeight)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { value in
                if dragStart == nil { dragStart = hours }
                let snapped = LHDurationMath.dragged(from: dragStart ?? hours, translation: value.translation.width, max: maxHours)
                if snapped != hours { onChange(snapped) }
            }
            .onEnded { _ in
                dragStart = nil
                onDragEnded(hours)
            })
        .sensoryFeedback(.selection, trigger: hours)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { direction in
            onChange(LHDurationMath.stepped(hours, up: direction == .increment, max: maxHours))
        }
    }
}
