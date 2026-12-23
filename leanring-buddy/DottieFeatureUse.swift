//
//  DottieFeatureUse.swift
//  leanring-buddy
//
//  What each plan counts (Wasee, 19 Dec). People see one bar, the month's
//  budget as a percentage (dollars behind it, never shown), drained
//  by work at full cost and by talking at a quarter; plus meeting minutes
//  and pictures as counts. Voice asks, screen jobs, guides and coding builds
//  are still counted once each, on the Worker request that starts it
//  (marked with `x-dottie-use`). The Worker holds the limits
//  (worker/src/accounts.ts) and refuses once the budget is spent; the Mac
//  says no before a start from the account's last summary, so a refused
//  start never half-runs.
//  Foundation only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieFeatureUse {
    /// What a plan counts, named as the Worker names it.
    enum Kind: String, CaseIterable {
        case voiceAsks = "voice_asks"
        case screenJobs = "screen_jobs"
        case guides = "guides"
        case codingBuilds = "coding_builds"
        case meetingMinutes = "meeting_minutes"
        case pictures = "pictures"

        /// The words the user sees.
        var displayWords: String {
            switch self {
            case .voiceAsks: return "voice asks"
            case .screenJobs: return "screen jobs"
            case .guides: return "guides"
            case .codingBuilds: return "coding builds"
            case .meetingMinutes: return "meeting notes"
            case .pictures: return "pictures"
            }
        }

        /// The cost categories (DottieCostCategory) whose first request after
        /// a start carries the mark. Pictures never reach the Worker.
        var costCategories: Set<String> {
            switch self {
            case .voiceAsks: return ["voice"]
            case .screenJobs: return ["screen_job_steps", "screen_job_plan", "jev", "jev_advisor"]
            case .guides: return ["guides"]
            case .codingBuilds: return ["drawing_and_teaching"]
            case .meetingMinutes: return ["meetings"]
            case .pictures: return []
            }
        }
    }

    static let headerName = "x-dottie-use"

    /// The header's value: "screen_jobs", or "meeting_minutes=42" for an amount.
    static func headerValue(kind: Kind, amount: Int) -> String {
        kind == .meetingMinutes ? "\(kind.rawValue)=\(max(1, min(amount, 9_999)))" : kind.rawValue
    }

    /// What the user is told when the month's are used up (pictures: the
    /// library is full), or nil when there
    /// is room (no limit, or used under it). A limit of 0 means the plan
    /// doesn't include it.
    static func refusalMessage(kind: Kind, used: Double, limit: Double?, planName: String?) -> String? {
        guard let limit, used >= limit else { return nil }
        if limit <= 0 {
            return "\(kind.displayWords.prefix(1).uppercased())\(kind.displayWords.dropFirst()) come with Pro, Max and Control."
        }
        if kind == .pictures {
            let roomAdvice: String
            switch planName {
            case nil: roomAdvice = "Pick a plan for more room."
            case DottieAccountPlan.AccountPlanName.control.displayName: roomAdvice = "Delete one to add another."
            default: roomAdvice = "Upgrade for more room."
            }
            return "Your picture library holds \(Int(limit)) pictures\(onPlan(planName)). \(roomAdvice)"
        }
        let limitText = kind == .meetingMinutes ? (limit.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(limit / 60)) hour\(limit == 60 ? "" : "s")" : "\(Int(limit)) minutes") : "\(Int(limit))"
        return "That's all \(limitText) of this month's \(kind.displayWords)\(onPlan(planName)). \(nextStep(planName))"
    }

    /// " on the Pro plan", or nothing without a paid plan ("free" is never
    /// said to people; Wasee, 23 Dec).
    private static func onPlan(_ planName: String?) -> String {
        planName.map { " on the \($0) plan" } ?? ""
    }

    /// What someone can do once the month is used up. Control is the top plan.
    private static func nextStep(_ planName: String?) -> String {
        switch planName {
        case nil: return "Pick a plan for more, or it starts over next month."
        case DottieAccountPlan.AccountPlanName.control.displayName: return "It starts over next month."
        default: return "Upgrade for more, or it starts over next month."
        }
    }

    /// Minutes of meeting notes left this month, nil when there's no limit.
    static func meetingMinutesLeft(used: Double, limit: Double?) -> Double? {
        guard let limit else { return nil }
        return max(0, limit - used)
    }

    /// A meeting's length in whole minutes, counted up so a short one counts as one.
    static func meetingMinutes(from startDate: Date, to endDate: Date) -> Int {
        max(1, Int((endDate.timeIntervalSince(startDate) / 60).rounded(.up)))
    }

    // MARK: - The budget bar

    /// The name of the one bar people see, in `/account`'s used and limits.
    static let budgetName = "budget"

    /// How full the bar is, 0 to 100, or nil when the plan has no budget.
    static func budgetPercent(used: Double, limit: Double?) -> Int? {
        guard let limit else { return nil }
        guard limit > 0 else { return 100 }
        return min(100, max(0, Int((used / limit * 100).rounded(.down))))
    }

    /// What the user is told when the month's budget is spent, or nil.
    static func budgetRefusalMessage(used: Double, limit: Double?, planName: String?) -> String? {
        guard let limit, used >= limit else { return nil }
        return "You've used all of this month's Dottie\(onPlan(planName)). \(nextStep(planName))"
    }

    // MARK: - Marks waiting for their first request

    private static let lock = NSLock()
    nonisolated(unsafe) private static var pendingAmounts: [Kind: Int] = [:]

    /// Marks a start (or a meeting's minutes): the next Worker request in its
    /// cost categories carries the header, once. A new mark replaces an
    /// unused one, so a start whose request never went out isn't counted twice.
    static func markStart(_ kind: Kind, amount: Int = 1) {
        lock.lock()
        defer { lock.unlock() }
        pendingAmounts[kind] = amount
    }

    /// The header for a request in `costCategory`, taking the mark it uses.
    static func takeHeaderValue(forCostCategory costCategory: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let kind = Kind.allCases.first(where: { pendingAmounts[$0] != nil && $0.costCategories.contains(costCategory) }),
              let amount = pendingAmounts.removeValue(forKey: kind) else { return nil }
        return headerValue(kind: kind, amount: amount)
    }

    /// Drops every waiting mark (tests, signing out).
    static func forgetPendingMarks() {
        lock.lock()
        defer { lock.unlock() }
        pendingAmounts = [:]
    }
}
