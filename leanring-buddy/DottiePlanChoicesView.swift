//
//  DottiePlanChoicesView.swift
//  leanring-buddy
//
//  Pro, Max and Control side by side, each with its price, how much use it
//  gives and a Get button that opens the checkout in the browser (Wasee,
//  23 Dec). Shown first when Dottie is opened for the first time
//  (DottieFirstRunWindow) and in Settings → Usage and plan. The prices and
//  words are in DottieAccountPlan.
//

import SwiftUI

struct DottiePlanChoicesView: View {
    @ObservedObject var dottieAccount: DottieAccount
    @State private var billingPeriodIndex = 0

    private var isYearly: Bool { billingPeriodIndex == 1 }

    var body: some View {
        VStack(spacing: 14) {
            DottieSegmentedControl(segmentTitles: ["Monthly", "Yearly"], selectedSegmentIndex: $billingPeriodIndex)
            HStack(alignment: .top, spacing: 10) {
                ForEach(DottieAccountPlan.AccountPlanName.plansForSale, id: \.self) { planForSale in
                    planCard(planForSale)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func planCard(_ planForSale: DottieAccountPlan.AccountPlanName) -> some View {
        let isCurrentPlan = planForSale == dottieAccount.plan
        let canMoveUpToPlan = DottieAccountPlan.upgradeChoices(from: dottieAccount.plan).contains(planForSale)
        return VStack(alignment: .leading, spacing: 8) {
            Text(planForSale.displayName)
                .dottieTextStyle(.headline)
                .foregroundColor(DS.Colors.textPrimary)
            Text(DottieAccountPlan.priceText(for: planForSale, isYearly: isYearly))
                .dottieTextStyle(.bodyEmphasised)
                .foregroundColor(DS.Colors.textPrimary)
            Text(planForSale.useComparedToPro)
                .dottieTextStyle(.body)
                .foregroundColor(DS.Colors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if isCurrentPlan {
                Text("Your plan")
                    .dottieTextStyle(.captionEmphasised)
                    .foregroundColor(DS.Colors.accentText)
            } else if canMoveUpToPlan {
                DottieKitButton(title: "Get " + planForSale.displayName, kind: planForSale == .pro ? .primary : .secondary) {
                    dottieAccount.openCheckout(for: planForSale, isYearly: isYearly)
                }
                .disabled(dottieAccount.isOpeningBilling || !dottieAccount.isSignedIn)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 168, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous).fill(DS.Colors.background))
        .overlay(
            RoundedRectangle(cornerRadius: DSRadius.large, style: .continuous)
                .stroke(isCurrentPlan ? DS.Colors.accent : DS.Colors.borderSubtle, lineWidth: isCurrentPlan ? 2 : 1)
        )
    }
}
