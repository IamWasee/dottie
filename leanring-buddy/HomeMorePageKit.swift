//
//  HomeMorePageKit.swift
//  leanring-buddy
//
//  The shared pieces of the pages under More in Home's sidebar (Projects,
//  Code, Pictures, Smart Replays, Smart Home, Brain, Meetings, Phone,
//  Profile, Admin), drawn to the plugin's helpers in
//  design/figma-builder/src/92-more.js: the centred scrolling column, the
//  grouped list with its rows, the icon tile, the intro line, text fields
//  and sliders.
//

import SwiftUI

/// A More page's scrolling content: one centred column, 18 pt between
/// blocks, 18 pt above and 24 pt below (`morePage`). `contentWidth` nil
/// fills the page less 24 pt each side.
struct HomeMorePageColumn<Content: View>: View {
    var contentWidth: CGFloat?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                content()
            }
            .frame(maxWidth: contentWidth ?? .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
    }
}

/// The small secondary line that opens a More page (`moreIntro`).
struct HomeMoreIntro: View {
    let text: String

    var body: some View {
        Text(text)
            .dottieTextStyle(.caption)
            .foregroundColor(DS.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A titled group with a rounded list of rows, the native Mac grouped-list
/// look (`moreGroup`): title, optional subtitle, then the rows on surface 1
/// in a 10 pt rounded box. Put a `HomeMoreRowDivider` between rows.
struct HomeMoreGroup<Rows: View>: View {
    var title: String?
    var subtitle: String?
    @ViewBuilder var rows: () -> Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
            }
            if let subtitle {
                Text(subtitle)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 0) {
                rows()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.Colors.surface1))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

/// The hairline between two rows of a group.
struct HomeMoreRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(DS.Colors.borderSubtle)
            .frame(height: 1)
    }
}

/// One row of a group (`moreRow`): an optional leading picture, the title
/// and subtitle, then whatever sits on the right. 12 pt in from the sides,
/// 10 pt above and below.
struct HomeMoreRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .dottieTextStyle(.bodyEmphasised)
                    .foregroundColor(DS.Colors.textPrimary)
                    .lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

extension HomeMoreRow where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title: title, subtitle: subtitle, leading: { EmptyView() }, trailing: trailing)
    }
}

extension HomeMoreRow where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, @ViewBuilder leading: @escaping () -> Leading) {
        self.init(title: title, subtitle: subtitle, leading: leading, trailing: { EmptyView() })
    }
}

/// A rounded square with an icon, the leading picture of a row
/// (`moreTile`): a Dot colour's 4th tone with a white icon, or surface 2
/// with a secondary icon when there's no colour. Corners are a quarter of
/// the size, the icon 55% of it.
struct HomeMoreIconTile: View {
    let systemImageName: String
    var size: CGFloat = 32
    /// One of `DotPalette`'s families, or nil for the plain grey tile.
    var colourFamily: [Color]?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: (size * 0.25).rounded(), style: .continuous)
                .fill(colourFamily.map { $0[3] } ?? DS.Colors.surface2)
            Image(systemName: systemImageName)
                .font(.system(size: (size * 0.42).rounded(), weight: .medium))
                .foregroundColor(colourFamily == nil ? DS.Colors.textSecondary : .white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The plugin's text field (`moreField`): background fill, strong border,
/// 6 pt corners, 10 pt in from the sides, 28 pt tall for one line.
struct HomeMoreFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .dottieTextStyle(.body)
            .foregroundColor(DS.Colors.textPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(DS.Colors.background))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
    }
}

/// A bordered box for longer text (the meeting notes, the auto typer's
/// text), the same look as `HomeMoreFieldStyle` with a placeholder.
struct HomeMoreTextBox: View {
    @Binding var text: String
    let placeholder: String
    var minimumHeight: CGFloat = 72
    var usesMonospacedFont = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(usesMonospacedFont ? .system(size: 12, design: .monospaced) : .system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 5)
                .padding(.vertical, 6)
            if text.isEmpty {
                Text(placeholder)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textTertiary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: minimumHeight)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(DS.Colors.background))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(DS.Colors.borderStrong, lineWidth: 1))
    }
}

/// A slider with its label and current value above the track (`moreSlider`).
struct HomeMoreSlider: View {
    let label: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label)
                    .dottieTextStyle(.body)
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 8)
                Text(valueText)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
            if let step {
                Slider(value: $value, in: range, step: step).labelsHidden()
            } else {
                Slider(value: $value, in: range).labelsHidden()
            }
        }
        .tint(DS.Colors.accent)
    }
}

/// A card on surface 1 with a subtle border (device tiles, fact cards, the
/// meeting and level cards): `cornerRadius` 10 or 12 in the plugin.
struct HomeMoreCard<Content: View>: View {
    var cornerRadius: CGFloat = 10
    var fill: Color = DS.Colors.surface1
    var padding: EdgeInsets = EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 14)
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(DS.Colors.borderSubtle, lineWidth: 1))
            .dottieAppear()
    }
}
