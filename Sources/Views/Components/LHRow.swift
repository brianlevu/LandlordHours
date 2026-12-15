import SwiftUI

// MARK: - LHRow (standard §1.3–§1.6) and LHRowGroup
//
// One grid for every row, in every band (§1.27 "Row grammar"):
//   insets 16 / 10, minHeight 56, leading slot 22 (control) or 36 / 44 (ornament), 12 gap,
//   title `.body` (semibold in decision rows), one meta line `.subheadline` `textSecondary`,
//   trailing value `.subheadline.semibold` rounded tabular. Heights 56–88 at default (D1).
//
//   LHRow.Action  the confirm item (Today To confirm, Inbox). Leading 22pt circle in a 44 frame;
//                 the row tap opens the sheet; system `.swipeActions` only, applied by the caller in
//                 its `List` (§1.3a). No button inside the row other than the control.
//   LHRow.Browse  Records, Rentals, Learn, picker lists: one ornament (36 tile, 44 house thumbnail
//                 or an SF glyph in a 36 wash tile), title + meta, trailing value + chevron.
//   LHRow.Value   pickers inside sheets and forms: label left, value + chevron right, on an inner
//                 surface (radius 12, backgroundTertiary), minHeight 56.
//   LHRow.Toggle  min 44, label + optional one-line subtitle, system Toggle tinted `action`.
//
// Rows live in one grouped container: an inset-grouped `List` section (the system draws the card
// and clips swipe backgrounds), or `LHRowGroup` where a List cannot be used (a fixed number of rows
// inside a page). Never a card per row (§1.1).

enum LHRow {
    /// The divider inset for rows with the 22pt control: 16 + 22 + 12.
    static let actionDividerInset: CGFloat = 50
    /// At AX the control sits on the last line and the text starts at the row inset, so the divider
    /// starts there too.
    static func actionDividerInset(ax: Bool) -> CGFloat { ax ? insets.leading : actionDividerInset }
    /// The divider inset for rows with a 36pt ornament: 16 + 36 + 12.
    static let browseDividerInset: CGFloat = 64
    /// Row content insets.
    static let insets = EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
}

// MARK: - Action

extension LHRow {
    struct Action: View {
        /// What the leading control shows.
        enum Control: Equatable {
            /// Empty circle: tap confirms (`canQuickLog`) or opens the sheet.
            case open
            /// Filled `positive` with a checkmark (motion `rowConfirm`).
            case confirmed
        }

        let title: String
        /// SF Symbol for the source (`calendar`, `checklist`), drawn in the meta line.
        var sourceSymbol: String? = nil
        /// Time range and other meta text ("12–2"). The date belongs to the day header, never here.
        var meta: String? = nil
        /// At most one tag (category or a status tag that replaces it).
        var tag: LHTag? = nil
        /// Hours, nil when unknown: nothing at the trailing edge (a lone "—" read as a stray mark);
        /// at AX sizes the words "No hours" unless the tag already says so.
        var hours: Double?
        /// The row's tag already says the hours are missing ("Needs hours"): at AX sizes the hours
        /// line is left out instead of repeating it.
        var hoursMissingInTag = false
        var control: Control = .open
        /// "Confirm 2 hours" / "Review and confirm".
        var controlLabel: String
        var onControl: () -> Void
        var onOpen: (() -> Void)? = nil
        var identifier: String? = nil

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.dynamicTypeSize) private var typeSize
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @ScaledMetric(relativeTo: .body) private var circle: CGFloat = 22
        @ScaledMetric(relativeTo: .body) private var titleLine: CGFloat = 22
        private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
        private var ax: Bool { typeSize.isAccessibilitySize }
        private var tapPad: CGFloat { max(0, (LHMetrics.minTap - circle) / 2) }

        init(title: String, sourceSymbol: String? = nil, meta: String? = nil, tag: LHTag? = nil, hours: Double?,
             hoursMissingInTag: Bool = false, control: Control = .open, controlLabel: String, onControl: @escaping () -> Void,
             onOpen: (() -> Void)? = nil, identifier: String? = nil) {
            self.title = title
            self.sourceSymbol = sourceSymbol
            self.meta = meta
            self.tag = tag
            self.hours = hours
            self.hoursMissingInTag = hoursMissingInTag
            self.control = control
            self.controlLabel = controlLabel
            self.onControl = onControl
            self.onOpen = onOpen
            self.identifier = identifier
        }

        var body: some View {
            HStack(alignment: .top, spacing: 12) {
                if !ax { controlButton }
                Group {
                    if ax {
                        // At AX the circle drops to the last line, beside the tag and the hours, and the
                        // text takes the full row width (the §1.6 toggle rule; D2: a long sentence's row
                        // stays under 45% at AX3). Tag and hours share that line when they fit.
                        VStack(alignment: .leading, spacing: 4) {
                            titleText(lines: nil)
                            metaText(lines: nil)
                            let showsHours = !(hours == nil && hoursMissingInTag)
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .center, spacing: 12) {
                                    controlButton
                                    tagView
                                    if showsHours { hoursText }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(alignment: .center, spacing: 12) { controlButton; tagView }
                                    if showsHours { hoursText }
                                }
                            }
                        }
                    } else {
                        // Row budget (D1, ≤ 88pt): title, meta and tag take at most three lines. When the
                        // tag fits beside the meta the title may use two lines; when the tag must go under
                        // the meta, the title keeps one line below XXL (a long sentence from Siri, Share or
                        // an assistant). At XXL the title keeps two lines rather than truncate.
                        ViewThatFits(in: .horizontal) {
                            VStack(alignment: .leading, spacing: 2) {
                                titleText(lines: 2)
                                if sourceSymbol != nil || meta != nil || tag != nil {
                                    HStack(spacing: 6) { metaText(lines: 1); tagView }
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                titleText(lines: tag != nil && typeSize < .xxLarge ? 1 : 2)
                                VStack(alignment: .leading, spacing: 4) { metaText(lines: 2); tagView }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !ax && hours != nil { hoursText.padding(.top, 2) }
            }
            .padding(LHRow.insets)
            .frame(minHeight: LHMetrics.rowMinHeight)
            .contentShape(Rectangle())
            .onTapGesture { onOpen?() }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: controlLabel, onControl)
            .modifier(OptionalIdentifier(identifier: identifier))
        }

        private var controlButton: some View {
            Button(action: onControl) {
                ZStack {
                    Circle().strokeBorder(control == .confirmed ? colors.positive : colors.textTertiary, lineWidth: 1.5)
                    Circle().fill(colors.positive).opacity(control == .confirmed ? 1 : 0)
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(colors.onAction)
                        .opacity(control == .confirmed ? 1 : 0)
                }
                .frame(width: circle, height: circle)
                .frame(height: max(circle, titleLine))
                // A 44pt tap frame around the 22pt glyph without widening the row's grid.
                .padding(tapPad)
                .contentShape(Rectangle())
                .padding(-tapPad)
                .animation(reduceMotion ? AppAnimation.reduced : AppAnimation.feedback, value: control)
            }
            .buttonStyle(.borderless)
            .sensoryFeedback(.success, trigger: control) { _, new in new == .confirmed }
            .accessibilityLabel(controlLabel)
        }

        /// The title wraps inside the row; its ideal width is zero so `ViewThatFits` measures only
        /// whether the meta and tag fit on one line.
        private func titleText(lines: Int?) -> some View {
            Text(title).lhWholeWordAtAX(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(colors.textPrimary)
                .lineLimit(lines)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }

        // Below AX, `body` puts the tag beside the meta when it fits, else under it (XXL truncated
        // "From Siri · Oct 16, 3:00"). At AX the meta wraps freely and the tag sits by the hours.

        @ViewBuilder private var tagView: some View {
            if let tag { tag }
        }

        @ViewBuilder private func metaText(lines: Int?) -> some View {
            if ax, let sourceSymbol, let meta {
                // At AX the glyph flows inline with the text, so "From Claude · 8:42" wraps as one
                // run instead of beside a glyph column. VoiceOver reads only the text.
                Text("\(Image(systemName: sourceSymbol)) \(meta)")
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
                    .lineLimit(lines)
                    .accessibilityLabel(meta)
            } else if sourceSymbol != nil || meta != nil {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    // The row's label names the source; the glyph alone would be read as its system
                    // name ("square.and.arrow.down" is "Download").
                    if let sourceSymbol { Image(systemName: sourceSymbol).accessibilityHidden(true) }
                    if let meta { Text(meta) }
                }
                .font(.subheadline)
                .foregroundStyle(colors.textSecondary)
                .lineLimit(lines)
            }
        }

        private var hoursText: some View {
            Text(ax && hours == nil
                 ? String(localized: "row.noHours", defaultValue: "No hours", table: "Foundations")
                 : LHFormat.hours(hours))
                .font(.subheadline.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(hours == nil ? colors.textTertiary : colors.textPrimary)
                .lineLimit(1)
                .layoutPriority(2)
                .contentTransition(.numericText())
        }
    }
}

// MARK: - Browse

extension LHRow {
    struct Browse<Leading: View>: View {
        let title: String
        var meta: String? = nil
        var value: String? = nil
        var showsChevron = true
        /// The meta is a sentence the person needs whole (an answer's explanation, what an export
        /// holds): it wraps at every size instead of taking one line. Labels and dates keep the cap.
        var wrapsMeta = false
        var action: (() -> Void)? = nil
        @ViewBuilder var leading: Leading

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.dynamicTypeSize) private var typeSize
        private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

        init(title: String, meta: String? = nil, value: String? = nil, showsChevron: Bool = true,
             wrapsMeta: Bool = false, action: (() -> Void)? = nil, @ViewBuilder leading: () -> Leading) {
            self.title = title
            self.meta = meta
            self.value = value
            self.showsChevron = showsChevron
            self.wrapsMeta = wrapsMeta
            self.action = action
            self.leading = leading()
        }

        var body: some View {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(LHButton.press)
            } else {
                content
            }
        }

        private var ax: Bool { typeSize.isAccessibilitySize }

        /// Owner ruling 2026-10-27: below AX the title wraps to 2 lines (D7); at AX it never truncates.
        /// The meta takes a second line from XXL so a date is never cut; at AX it is unlimited.
        private var content: some View {
            HStack(alignment: ax ? .top : .center, spacing: 12) {
                leading
                VStack(alignment: .leading, spacing: ax ? 4 : 2) {
                    Text(title).lhWholeWordAtAX(title)
                        .font(.body)
                        .foregroundStyle(colors.textPrimary)
                        .lineLimit(ax ? nil : 2)
                    if let meta {
                        Text(meta)
                            .font(.subheadline)
                            .foregroundStyle(colors.textSecondary)
                            .lineLimit(ax || wrapsMeta ? nil : (typeSize >= .xxLarge ? 2 : 1))
                    }
                    // At AX the value drops under the label so it never narrows it ("sug-/gesting").
                    if ax, let value { valueText(value) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !ax, let value { valueText(value).layoutPriority(1) }
                // At AX the chevron is dropped: it frees about 23pt (chevron + 12 gap) for the label,
                // which is what made "Notifica-/tions" break mid-word (Brian, 2026-10-27).
                if showsChevron && !ax {
                    LHChevron()
                }
            }
            .padding(LHRow.insets)
            .frame(minHeight: LHMetrics.rowMinHeight)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }

        private func valueText(_ value: String) -> some View {
            Text(value)
                .font(.subheadline)
                .fontDesign(.rounded)
                .monospacedDigit()
                // At AX the value is its own line: 4pt more air above it and semibold primary ink, so
                // "Things you asked us to stop suggesting / None" never reads as one sentence.
                .fontWeight(ax ? .semibold : nil)
                .foregroundStyle(ax ? colors.textPrimary : colors.textSecondary)
                .padding(.top, ax ? 4 : 0)
                .lineLimit(ax ? nil : 1)
        }
    }
}

extension LHRow.Browse where Leading == LHRowGlyph {
    /// A browse row with an SF glyph in a 36 wash tile.
    init(title: String, meta: String? = nil, value: String? = nil, systemImage: String, tint: LHRowGlyph.Tint = .action,
         showsChevron: Bool = true, wrapsMeta: Bool = false, action: (() -> Void)? = nil) {
        self.init(title: title, meta: meta, value: value, showsChevron: showsChevron, wrapsMeta: wrapsMeta, action: action) {
            LHRowGlyph(systemImage: systemImage, tint: tint)
        }
    }
}

/// The one disclosure chevron (standard §1.4): `chevron.right`, `.footnote.semibold`, the `chevron`
/// token (`textSecondary`, 7.5:1 light / 8.9:1 dark; a UI glyph needs 3:1). Never `textTertiary`, never a
/// system grey: the stock List disclosure measured 1.72:1 (#C5C5C7 on white). Hidden from VoiceOver.
struct LHChevron: View {
    var systemName = "chevron.right"
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(systemName: systemName)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(AdaptiveColors(colorScheme: colorScheme).chevron)
            .accessibilityHidden(true)
    }
}

/// An SF glyph in a 36pt wash tile (radius 12): the browse row's leading slot outside Records and
/// Rentals.
struct LHRowGlyph: View {
    enum Tint: Equatable { case action, positive, caution, informational, neutral, destructive }
    let systemImage: String
    var tint: Tint = .action

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    private var pair: (Color, Color) {
        switch tint {
        case .action: return (colors.action, colors.actionSurface)
        case .positive: return (colors.positive, colors.positiveSurface)
        case .caution: return (colors.caution, colors.cautionSurface)
        case .informational: return (colors.informational, colors.informationalSurface)
        case .neutral: return (colors.textSecondary, colors.backgroundTertiary)
        case .destructive: return (colors.destructive, colors.destructiveSurface)
        }
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(pair.0)
            .frame(width: side, height: side)
            .background(pair.1, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Value

extension LHRow {
    struct Value: View {
        enum Accessory: Equatable {
            /// Opens a sheet (≥ 6 options): `chevron.right`.
            case disclosure
            /// A `Menu` (≤ 5 options): `chevron.up.chevron.down`.
            case menu
            case none
        }

        let label: String
        let value: String
        var accessory: Accessory = .disclosure
        var action: (() -> Void)? = nil

        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.dynamicTypeSize) private var typeSize
        private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

        init(_ label: String, value: String, accessory: Accessory = .disclosure, action: (() -> Void)? = nil) {
            self.label = label
            self.value = value
            self.accessory = accessory
            self.action = action
        }

        var body: some View {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(LHButton.press)
            } else {
                content
            }
        }

        /// The row's face, for use as a `Menu` label.
        var content: some View {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                      : AnyLayout(HStackLayout(spacing: 12))
            return layout {
                Text(label).lhWholeWordAtAX(label)
                    .font(.body)
                    .foregroundStyle(colors.textPrimary)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                HStack(spacing: 6) {
                    // §1.4: at AX the value drops under the label and lines up with it, leading; a
                    // trailing-aligned wrap read as a staircase ("Oak Street" 9pt in, "Duplex" 92pt in).
                    Text(value)
                        .font(.body)
                        .foregroundStyle(colors.textSecondary)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                    switch accessory {
                    case .disclosure:
                        LHChevron()
                    case .menu:
                        LHChevron(systemName: "chevron.up.chevron.down")
                    case .none:
                        EmptyView()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: LHMetrics.rowMinHeight, alignment: .leading)
            .background(colors.backgroundTertiary, in: RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: LHMetrics.innerRadius, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Toggle

extension LHRow {
    struct Toggle: View {
        let label: String
        var subtitle: String? = nil
        @Binding var isOn: Bool

        @Environment(\.colorScheme) private var colorScheme
        private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

        init(_ label: String, subtitle: String? = nil, isOn: Binding<Bool>) {
            self.label = label
            self.subtitle = subtitle
            self._isOn = isOn
        }

        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            if typeSize.isAccessibilitySize {
                // At AX the switch drops under the words, so the label and subtitle get the whole row
                // width instead of a 60% column (a 7-line subtitle made one row 54% of the screen, D2).
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(label).lhWholeWordAtAX(label).font(.body).foregroundStyle(colors.textPrimary)
                        if let subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(colors.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SwiftUI.Toggle(isOn: $isOn) { Text(label) }
                        .labelsHidden()
                        .tint(colors.action)
                }
                .frame(minHeight: LHMetrics.minTap)
                .accessibilityElement(children: .combine)
            } else {
                SwiftUI.Toggle(isOn: $isOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).lhWholeWordAtAX(label).font(.body).foregroundStyle(colors.textPrimary)
                        if let subtitle {
                            Text(subtitle).font(.subheadline).foregroundStyle(colors.textSecondary)
                        }
                    }
                }
                .tint(colors.action)
                .frame(minHeight: LHMetrics.minTap)
            }
        }
    }
}

// MARK: - Grouped container

/// One grouped container for a fixed set of rows outside a `List`: `backgroundSecondary`, radius
/// 20 continuous; on the dusk/night page a 1pt `pageCardEdge`, elsewhere a hairline in dark only.
/// Put `LHDivider(leadingInset:)` between rows.
struct LHRowGroup<Content: View>: View {
    var onPage = false
    @ViewBuilder var content: Content

    @Environment(\.colorScheme) private var colorScheme
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }

    init(onPage: Bool = false, @ViewBuilder content: () -> Content) {
        self.onPage = onPage
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LHMetrics.cardRadius, style: .continuous)
        VStack(spacing: 0) { content }
            .background(colors.backgroundSecondary, in: shape)
            .overlay {
                if onPage {
                    shape.strokeBorder(colors.pageCardEdge, lineWidth: 1)
                } else if colorScheme == .dark {
                    shape.strokeBorder(colors.border, lineWidth: LHMetrics.hairline)
                }
            }
    }
}

// MARK: - Helpers

struct OptionalIdentifier: ViewModifier {
    let identifier: String?
    func body(content: Content) -> some View {
        if let identifier { content.accessibilityIdentifier(identifier) } else { content }
    }
}
