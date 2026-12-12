//
//  DottieDesignKit.swift
//  leanring-buddy
//
//  The revamp's shared building blocks (design/README.md step 1), each one
//  drawn once to the sizes, padding, colours and copy in the Figma
//  plugin's "Components · Home kit" (design/figma-builder/src/98c-components.js
//  and the kit in 35-home-kit.js): text styles, buttons, chips, badges,
//  the toggle, the segmented control, sidebar items, message bubbles and
//  action tags, checklist rows, permission rows, banners, the plan badge
//  with its usage meter, status dots, Dottie's eyes, Dot logos and Dot
//  tiles. Home pages and floating surfaces are rebuilt from these in the
//  later steps; nothing uses them yet, so nothing on screen changes.
//

import SwiftUI

// MARK: - Text styles

/// The plugin's sizes, in Dottie's own rounded type (SF Pro Rounded) so
/// her text never looks like a stock Mac app's.
enum DottieTextStyle {
    case caption
    case captionEmphasised
    case body
    case bodyEmphasised
    case headline
    case title3
    case title1

    var font: Font {
        switch self {
        case .caption: return .system(size: 11, design: .rounded)
        case .captionEmphasised: return .system(size: 11, weight: .semibold, design: .rounded)
        case .body: return .system(size: 13, design: .rounded)
        case .bodyEmphasised: return .system(size: 13, weight: .semibold, design: .rounded)
        case .headline: return .system(size: 17, weight: .semibold, design: .rounded)
        case .title3: return .system(size: 20, weight: .semibold, design: .rounded)
        case .title1: return .system(size: 28, weight: .bold, design: .rounded)
        }
    }
}

extension View {
    func dottieTextStyle(_ textStyle: DottieTextStyle) -> some View {
        font(textStyle.font)
    }
}

/// Home pages follow the Mac's light or dark look; floating surfaces (notch,
/// menu bar panel, Dots dock and card) are always dark and use the float colours.
enum DottieSurfaceKind {
    case home
    case floating
}

// MARK: - Motion

/// How Dottie's controls move, in one place so every click and page change
/// feels the same: a quick squeeze while pressed that springs back, and a
/// soft slide when a page or a selection changes.
enum DottieMotion {
    static let press = Animation.spring(response: 0.22, dampingFraction: 0.6)
    static let hover = Animation.easeOut(duration: 0.12)
    static let selection = Animation.spring(response: 0.3, dampingFraction: 0.82)
    static let page = Animation.spring(response: 0.34, dampingFraction: 0.88)
    /// Rows and cards coming onto a page.
    static let appear = Animation.spring(response: 0.42, dampingFraction: 0.86)
    /// A card rising a little under the pointer.
    static let lift = Animation.spring(response: 0.28, dampingFraction: 0.78)
    /// How small a control gets while it's held down.
    static let pressedScale: CGFloat = 0.96
    /// The gap between one row coming in and the next, and how many rows
    /// wait their turn; rows after that come in together, so a long list
    /// never keeps the user waiting.
    static let appearStepSeconds = 0.035
    static let appearStaggeredRowCount = 8
    /// How far a row or card rises as it comes in.
    static let appearRiseDistance: CGFloat = 10
}

/// Fades a row or card in and lifts it into place the first time it shows,
/// one after another down a list (`order`). Nothing moves when the Mac's
/// Reduce motion is on.
private struct DottieAppearModifier: ViewModifier {
    let order: Int
    @State private var hasAppeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isShownInPlace = hasAppeared || reduceMotion
        content
            .opacity(isShownInPlace ? 1 : 0)
            .offset(y: isShownInPlace ? 0 : DottieMotion.appearRiseDistance)
            .onAppear {
                guard !hasAppeared else { return }
                let waitsItsTurn = order < DottieMotion.appearStaggeredRowCount
                let delaySeconds = waitsItsTurn ? Double(max(order, 0)) * DottieMotion.appearStepSeconds : 0
                withAnimation(DottieMotion.appear.delay(delaySeconds)) {
                    hasAppeared = true
                }
            }
    }
}

/// Raises a card a little under the pointer: a touch bigger with a soft
/// shadow, so it reads as something to click.
private struct DottieHoverLiftModifier: ViewModifier {
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isLifted = isHovered && !reduceMotion
        content
            .scaleEffect(isLifted ? 1.015 : 1)
            .shadow(color: Color.black.opacity(isLifted ? 0.12 : 0), radius: isLifted ? 12 : 0, y: isLifted ? 5 : 0)
            .onHover { hovering in isHovered = hovering }
            .animation(DottieMotion.lift, value: isLifted)
    }
}

extension View {
    /// Comes in with a fade and a small rise; `order` is the row's place in
    /// its list so rows arrive one after another.
    func dottieAppear(order: Int = 0) -> some View {
        modifier(DottieAppearModifier(order: order))
    }

    /// Lifts a clickable card under the pointer.
    func dottieHoverLift() -> some View {
        modifier(DottieHoverLiftModifier())
    }
}

/// A plain button that squeezes a little while pressed and springs back,
/// for rows, chips and tiles that draw their own look.
struct DottiePressableStyle: ButtonStyle {
    var pressedScale: CGFloat = DottieMotion.pressedScale

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1)
            .animation(DottieMotion.press, value: configuration.isPressed)
    }
}

// MARK: - Buttons

/// Primary, secondary, destructive and plain buttons, 28 pt tall with a 6 pt
/// radius; hover and pressed states from the plugin's Button component set.
struct DottieKitButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case destructive
        case plain
    }

    let kind: Kind
    var surfaceKind: DottieSurfaceKind = .home

    func makeBody(configuration: Configuration) -> some View {
        DottieKitButtonBody(configuration: configuration, kind: kind, surfaceKind: surfaceKind)
    }
}

private struct DottieKitButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DottieKitButtonStyle.Kind
    let surfaceKind: DottieSurfaceKind
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(kind == .primary ? DottieTextStyle.bodyEmphasised.font : DottieTextStyle.body.font)
            .foregroundColor(labelColor)
            .padding(.horizontal, kind == .plain ? 6 : 12)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .fill(backgroundColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .stroke(kind == .secondary && surfaceKind == .home ? DS.Colors.borderStrong : Color.clear, lineWidth: 1)
            )
            .opacity(kind == .primary && configuration.isPressed ? 0.85 : 1)
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
            .scaleEffect(configuration.isPressed ? DottieMotion.pressedScale : 1)
            .animation(DottieMotion.press, value: configuration.isPressed)
            .onHover { hovering in isHovered = hovering }
            .animation(DottieMotion.hover, value: isHovered)
            .pointerCursor()
    }

    private var labelColor: Color {
        switch (kind, surfaceKind) {
        case (.primary, .home): return .white
        case (.primary, .floating): return DS.Colors.floatPanel
        case (.secondary, .home): return DS.Colors.textPrimary
        case (.secondary, .floating): return DS.Colors.floatTextPrimary
        case (.destructive, .home): return DS.Colors.destructiveText
        case (.destructive, .floating): return DS.Colors.floatFailed
        case (.plain, .home): return DS.Colors.accentText
        case (.plain, .floating): return DS.Colors.floatProgress
        }
    }

    private var backgroundColor: Color {
        if kind == .primary {
            if surfaceKind == .floating { return DS.Colors.floatTextPrimary }
            return isHovered || configuration.isPressed ? DS.Colors.accentHover : DS.Colors.accent
        }
        if configuration.isPressed { return surfaceKind == .floating ? DS.Colors.floatRaised : DS.Colors.surface4 }
        if isHovered { return surfaceKind == .floating ? DS.Colors.floatTileHover : DS.Colors.surface3 }
        switch (kind, surfaceKind) {
        case (.secondary, .home): return DS.Colors.background
        case (.secondary, .floating): return DS.Colors.floatHairline
        default: return Color.clear
        }
    }
}

/// A button with a label and an optional SF Symbol before it (14 pt, 6 pt apart).
struct DottieKitButton: View {
    let title: String
    var systemImageName: String?
    var kind: DottieKitButtonStyle.Kind = .secondary
    var surfaceKind: DottieSurfaceKind = .home
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImageName {
                    Image(systemName: systemImageName)
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 14, height: 14)
                }
                Text(title)
                    .lineLimit(1)
            }
        }
        .buttonStyle(DottieKitButtonStyle(kind: kind, surfaceKind: surfaceKind))
    }
}

/// A 28 pt square icon button (the "more" button, toolbar actions): 16 pt
/// icon in secondary text, surface 3 on hover, surface 4 pressed.
struct DottieIconButton: View {
    let systemImageName: String
    let helpText: String
    var surfaceKind: DottieSurfaceKind = .home
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImageName)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 16, height: 16)
                .foregroundColor(surfaceKind == .floating ? DS.Colors.floatTextSecondary : DS.Colors.textSecondary)
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
        }
        .buttonStyle(DottieIconButtonStyle(isHovered: isHovered, surfaceKind: surfaceKind))
        .onHover { hovering in isHovered = hovering }
        .help(helpText)
        .accessibilityLabel(helpText)
        .pointerCursor()
    }
}

private struct DottieIconButtonStyle: ButtonStyle {
    let isHovered: Bool
    let surfaceKind: DottieSurfaceKind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            )
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(DottieMotion.press, value: configuration.isPressed)
            .animation(DottieMotion.hover, value: isHovered)
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        if isPressed { return surfaceKind == .floating ? DS.Colors.floatRaised : DS.Colors.surface4 }
        if isHovered { return surfaceKind == .floating ? DS.Colors.floatTileHover : DS.Colors.surface3 }
        return Color.clear
    }
}

// MARK: - Chips, badges, toggle, segmented control

/// A filter chip, 26 pt tall and fully rounded: accent tint when selected,
/// a subtle outline when not.
struct DottieChip: View {
    let title: String
    var systemImageName: String?
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImageName {
                    Image(systemName: systemImageName)
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 13, height: 13)
                }
                Text(title)
                    .dottieTextStyle(isSelected ? .captionEmphasised : .caption)
            }
            .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textSecondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(
                Capsule().fill(isSelected ? DS.Colors.accentSubtle : (isHovered ? DS.Colors.surface2 : Color.clear))
            )
            .overlay(
                Capsule().stroke(isSelected ? Color.clear : DS.Colors.borderSubtle, lineWidth: 1)
            )
            .contentShape(Capsule())
            .animation(DottieMotion.hover, value: isHovered)
            .animation(DottieMotion.selection, value: isSelected)
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}

/// A small label: New, Premium, Needs setup, Connected.
struct DottieBadge: View {
    enum Tone {
        case neutral
        case premium
        case warning
        case success
    }

    let title: String
    var tone: Tone = .neutral

    var body: some View {
        Text(title)
            .dottieTextStyle(.captionEmphasised)
            .foregroundColor(textColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(backgroundColor))
    }

    private var backgroundColor: Color {
        switch tone {
        case .neutral: return DS.Colors.surface3
        case .premium: return DS.Colors.accentSubtle
        case .warning, .success: return DS.Colors.surface2
        }
    }

    private var textColor: Color {
        switch tone {
        case .neutral: return DS.Colors.textSecondary
        case .premium: return DS.Colors.accentText
        case .warning: return DS.Colors.warningText
        case .success: return DS.Colors.success
        }
    }
}

/// The plugin's small switch: 26 × 15 with a 13 pt white knob.
struct DottieToggle: View {
    @Binding var isOn: Bool
    let accessibilityTitle: String
    var surfaceKind: DottieSurfaceKind = .home

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? DS.Colors.accent : (surfaceKind == .floating ? DS.Colors.floatRaised : DS.Colors.surface4))
                    .frame(width: 26, height: 15)
                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .padding(.horizontal, 1)
            }
            .animation(DottieMotion.selection, value: isOn)
            .contentShape(Capsule())
        }
        .buttonStyle(DottiePressableStyle())
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(isOn ? "On" : "Off")
        .pointerCursor()
    }
}

/// A segmented control: the chosen segment sits raised on the background.
struct DottieSegmentedControl: View {
    let segmentTitles: [String]
    @Binding var selectedSegmentIndex: Int
    @Namespace private var selectedSegmentNamespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(segmentTitles.enumerated()), id: \.offset) { segmentIndex, segmentTitle in
                let isSelected = segmentIndex == selectedSegmentIndex
                Button {
                    withAnimation(DottieMotion.selection) {
                        selectedSegmentIndex = segmentIndex
                    }
                } label: {
                    Text(segmentTitle)
                        .dottieTextStyle(isSelected ? .bodyEmphasised : .body)
                        .foregroundColor(isSelected ? DS.Colors.textPrimary : DS.Colors.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 24)
                        .background {
                            // One pill that slides from the old choice to the new one.
                            if isSelected {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(DS.Colors.background)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .stroke(DS.Colors.borderSubtle, lineWidth: 1)
                                    )
                                    .matchedGeometryEffect(id: "selectedSegment", in: selectedSegmentNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(DottiePressableStyle())
                .pointerCursor()
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.Colors.surface2))
    }
}

// MARK: - Sidebar item

/// One row of the new Home sidebar: 30 pt tall (28 when nested under
/// Conversation, indented to 30 pt), surface 2 on hover, accent tint when
/// selected, an optional count and a disclosure chevron on a parent.
struct DottieSidebarItem: View {
    let title: String
    let systemImageName: String
    let isSelected: Bool
    var isNested = false
    var countText: String?
    var showsDisclosureChevron = false
    /// Shared by every row of one sidebar, so the selected highlight slides
    /// from the old row to the new one instead of jumping.
    var selectionNamespace: Namespace.ID?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImageName)
                    .font(.system(size: isNested ? 12 : 13, weight: .medium))
                    .frame(width: isNested ? 14 : 16, height: isNested ? 14 : 16)
                    .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textSecondary)
                Text(title)
                    .dottieTextStyle(isSelected ? .bodyEmphasised : .body)
                    .foregroundColor(isSelected ? DS.Colors.accentText : DS.Colors.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let countText {
                    Text(countText)
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.textSecondary)
                        // The number rolls to its new value.
                        .contentTransition(.numericText())
                        .animation(DottieMotion.selection, value: countText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.Colors.surface3))
                }
                if showsDisclosureChevron {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 12, height: 12)
                        .foregroundColor(DS.Colors.textTertiary)
                }
            }
            .padding(.leading, isNested ? 30 : 8)
            .padding(.trailing, 8)
            .frame(height: isNested ? 28 : 30)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                        .fill(isHovered && !isSelected ? DS.Colors.surface2 : Color.clear)
                    if isSelected {
                        DottieSlidingSelectionPill(selectionNamespace: selectionNamespace)
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
            .animation(DottieMotion.hover, value: isHovered)
            .animation(DottieMotion.selection, value: isSelected)
        }
        .buttonStyle(DottiePressableStyle(pressedScale: 0.97))
        .onHover { hovering in isHovered = hovering }
        .pointerCursor()
    }
}

/// The selected row's tinted highlight. Given the sidebar's namespace it
/// slides between rows as the selection moves.
struct DottieSlidingSelectionPill: View {
    let selectionNamespace: Namespace.ID?

    var body: some View {
        let pill = RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
            .fill(DS.Colors.accentSubtle)
        if let selectionNamespace {
            pill.matchedGeometryEffect(id: "selectedSidebarRow", in: selectionNamespace)
        } else {
            pill
        }
    }
}

// MARK: - Conversation pieces

/// A small tag under Dottie's message saying what she did ("Opened Finder").
struct DottieActionTag: View {
    let title: String
    let systemImageName: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: systemImageName)
                .font(.system(size: 10, weight: .medium))
                .frame(width: 12, height: 12)
            Text(title)
                .dottieTextStyle(.caption)
        }
        .foregroundColor(DS.Colors.textSecondary)
        .padding(.leading, 7)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).fill(DS.Colors.surface1))
        .overlay(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
    }
}

/// A message bubble: the user's in accent with white text, Dottie's on
/// surface 2; 14 pt radius, text up to 260 pt wide, an optional picture
/// above and action tags below.
struct DottieMessageBubble<PictureContent: View>: View {
    let messageText: String
    let isFromUser: Bool
    var actionTags: [DottieActionTag] = []
    @ViewBuilder var pictureContent: () -> PictureContent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            pictureContent()
            Text(messageText)
                .dottieTextStyle(.body)
                .foregroundColor(isFromUser ? .white : DS.Colors.textPrimary)
                .frame(maxWidth: 260, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if !actionTags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(actionTags.enumerated()), id: \.offset) { _, actionTag in actionTag }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isFromUser ? DS.Colors.accent : DS.Colors.surface2)
        )
    }
}

extension DottieMessageBubble where PictureContent == EmptyView {
    init(messageText: String, isFromUser: Bool, actionTags: [DottieActionTag] = []) {
        self.init(messageText: messageText, isFromUser: isFromUser, actionTags: actionTags) { EmptyView() }
    }
}

/// One line of a Claude-style checklist: done ✓, in progress ✱, not started ○,
/// with an optional detail line when a done step is opened.
struct DottieChecklistRow: View {
    enum State {
        case done
        case inProgress
        case notStarted
    }

    let stepTitle: String
    let state: State
    var detailText: String?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 16, height: 16)
                .foregroundColor(iconColor)
            Text(stepTitle)
                .dottieTextStyle(state == .inProgress ? .bodyEmphasised : .body)
                .foregroundColor(state == .notStarted ? DS.Colors.textTertiary : DS.Colors.textPrimary)
            if let detailText, state == .done {
                Text(detailText)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
    }

    private var iconName: String {
        switch state {
        case .done: return "checkmark.circle.fill"
        case .inProgress: return "asterisk"
        case .notStarted: return "circle"
        }
    }

    private var iconColor: Color {
        switch state {
        case .done: return DS.Colors.success
        case .inProgress: return DS.Colors.accentText
        case .notStarted: return DS.Colors.textTertiary
        }
    }
}

// MARK: - Permission row, banner, plan badge

/// A macOS permission and its state: allowed, off (with Open System
/// Settings) or not asked yet. 44 pt tall on surface 1.
struct DottiePermissionRow: View {
    enum State {
        case granted
        case missing
        case notAsked
    }

    let permissionName: String
    let state: State
    let openSystemSettings: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(permissionName)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textPrimary)
            Spacer(minLength: 8)
            switch state {
            case .granted:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundColor(DS.Colors.success)
                Text("Allowed")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textSecondary)
            case .missing:
                Text("Off")
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.warningText)
                DottieKitButton(title: "Open System Settings", kind: .secondary, action: openSystemSettings)
            case .notAsked:
                Text("Not asked yet")
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
    }
}

/// A one-line banner at the top of a page: offline, an error, or news.
struct DottieBanner: View {
    enum Kind {
        case offline
        case error
        case info
    }

    let kind: Kind
    let messageText: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 15, height: 15)
            Text(messageText)
                .dottieTextStyle(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(textColor)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface2))
    }

    private var iconName: String {
        switch kind {
        case .offline: return "wifi.slash"
        case .error: return "exclamationmark.triangle"
        case .info: return "info.circle"
        }
    }

    private var textColor: Color {
        switch kind {
        case .offline: return DS.Colors.textSecondary
        case .error: return DS.Colors.destructiveText
        case .info: return DS.Colors.accentText
        }
    }
}

/// The plan badge with its usage meter: Free with a meter (accent, then
/// warning near the limit, then destructive at it) or Premium on its own.
struct DottiePlanBadge: View {
    let isPremium: Bool
    var usedCount = 0
    var allowedCount = 0
    /// "3 of 10 screen jobs today", or what resets when, at the limit.
    var meterCaption = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DottieBadge(title: isPremium ? "Premium" : "Free", tone: isPremium ? .premium : .neutral)
            if !isPremium {
                let meterLevel = DottieUsageMeterLevel.level(usedCount: usedCount, allowedCount: allowedCount)
                let filledFraction = DottieUsageMeterLevel.filledFraction(usedCount: usedCount, allowedCount: allowedCount)
                ZStack(alignment: .leading) {
                    Capsule().fill(DS.Colors.surface3).frame(width: 160, height: 6)
                    Capsule().fill(meterColor(meterLevel)).frame(width: 160 * filledFraction, height: 6)
                }
                .accessibilityElement()
                .accessibilityLabel(meterCaption)
                Text(meterCaption)
                    .dottieTextStyle(.caption)
                    .foregroundColor(meterLevel == .atLimit ? DS.Colors.destructiveText : DS.Colors.textTertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: DSRadius.medium, style: .continuous).fill(DS.Colors.surface1))
    }

    private func meterColor(_ meterLevel: DottieUsageMeterLevel) -> Color {
        switch meterLevel {
        case .comfortable: return DS.Colors.accent
        case .nearLimit: return DS.Colors.warning
        case .atLimit: return DS.Colors.destructive
        }
    }
}

// MARK: - Status dot, divider, Dottie's eyes

/// A small round status light: working, needs you, done, failed, idle.
struct DottieStatusDot: View {
    enum Status {
        case working
        case needsYou
        case done
        case failed
        case idle
    }

    let status: Status
    var surfaceKind: DottieSurfaceKind = .home
    var diameter: CGFloat = 7

    var body: some View {
        Circle().fill(color).frame(width: diameter, height: diameter)
    }

    private var color: Color {
        switch (status, surfaceKind) {
        case (.working, .home): return DS.Colors.accent
        case (.needsYou, .home): return DS.Colors.warning
        case (.done, .home): return DS.Colors.success
        case (.failed, .home): return DS.Colors.destructive
        case (.idle, .home): return DS.Colors.textTertiary
        case (.working, .floating): return DS.Colors.floatProgress
        case (.needsYou, .floating): return DS.Colors.floatNeedsYou
        case (.done, .floating): return DS.Colors.floatDone
        case (.failed, .floating): return DS.Colors.floatFailed
        case (.idle, .floating): return DS.Colors.floatTextTertiary
        }
    }
}

/// A hairline divider in the right colour for Home or a floating surface.
struct DottieDivider: View {
    var surfaceKind: DottieSurfaceKind = .home

    var body: some View {
        Rectangle()
            .fill(surfaceKind == .floating ? DS.Colors.floatHairline : DS.Colors.borderSubtle)
            .frame(height: 1)
    }
}

/// Dottie's face as the plugin draws it beside her name in Home: two
/// upright pupils on a black rounded square.
struct DottieEyesBadge: View {
    var size: CGFloat = 28
    var cornerRadius: CGFloat = 8

    var body: some View {
        let pupilWidth = (size * 0.15).rounded()
        let pupilHeight = (size * 0.3).rounded()
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(DS.Colors.floatNotch)
            HStack(spacing: pupilWidth * 0.8) {
                Capsule().fill(DS.Colors.floatTextPrimary).frame(width: pupilWidth, height: pupilHeight)
                Capsule().fill(DS.Colors.floatTextPrimary).frame(width: pupilWidth, height: pupilHeight)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Dot logo and Dot tile

/// A Dot's logo: its glyph in its colour on the dark tile (corner radius a
/// quarter of the size). The 20 shape glyphs only exist in the owner's
/// Figma file so far; until they're exported as SVGs into the app, the
/// logo shows a round mark in the Dot's colour, as the plugin itself does
/// when the glyphs are missing.
struct DottieDotLogo: View {
    let identity: DottieDotIdentity
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: (size * 0.25).rounded(), style: .continuous)
                .fill(DS.Colors.floatTile)
            Circle()
                .fill(Self.colour(for: identity))
                .frame(width: (size * 0.5).rounded(), height: (size * 0.5).rounded())
        }
        .frame(width: size, height: size)
        .accessibilityLabel(identity.defaultName)
    }

    static func colour(for identity: DottieDotIdentity) -> Color {
        DotPalette.all[identity.colourFamilyIndex][identity.tone - 1]
    }
}

/// A Dot's tile in the dock (40 pt) or a small list (24 pt) in one of six
/// states: a progress ring while working, a corner badge for needs you,
/// done or failed, and faded while paused.
struct DottieDotTile: View {
    enum State {
        case idle
        case working
        case needsYou
        case done
        case failed
        case paused
    }

    let identity: DottieDotIdentity
    let state: State
    var size: CGFloat = 40

    var body: some View {
        DottieDotLogo(identity: identity, size: size)
            .opacity(state == .paused ? 0.35 : 1)
            .overlay {
                if state == .working {
                    let ringCornerRadius = (size * 0.25).rounded() + 3
                    ZStack {
                        RoundedRectangle(cornerRadius: ringCornerRadius, style: .continuous)
                            .stroke(DS.Colors.floatHairline, lineWidth: 2)
                        RoundedRectangle(cornerRadius: ringCornerRadius, style: .continuous)
                            .trim(from: 0, to: 0.3)
                            .stroke(DS.Colors.floatProgress, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    }
                    .frame(width: size + 3, height: size + 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let badgeColor {
                    let badgeSize = (size * 0.36).rounded()
                    ZStack {
                        Circle().fill(badgeColor)
                        Circle().stroke(DS.Colors.floatPanel, lineWidth: 2)
                        if let badgeSymbolName {
                            Image(systemName: badgeSymbolName)
                                .font(.system(size: max(badgeSize - 6, 6), weight: .bold))
                                .foregroundColor(.white)
                        }
                    }
                    .frame(width: badgeSize, height: badgeSize)
                    .offset(x: 3, y: -3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(identity.defaultName), \(stateDescription)")
    }

    private var badgeColor: Color? {
        switch state {
        case .needsYou: return DS.Colors.floatNeedsYou
        case .done: return DS.Colors.floatDone
        case .failed: return DS.Colors.floatFailed
        case .idle, .working, .paused: return nil
        }
    }

    private var badgeSymbolName: String? {
        switch state {
        case .done: return "checkmark"
        case .failed: return "xmark"
        default: return nil
        }
    }

    private var stateDescription: String {
        switch state {
        case .idle: return "idle"
        case .working: return "working"
        case .needsYou: return "needs you"
        case .done: return "done"
        case .failed: return "failed"
        case .paused: return "paused"
        }
    }
}
