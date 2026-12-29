//
//  NotchAskSurface.swift
//  leanring-buddy
//
//  The notch card for a question Dottie asks at a time the user picked
//  ("Good morning. Ready to add a new client?"): her eyes, the question, a
//  box for the details when the job needs them, and up to four buttons. The
//  box only takes the keyboard when it's clicked, so a card that shows up
//  while the user is typing somewhere else never swallows their words.
//

import SwiftUI

struct NotchAskSurface: View {
    @ObservedObject var notchPresenter: NotchPresenter

    var body: some View {
        if let ask = notchPresenter.currentAsk {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    NotchEyeView(mood: .idle)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ask.title)
                            .dottieTextStyle(.bodyEmphasised)
                            .foregroundColor(DS.Colors.floatTextPrimary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if !ask.detail.isEmpty {
                            Text(ask.detail)
                                .dottieTextStyle(.caption)
                                .foregroundColor(DS.Colors.floatTextTertiary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !ask.lines.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(ask.lines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .dottieTextStyle(.body)
                                .foregroundColor(DS.Colors.floatTextSecondary)
                                .lineLimit(1)
                        }
                    }
                }
                if ask.showsFullProgressBar {
                    Capsule().fill(DS.Colors.floatDone).frame(height: 4)
                }
                if let fieldPlaceholder = ask.fieldPlaceholder {
                    TextField(fieldPlaceholder, text: $notchPresenter.askDraftText)
                        .textFieldStyle(.plain)
                        .dottieTextStyle(.body)
                        .foregroundColor(DS.Colors.floatTextPrimary)
                        .onSubmit(pressPrimaryButton)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.floatHairline))
                }
                HStack(spacing: 8) {
                    ForEach(ask.buttons) { button in
                        NotchCardButton(title: button.title, kind: cardButtonKind(button.kind)) {
                            notchPresenter.answerAsk(button)
                        }
                        .disabled(!notchPresenter.canPressAskButton(button))
                        .opacity(notchPresenter.canPressAskButton(button) ? 1 : 0.4)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.top, 8)
        }
    }

    private func pressPrimaryButton() {
        guard let primaryButton = notchPresenter.currentAsk?.buttons.first(where: { $0.kind == .primary }) else { return }
        notchPresenter.answerAsk(primaryButton)
    }

    private func cardButtonKind(_ buttonKind: NotchAsk.ButtonKind) -> NotchCardButton.Kind {
        switch buttonKind {
        case .primary: return .primary
        case .secondary: return .secondary
        case .plain: return .plain
        }
    }
}
