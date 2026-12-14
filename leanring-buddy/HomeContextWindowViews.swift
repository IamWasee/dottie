//
//  HomeContextWindowViews.swift
//  leanring-buddy
//
//  Dottie's context window in Home → Conversation (Wasee, 14 Dec): a meter
//  in the page header saying how full it is, a panel with the summary of
//  older messages, how many she holds word for word, and Compact now and
//  Start fresh, and a line in the thread above the oldest message she still
//  holds word for word (older ones are dimmed).
//

import SwiftUI

/// The header's meter: a small ring and the percent. Clicking it opens the
/// panel.
struct HomeContextWindowMeterButton: View {
    @ObservedObject var contextWindow: DottieContextWindow
    @State private var isShowingPanel = false
    @State private var isHovered = false

    var body: some View {
        Button {
            isShowingPanel.toggle()
        } label: {
            HStack(spacing: 6) {
                HomeContextWindowRing(fillFraction: contextWindow.requestWindow.fillFraction, isCompacting: contextWindow.isCompacting)
                    .frame(width: 14, height: 14)
                Text(DottieContextWindowPlan.percentText(contextWindow.requestWindow))
                    .dottieTextStyle(.caption)
                    .monospacedDigit()
                    .foregroundColor(DS.Colors.textSecondary)
                    .contentTransition(.numericText())
                    .animation(DottieMotion.selection, value: contextWindow.requestWindow.usedTokens)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous)
                    .fill(isHovered || isShowingPanel ? DS.Colors.surface3 : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: DSRadius.small, style: .continuous))
        }
        .buttonStyle(DottiePressableStyle())
        .onHover { hovering in isHovered = hovering }
        .animation(DottieMotion.hover, value: isHovered)
        .help("Context window")
        .accessibilityLabel("Context window, \(DottieContextWindowPlan.percentText(contextWindow.requestWindow)) full")
        .pointerCursor()
        .popover(isPresented: $isShowingPanel, arrowEdge: .bottom) {
            HomeContextWindowPanel(contextWindow: contextWindow)
        }
    }
}

/// A ring that fills with the window; amber once it's nearly full, and
/// turning while a compaction runs.
struct HomeContextWindowRing: View {
    let fillFraction: Double
    let isCompacting: Bool

    private var ringColor: Color {
        fillFraction >= DottieContextWindowPlan.compactWhenFullFraction ? DS.Colors.warning : DS.Colors.accent
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(DS.Colors.surface3, lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: max(0.02, fillFraction))
                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(DottieMotion.selection, value: fillFraction)
        }
        .opacity(isCompacting ? 0.5 : 1)
        .animation(DottieMotion.hover, value: isCompacting)
    }
}

/// What the meter opens: how full, the summary, and the two buttons.
struct HomeContextWindowPanel: View {
    @ObservedObject var contextWindow: DottieContextWindow

    private var window: DottieContextWindowPlan.Window { contextWindow.requestWindow }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Context window")
                    .dottieTextStyle(.headline)
                    .foregroundColor(DS.Colors.textPrimary)
                Spacer(minLength: 8)
                Text(DottieContextWindowPlan.percentText(window))
                    .dottieTextStyle(.bodyEmphasised)
                    .monospacedDigit()
                    .foregroundColor(DS.Colors.textSecondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                HomeContextWindowBar(fillFraction: window.fillFraction)
                    .frame(height: 6)
                Text(DottieContextWindowPlan.tokensText(window))
                    .dottieTextStyle(.caption)
                    .monospacedDigit()
                    .foregroundColor(DS.Colors.textTertiary)
            }

            DottieDivider()

            if !window.summary.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("Summary", count: contextWindow.state.summarizedExchangeCount)
                    ScrollView {
                        Text(window.summary)
                            .dottieTextStyle(.caption)
                            .foregroundColor(DS.Colors.textSecondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 180)
                }
            }

            sectionTitle("Word for word", count: window.exchanges.count)
            if window.leftOutCount > 0 {
                Text("\(window.leftOutCount) waiting to be summarized")
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }

            DottieDivider()

            HStack(spacing: 8) {
                if contextWindow.isCompacting {
                    ProgressView()
                        .controlSize(.small)
                    Text("Compacting…")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                } else {
                    DottieKitButton(title: "Compact now", systemImageName: "arrow.down.right.and.arrow.up.left") {
                        contextWindow.compactNow()
                    }
                    .disabled(window.exchanges.count + window.leftOutCount <= DottieContextWindowPlan.newestExchangesNeverFolded)
                }
                Spacer(minLength: 8)
                DottieKitButton(title: "Start fresh", systemImageName: "sparkles", kind: .plain) {
                    withAnimation(DottieMotion.page) { contextWindow.startFresh() }
                }
                .disabled(contextWindow.isCompacting || (window.exchanges.isEmpty && window.summary.isEmpty))
            }
        }
        .padding(16)
        .frame(width: 340)
        .fontDesign(.rounded)
    }

    private func sectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .dottieTextStyle(.captionEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            Text("\(count) message\(count == 1 ? "" : "s")")
                .dottieTextStyle(.caption)
                .monospacedDigit()
                .foregroundColor(DS.Colors.textTertiary)
        }
    }
}

/// The panel's long meter.
struct HomeContextWindowBar: View {
    let fillFraction: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(DS.Colors.surface3)
                Capsule()
                    .fill(fillFraction >= DottieContextWindowPlan.compactWhenFullFraction ? DS.Colors.warning : DS.Colors.accent)
                    .frame(width: max(6, geometry.size.width * fillFraction))
                    .animation(DottieMotion.selection, value: fillFraction)
            }
        }
    }
}

/// The line in the thread above the oldest message Dottie still holds word
/// for word.
struct HomeContextWindowStartLine: View {
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(DS.Colors.borderSubtle).frame(height: 1)
            Text("Dottie remembers from here")
                .dottieTextStyle(.caption)
                .foregroundColor(DS.Colors.textTertiary)
                .fixedSize()
            Rectangle().fill(DS.Colors.borderSubtle).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }
}
