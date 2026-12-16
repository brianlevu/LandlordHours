import SwiftUI
import UIKit

// MARK: - Screen scaffolds (standard §S "Screen anatomy")
//
// The third layer of the design system: tokens → components → **screen scaffolds**. A screen never
// builds its own title, top inset, title-to-content gap or gutters; it supplies its scroll container
// (a `List` or a `ScrollView`) and calls one scaffold:
//
//   .lhTabScreen(title, subtitle:, back:, onPage:, accessory:, trailing:)  tab roots, collection roots
//   .lhDetailScreen(title, subtitle:, back:, trailing:)                    a pushed screen about one item
//   .lhSheetScreen(title, subtitle:, onClose:, background:)                task sheets; `LHSheet` too
//
// Tabs and details (Things-style, owner's pick 2026-10-27): the header sits at rest on one baseline
// and scrolls away with the content; once the title has left, a compact bar with the title in
// `.headline` (and the back and trailing actions) fades in over a material. At rest the layout is
// identical on every tab: S2 (one baseline) and S3 (one gap under the last header baseline).
// Sheets: the header is pinned (the task owns the sheet), title Fraunces 28.

/// The numbers every scaffold uses (standard §S).
enum LHScreenAnatomy {
    /// Tab roots and collection roots.
    static let titleSize: CGFloat = 34
    /// Task sheets (Fraunces' floor is 28).
    static let sheetTitleSize: CGFloat = 28
    /// The title row's top, under the safe area (tabs, details) or the grabber (sheets).
    static let headerTopInset: CGFloat = 8
    static let sheetHeaderTopInset: CGFloat = 16
    /// The title row's height: a 44pt action centres on it, so the title never moves.
    static let titleRowHeight: CGFloat = 44
    /// From the header's bottom padding edge to the first content (the scroll content's top margin).
    static let headerToContent: CGFloat = 16
    /// Height a hero screen gives up to the header (title row + accessory row) when it sizes its art
    /// from the window (§H.1 H1 is a share of the height left under the header).
    static let heroHeaderAllowance: CGFloat = 200
    /// The compact bar shows once the content has scrolled this far (the title row has left).
    static var compactThreshold: CGFloat { headerTopInset + titleRowHeight - 8 }
}

/// A back action for a pushed screen. A struct, not a bare closure, so a trailing `{ … }` after
/// `.lhTabScreen(…)` can never bind to it by accident.
struct LHBackAction {
    var label: String? = nil
    var identifier: String? = nil
    let action: () -> Void
}

// MARK: - The header

enum LHHeaderStyle: Equatable {
    /// Tab roots and collection roots: Fraunces 34/500.
    case collection
    /// A pushed screen about one item: SF `.title1.semibold` (§1.14).
    case detail
    /// Task sheets: Fraunces 28/500.
    case sheet

    var font: Font {
        switch self {
        case .collection: return LHFont.screenTitle(size: LHScreenAnatomy.titleSize)
        case .detail: return .title.weight(.semibold)
        case .sheet: return LHFont.screenTitle(size: LHScreenAnatomy.sheetTitleSize)
        }
    }

    /// The title's UIFont, for the baseline compensation (S3 is measured from the last baseline).
    var uiFont: UIFont {
        switch self {
        case .collection, .sheet:
            let size = self == .sheet ? LHScreenAnatomy.sheetTitleSize : LHScreenAnatomy.titleSize
            return UIFontMetrics(forTextStyle: .largeTitle)
                .scaledFont(for: LHFont.frauncesUIFont(size: size, weight: 500, opticalSize: size))
        case .detail:
            return UIFont.preferredFont(forTextStyle: .title1)
        }
    }
}

/// What kind of trailing action the header holds: a label action moves under the title at AX sizes
/// (a symbol stays on the title row).
private struct LHHeaderActionKindKey: PreferenceKey {
    static let defaultValue: LHHeaderAction.Kind? = nil
    static func reduce(value: inout LHHeaderAction.Kind?, nextValue: () -> LHHeaderAction.Kind?) {
        value = value ?? nextValue()
    }
}

struct LHScreenHeader<Accessory: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var style: LHHeaderStyle = .collection
    var back: LHBackAction? = nil
    /// A sheet about one item may lead its title row with its ornament (the confirm sheet's 56pt
    /// tool render, §H.5). Never on tabs.
    var leading: AnyView? = nil
    /// Lines the title may take below AX (detail and sheet styles). A sheet about something the user
    /// wrote (their own sentence) passes 3; AX sizes never cap it.
    var titleLines: Int = 2
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var trailing: Trailing

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var trailingKind: LHHeaderAction.Kind?
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    private var ax: Bool { typeSize.isAccessibilitySize }
    /// At AX sizes a label action ("Add rental") takes its own row under the title.
    private var trailingBelow: Bool { ax && trailingKind == .label }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // At AX sizes a leading ornament (the confirm sheet's tool) and the trailing action take
            // their own row above the title, so the title gets the full width and never breaks a word
            // inside itself (a 56pt tile and a 44pt close left "yester-/day" at AX3).
            if leadingAbove, let leading {
                HStack(alignment: .center, spacing: 8) {
                    // A detail screen's back button leads the row, before its tile.
                    backButton
                    leading
                    Spacer(minLength: 0)
                    if !trailingBelow { trailing }
                }
            }
            if ax && !leadingAbove && hasRowButtons {
                // At AX sizes the back and close/trailing circles grow with the text (137pt each at AX5),
                // which left a title 70pt wide ("Rep/ort/s", a sheet with no title at all). The title
                // keeps the row only when it fits there on one line; otherwise the buttons take their
                // own row above it and the title gets the full width (like `leadingAbove`).
                ViewThatFits(in: .horizontal) {
                    titleRow
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .center, spacing: 8) {
                            backButton
                            Spacer(minLength: 0)
                            if !trailingBelow { trailing }
                        }
                        titleText
                    }
                }
            } else {
                titleRow
            }
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(colors.textSecondary)
                    // One line at default; it wraps from xLarge so it is never cut (owner ruling 2026-10-27).
                    // Tabs and details: one line at default, wrapping from xLarge. Sheets: the subtitle says
                    // what the task is, so it wraps at every size.
                    .lineLimit(style == .sheet || typeSize >= .xLarge ? nil : 1)
                    .lhWrapsText()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            accessory
                .frame(maxWidth: .infinity, alignment: .leading)
            if trailingBelow {
                trailing
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onPreferenceChange(LHHeaderActionKindKey.self) { trailingKind = $0 }
        // A container, so a screen-level `.accessibilityIdentifier("….screen")` names the header, not
        // every control in it (the back and trailing actions keep their own identifiers).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.header")
        .padding(.horizontal, LHMetrics.gutter)
        .padding(.top, style == .sheet ? LHScreenAnatomy.sheetHeaderTopInset : LHScreenAnatomy.headerTopInset)
        .padding(.bottom, 8 + baselineCompensation)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var leadingAbove: Bool { ax && leading != nil }

    /// Whether the title row carries a back or a trailing button beside the title.
    private var hasRowButtons: Bool { back != nil || (!trailingBelow && Trailing.self != EmptyView.self) }

    @ViewBuilder private var backButton: some View {
        if let back {
            LHHeaderBackButton(back: back)
                .frame(maxHeight: ax ? nil : LHScreenAnatomy.titleRowHeight)
                .padding(.leading, -8)
        }
    }

    private var titleRow: some View {
        HStack(alignment: .center, spacing: 8) {
            if !leadingAbove { backButton }
            if !leadingAbove, let leading { leading }
            titleText
            if !trailingBelow && !leadingAbove {
                // S5: an action that grows with Dynamic Type never makes the row taller, so the
                // title's baseline holds at every size below AX.
                trailing
                    .frame(maxHeight: ax ? nil : LHScreenAnatomy.titleRowHeight)
            }
        }
        .frame(minHeight: LHScreenAnatomy.titleRowHeight)
    }

    private var titleText: some View {
        Text(title).lhWholeWordAtAX(title)
            .font(style.font)
            .foregroundStyle(colors.textPrimary)
            // A tab title is one line that shrinks before it breaks a word; detail and sheet titles
            // wrap to two lines instead (a sheet title that shrank moved its baseline, S2). At AX a
            // title of several words wraps as far as it needs; one word stays whole (`lhWholeWordAtAX`).
            .lineLimit(ax ? nil : (style == .collection ? 2 : titleLines))
            // Only a single long word shrinks (so it never breaks inside itself); a title of
            // several words wraps instead, keeping its first baseline (S2).
            .minimumScaleFactor(style == .collection ? 0.6 : 1)
            .accessibilityAddTraits(.isHeader)
            // Top-aligned in the row with the one-line centring inset, so a title that wraps keeps
            // its first baseline where a one-line title sits (S2).
            .padding(.vertical, titleRowInset)
            .frame(maxWidth: .infinity, minHeight: LHScreenAnatomy.titleRowHeight, alignment: .topLeading)
    }

    /// Half the room a one-line title leaves in the 44pt row, above and below the title, so a wrapped
    /// title keeps the same distance from its last baseline to the content as a one-line title (S3).
    private var titleRowInset: CGFloat {
        max(0, (LHScreenAnatomy.titleRowHeight - style.uiFont.lineHeight) / 2)
    }

    /// S3 is measured from the header's last baseline. A subtitle's line hangs less below its baseline
    /// than the title's, so the header adds the difference: the content starts the same distance under
    /// the last baseline whether or not there is a subtitle.
    private var baselineCompensation: CGFloat {
        guard subtitle != nil, Accessory.self == EmptyView.self, !trailingBelow else { return 0 }
        let sub = UIFont.preferredFont(forTextStyle: .subheadline)
        // Without a subtitle the header ends at the title row's bottom: the one-line inset plus the
        // title's descent under its baseline. With one, it ends at the subtitle's descent; add the rest.
        return max(0, titleRowInset + abs(style.uiFont.descender) - abs(sub.descender))
    }
}

struct LHHeaderBackButton: View {
    let back: LHBackAction

    var body: some View {
        Button(action: back.action) { Image(systemName: "chevron.backward") }
            .buttonStyle(LHButton.icon)
            .accessibilityLabel(back.label ?? String(localized: "title.back", defaultValue: "Back", table: "Foundations"))
            .accessibilityIdentifier(back.identifier ?? "screen.back")
    }
}

// MARK: - Tab and detail screens (scroll-away header + compact bar)

struct LHScrollingScreenModifier<Accessory: View, Trailing: View>: ViewModifier {
    let title: String
    var subtitle: String?
    var style: LHHeaderStyle
    var back: LHBackAction?
    /// Hero screens (Today) sit on the page gradient.
    var onPage: Bool
    /// An ornament before the title (a detail screen's 56pt tile), as on sheets.
    var leading: AnyView? = nil
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var trailing: Trailing

    @State private var scrolled: CGFloat = 0
    /// The screen's width, for the band-B content column (§1.27 interim).
    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutBand) private var band
    @Environment(\.dynamicTypeSize) private var typeSize
    private var colors: AdaptiveColors { AdaptiveColors(colorScheme: colorScheme) }
    /// The compact bar takes over once half the title row has left, so a page that scrolls only a
    /// little never rests with the large title cut by the status bar.
    private var compact: Bool { scrolled > LHScreenAnatomy.compactThreshold / 2 }
    /// The large header fades as it leaves (1 at rest, 0.4 just before the handoff, then hidden as the
    /// compact bar appears); unchanged at rest. It keeps taking taps until the handoff, so the back
    /// button stays reachable on a page that rests just short of it.
    private var headerOpacity: Double {
        compact ? 0 : 1 - min(1, max(0, scrolled) / (LHScreenAnatomy.compactThreshold / 2)) * 0.6
    }
    private var ax: Bool { typeSize.isAccessibilitySize }
    private var inset: CGFloat { LHMetrics.columnInset(band: band, width: width) }

    func body(content: Content) -> some View {
        content
            .lhContentColumn(inset)
            .contentMargins(.top, LHScreenAnatomy.headerToContent - 8, for: .scrollContent)
            .environment(\.defaultMinListHeaderHeight, 0)
            .toolbar(.hidden, for: .navigationBar)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, value in
                scrolled = value
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // The header moves with the content (it is in the safe-area inset, the content scrolls
                // under it), so it reads as part of the page and leaves with it.
                LHScreenHeader(title: title, subtitle: subtitle, style: style, back: back, leading: leading,
                               accessory: { accessory }, trailing: { trailing })
                    .padding(.horizontal, inset)
                    .offset(y: -max(0, scrolled))
                    // The header slides under the status bar's lower edge, never into it: on a page
                    // that scrolls less than the compact threshold it would otherwise rest across the
                    // clock. Only the top is cut; sides and bottom keep any glyph overhang.
                    .mask(alignment: .top) {
                        Rectangle().padding(.horizontal, -200).padding(.bottom, -400)
                    }
                    .opacity(headerOpacity)
                    .allowsHitTesting(!compact)
                    .accessibilityHidden(compact)
            }
            .overlay(alignment: .top) {
                if compact {
                    compactBar
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : AppAnimation.quick, value: compact)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// The compact bar: back, the title in `.headline`, the trailing action, on the bar material
    /// (glass on iOS 26+), with a hairline under it.
    private var compactBar: some View {
        Group {
            if ax {
                // At AX the scaled back and action circles leave the title no room ("Settin…"): the
                // title shares the row only when it fits; otherwise it takes a row under the buttons.
                ViewThatFits(in: .horizontal) {
                    compactRow(titleInline: true)
                    VStack(spacing: 4) {
                        compactRow(titleInline: false)
                        compactTitle.padding(.bottom, 6)
                    }
                }
            } else {
                compactRow(titleInline: true)
            }
        }
        .padding(.horizontal, LHMetrics.gutter - 8)
        .padding(.horizontal, inset)
        .frame(minHeight: LHScreenAnatomy.titleRowHeight)
        .frame(height: ax ? nil : LHScreenAnatomy.titleRowHeight)
        .frame(maxWidth: .infinity)
        .background {
            Rectangle().fill(.bar)
                .overlay(alignment: .bottom) { colors.border.frame(height: LHMetrics.hairline) }
                .ignoresSafeArea(edges: .top)
        }
        .accessibilityElement(children: .contain)
    }

    private func compactRow(titleInline: Bool) -> some View {
        HStack(spacing: 8) {
            if let back { LHHeaderBackButton(back: back) } else { Color.clear.frame(width: LHMetrics.minTap, height: 1) }
            if titleInline { compactTitle } else { Spacer(minLength: 0) }
            ZStack { Color.clear.frame(width: LHMetrics.minTap, height: 1); trailing }
                .frame(maxHeight: ax ? nil : LHScreenAnatomy.titleRowHeight)
        }
    }

    private var compactTitle: some View {
        Text(title).lhWholeWordAtAX(title)
            .font(.headline)
            .foregroundStyle(colors.textPrimary)
            // At AX: up to 2 lines and a little tightening before anything is cut; one word stays whole.
            .lineLimit(ax ? 2 : 1)
            .minimumScaleFactor(ax ? 0.8 : 1)
            .allowsTightening(ax)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("screen.compactTitle")
    }
}

// MARK: - One word stays whole at AX (standard §1.14, §2: no mid-word break at any size)

private struct LHWholeWordModifier: ViewModifier {
    let text: String
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize && !text.contains(where: \.isWhitespace) {
            // A single word cannot wrap without breaking inside itself, so it stays on one line and
            // shrinks (to 60% at most) and tightens instead.
            content
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .allowsTightening(true)
        } else {
            content
        }
    }
}

extension View {
    /// A label or title that is one word keeps it whole at AX sizes: one line, scaled down to 60% and
    /// tightened rather than broken mid-word ("Rep/ort/s", "Notifica-/tions"). Text of several words
    /// is left alone (it wraps between words). No effect below AX.
    func lhWholeWordAtAX(_ text: String) -> some View {
        modifier(LHWholeWordModifier(text: text))
    }
}

extension View {
    /// Every tab root and collection root. The screen supplies its scroll container (a `List` or a
    /// `ScrollView`) with no title row, no top padding and no `.toolbar(.hidden…)` of its own.
    func lhTabScreen<Accessory: View, Trailing: View>(
        _ title: String, subtitle: String? = nil, back: LHBackAction? = nil, onPage: Bool = false,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        modifier(LHScrollingScreenModifier(title: title, subtitle: subtitle, style: .collection, back: back,
                                           onPage: onPage, accessory: accessory, trailing: trailing))
    }

    /// A pushed screen about one item (a rental, a record): the same rhythm, SF `.title1.semibold`.
    func lhDetailScreen<Accessory: View, Trailing: View>(
        _ title: String, subtitle: String? = nil, back: LHBackAction? = nil, onPage: Bool = false,
        leading: AnyView? = nil,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) -> some View {
        modifier(LHScrollingScreenModifier(title: title, subtitle: subtitle, style: .detail, back: back,
                                           onPage: onPage, leading: leading, accessory: accessory, trailing: trailing))
    }
}

// MARK: - The band-B content column (§1.27 interim)

private struct LHColumnInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// The extra horizontal inset that centres a band-B screen's content in `LHMetrics.contentColumn`;
    /// 0 in band A (every iPhone). Set by the scaffolds; read by `lhListGutter()`.
    var lhColumnInset: CGFloat {
        get { self[LHColumnInsetKey.self] }
        set { self[LHColumnInsetKey.self] = newValue }
    }
}

private struct LHContentColumnModifier: ViewModifier {
    let inset: CGFloat

    func body(content: Content) -> some View {
        // Band A (inset 0) is left exactly as it was: no margin is set, so the phone layout is unchanged.
        if inset > 0 {
            content
                .contentMargins(.horizontal, inset, for: .scrollContent)
                .environment(\.lhColumnInset, inset)
        } else {
            content
        }
    }
}

private struct LHListGutterModifier: ViewModifier {
    @Environment(\.lhColumnInset) private var inset

    func body(content: Content) -> some View {
        content.contentMargins(.horizontal, LHMetrics.gutter + inset, for: .scrollContent)
    }
}

/// Content that sits outside the scroll view (a bar pinned under a list) keeps the column too.
private struct LHColumnGutterModifier: ViewModifier {
    @Environment(\.lhColumnInset) private var inset

    func body(content: Content) -> some View {
        content.padding(.horizontal, LHMetrics.gutter + inset)
    }
}

extension View {
    /// The 20pt gutter plus the band-B column inset, for content outside the scaffold's scroll view.
    func lhColumnGutter() -> some View {
        modifier(LHColumnGutterModifier())
    }

    /// Content margins move the scroll content into the column while the scroll view (and the page
    /// behind it) still fills the window, so the whole width scrolls.
    fileprivate func lhContentColumn(_ inset: CGFloat) -> some View {
        modifier(LHContentColumnModifier(inset: inset))
    }

    /// The 20pt list gutter, plus the band-B column inset. Every scaffolded `List` uses this instead of
    /// its own `.contentMargins(.horizontal, …)`, which would override the scaffold's column.
    func lhListGutter() -> some View {
        modifier(LHListGutterModifier())
    }
}

// MARK: - Sheets

/// The one sheet header: Fraunces 28, close at the trailing edge of the title row.
struct LHSheetHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var style: LHHeaderStyle = .sheet
    var leading: AnyView? = nil
    var titleLines: Int = 2
    var onClose: (() -> Void)?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        LHScreenHeader(title: title, subtitle: subtitle, style: style, leading: leading, titleLines: titleLines,
                       accessory: { EmptyView() }) {
            HStack(spacing: 8) {
                trailing
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark") }
                        .buttonStyle(LHButton.icon)
                        .accessibilityLabel(String(localized: "sheet.close", defaultValue: "Close", table: "Foundations"))
                        .accessibilityIdentifier("sheet.close")
                }
            }
        }
    }
}

extension LHSheetHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, style: LHHeaderStyle = .sheet, leading: AnyView? = nil,
         titleLines: Int = 2, onClose: (() -> Void)?) {
        self.init(title: title, subtitle: subtitle, style: style, leading: leading, titleLines: titleLines,
                  onClose: onClose, trailing: { EmptyView() })
    }
}

struct LHSheetScreenModifier: ViewModifier {
    let title: String
    var subtitle: String?
    var style: LHHeaderStyle
    var leading: AnyView?
    var titleLines: Int = 2
    var onClose: (() -> Void)?
    var background: Color

    @State private var scrolled: CGFloat = 0
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutBand) private var band

    func body(content: Content) -> some View {
        let ax = typeSize.isAccessibilitySize
        let inset = LHMetrics.columnInset(band: band, width: width)
        content
            .lhContentColumn(inset)
            .contentMargins(.top, LHScreenAnatomy.headerToContent - 8, for: .scrollContent)
            .environment(\.defaultMinListHeaderHeight, 0)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, value in
                scrolled = value
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // Pinned and opaque below AX: scrolled rows never read through the title (§1.20). At AX
                // the wrapped title would hold half the sheet, so it leaves with the content (§1.20 AX).
                LHSheetHeader(title: title, subtitle: subtitle, style: style, leading: leading, titleLines: titleLines,
                              onClose: onClose)
                    .padding(.horizontal, inset)
                    .background(background)
                    .offset(y: ax ? -max(0, scrolled) : 0)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

extension View {
    /// Sheets: the screen supplies a scroll container with no header. `style` is `.sheet` (Fraunces 28)
    /// for a task sheet (Log time, pickers) and `.detail` (SF `.title1.semibold`) for a sheet about one
    /// item (the confirm sheet, whose `leading` is its 56pt tool render).
    func lhSheetScreen(_ title: String, subtitle: String? = nil, style: LHHeaderStyle = .sheet,
                       leading: AnyView? = nil, titleLines: Int = 2, onClose: (() -> Void)? = nil,
                       background: Color) -> some View {
        modifier(LHSheetScreenModifier(title: title, subtitle: subtitle, style: style, leading: leading,
                                       titleLines: titleLines, onClose: onClose, background: background))
    }
}

// MARK: - The one header action (S5)

/// The single action a header may carry: `LHButton.icon` for a symbol, `LHButton.tertiary` for a
/// short label. A label action moves under the title at AX sizes. Never a "+": the create action is
/// the fifth tab (§1.25).
struct LHHeaderAction: View {
    enum Kind: Equatable { case symbol, label }
    private enum Content { case symbol(String), label(String) }

    private let content: Content
    let accessibilityLabel: String
    var identifier: String? = nil
    let action: () -> Void

    init(symbol: String, label: String, identifier: String? = nil, action: @escaping () -> Void) {
        self.content = .symbol(symbol)
        self.accessibilityLabel = label
        self.identifier = identifier
        self.action = action
    }

    init(title: String, identifier: String? = nil, action: @escaping () -> Void) {
        self.content = .label(title)
        self.accessibilityLabel = title
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        switch content {
        case .symbol(let name):
            Button(action: action) { Image(systemName: name) }
                .buttonStyle(LHButton.icon)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityIdentifier(identifier ?? "")
                .preference(key: LHHeaderActionKindKey.self, value: .symbol)
        case .label(let title):
            Button(title, action: action)
                .buttonStyle(LHButton.tertiary)
                .accessibilityIdentifier(identifier ?? "")
                .preference(key: LHHeaderActionKindKey.self, value: .label)
        }
    }
}


// MARK: - Text-first content (S9)

/// S3 measures the first content's top edge: a card's edge, or a text's cap line. A text's line box
/// starts above its cap line, so a screen that opens on text would sit lower than one that opens on a
/// card. Put `.lhLeadsContent(.body)` (the text's style) on that first text and its cap line lands where
/// a card's edge would. `LHSectionHeader(…, leadsList: true)` is the same rule for a List section header.
struct LHLeadInModifier: ViewModifier {
    let style: UIFont.TextStyle
    @Environment(\.dynamicTypeSize) private var typeSize

    static func inset(_ style: UIFont.TextStyle, _ size: DynamicTypeSize) -> CGFloat {
        let font = UIFont.preferredFont(forTextStyle: style,
                                        compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
        let halfLeading = max(0, font.lineHeight - (font.ascender - font.descender)) / 2
        return (halfLeading + font.ascender - font.capHeight).rounded()
    }

    func body(content: Content) -> some View {
        content.padding(.top, -Self.inset(style, typeSize))
    }
}

extension View {
    /// The first element of a screen's content is text in this style (standard §S, S9).
    func lhLeadsContent(_ style: UIFont.TextStyle) -> some View {
        modifier(LHLeadInModifier(style: style))
    }
}
