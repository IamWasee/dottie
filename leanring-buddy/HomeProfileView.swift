//
//  HomeProfileView.swift
//  leanring-buddy
//
//  Home → Profile in the revamp's design (94b-more-you.js, profilePage):
//  Dottie's level, XP bar and day streak, what she's unlocked (and what's
//  still locked), the details she fills into forms, and any 24/7 jobs that
//  are running.
//

import SwiftUI

struct HomeProfileView: View {
    @ObservedObject var companionManager: CompanionManager
    @ObservedObject private var levels = DottieLevels.shared
    @ObservedObject private var keepWorking = DottieKeepWorking.shared
    @ObservedObject private var screenLock = DottieScreenLock.shared

    /// Five unlocks a row, 8 pt apart (profilePage's "Unlocks").
    private let unlockColumns = Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 5)

    var body: some View {
        VStack(spacing: 0) {
            HomePageHeader(title: "Profile")
            HomeMorePageColumn {
                levelCard
                statsRow

                VStack(alignment: .leading, spacing: 8) {
                    Text("Unlocks")
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    LazyVGrid(columns: unlockColumns, alignment: .leading, spacing: 8) {
                        ForEach(DottieLevels.unlockables) { unlockable in
                            unlockTile(unlockable)
                        }
                    }
                    Text("Click one to wear it, or tell Dottie \u{201C}wear the disco ball\u{201D}.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Notch effect")
                        .dottieTextStyle(.bodyEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    HStack(spacing: 6) {
                        ForEach(DottieNotchEffect.allCases, id: \.self) { effect in
                            notchEffectButton(effect)
                        }
                        Spacer(minLength: 0)
                    }
                    Text("Shows around the notch when it opens.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }

                HomeFormDetailsSection()

                HomeMoreGroup(title: "24/7 jobs") {
                    if keepWorking.activeJobs.isEmpty {
                        HomeMoreRow(
                            title: "None running",
                            subtitle: "Ask Dottie something like \u{201C}keep working on this all night until it\u{2019}s done\u{201D} and a Dot keeps at it while your Mac stays awake.",
                            trailing: { EmptyView() }
                        )
                    }
                    ForEach(Array(keepWorking.activeJobs.enumerated()), id: \.element.id) { jobIndex, job in
                        if jobIndex > 0 { HomeMoreRowDivider() }
                        keepWorkingRow(job)
                    }
                }
                if !keepWorking.activeJobs.isEmpty {
                    HomeMoreIntro(text: "Your Mac won\u{2019}t go to sleep on its own while these run. The screen can still turn off.")
                }
                if screenLock.isLocked {
                    Text("Your screen is locked: Dots keep going, and screen jobs wait until you unlock.")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.warningText)
                }
            }
        }
    }

    // MARK: - Level

    /// Level, name, XP bar and day streak (profilePage's "Level").
    private var levelCard: some View {
        HomeMoreCard(cornerRadius: 12, padding: EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(DS.Colors.accent)
                    Text("\(levels.level)")
                        .dottieTextStyle(.title3)
                        .foregroundColor(.white)
                }
                .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 6) {
                    Text(levels.levelName)
                        .dottieTextStyle(.headline)
                        .foregroundColor(DS.Colors.textPrimary)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(DS.Colors.surface3)
                            Capsule().fill(DS.Colors.accent)
                                .frame(width: geometry.size.width * min(1, max(0, levels.progressToNextLevel)))
                        }
                    }
                    .frame(height: 6)
                    Text(HomeMorePagesPlan.experienceLine(totalExperience: levels.totalXP, experienceToNextLevel: levels.xpToNextLevel, nextLevel: levels.level + 1))
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                VStack(spacing: 1) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 18))
                        .foregroundColor(levels.streakDays > 0 ? DS.Colors.warning : DS.Colors.textTertiary)
                    Text("\(levels.streakDays) day\(levels.streakDays == 1 ? "" : "s")")
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(DS.Colors.textPrimary)
                    Text("best \(levels.bestStreakDays)")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                }
                .help("Days in a row Dottie did something for you")
            }
        }
    }

    private var statsRow: some View {
        HStack(spacing: 12) {
            stat("Screen jobs", levels.counts[DottieLevels.Event.screenJob.rawValue] ?? 0)
            stat("Dot tasks", levels.counts[DottieLevels.Event.helperTask.rawValue] ?? 0)
            stat("Guides", levels.counts[DottieLevels.Event.guide.rawValue] ?? 0)
            stat("Games won", levels.counts[DottieLevels.Event.gameWon.rawValue] ?? 0)
        }
    }

    private func stat(_ label: String, _ value: Int) -> some View {
        HomeMoreCard(padding: EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(value)")
                    .dottieTextStyle(.title3)
                    .foregroundColor(DS.Colors.textPrimary)
                Text(label)
                    .dottieTextStyle(.caption)
                    .foregroundColor(DS.Colors.textTertiary)
            }
        }
    }

    // MARK: - Unlocks

    private func isWearing(_ unlockable: DottieLevels.Unlockable) -> Bool {
        if case .notchEffect(let effect) = unlockable.kind { return levels.notchEffect == effect }
        return false
    }

    /// A 44 pt unlock tile: its picture, name and kind; greyed with a lock
    /// and the level it opens at; the one worn has an accent ring.
    private func unlockTile(_ unlockable: DottieLevels.Unlockable) -> some View {
        let isUnlocked = levels.isUnlocked(unlockable)
        let isWorn = isWearing(unlockable)
        return Button {
            guard isUnlocked else { return }
            _ = levels.wear(unlockable.name, cursorPet: companionManager.cursorPet)
        } label: {
            HStack(spacing: 8) {
                if isUnlocked {
                    Image(unlockable.artworkName)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 12))
                        .foregroundColor(DS.Colors.textTertiary)
                        .frame(width: 20, height: 20)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(unlockable.name.capitalized)
                        .dottieTextStyle(.captionEmphasised)
                        .foregroundColor(isUnlocked ? DS.Colors.textPrimary : DS.Colors.textTertiary)
                        .lineLimit(1)
                    Text(isUnlocked ? (isWorn ? "Wearing" : unlockable.kindLabel) : "Level \(unlockable.level)")
                        .dottieTextStyle(.caption)
                        .foregroundColor(DS.Colors.textTertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .frame(height: 44)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isUnlocked ? DS.Colors.surface1 : DS.Colors.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isWorn ? DS.Colors.accent : DS.Colors.borderSubtle, lineWidth: isWorn ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerCursor(isEnabled: isUnlocked)
        .help(isUnlocked ? "Wear \(unlockable.name)" : "Unlocks at level \(unlockable.level)")
    }

    private func notchEffectButton(_ effect: DottieNotchEffect) -> some View {
        let unlockable = DottieLevels.unlockables.first { $0.kind == .notchEffect(effect) }
        let isAvailable = unlockable.map(levels.isUnlocked) ?? true
        return DottieChip(
            title: effect.displayName,
            systemImageName: isAvailable ? nil : "lock.fill",
            isSelected: levels.notchEffect == effect
        ) {
            levels.setNotchEffect(effect)
        }
        .disabled(!isAvailable)
        .help(isAvailable ? effect.displayName : "Unlocks at level \(unlockable?.level ?? 1)")
    }

    // MARK: - 24/7

    private func keepWorkingRow(_ job: ClickyRoutine) -> some View {
        HomeMoreRow(
            title: job.title,
            subtitle: jobDetail(job),
            leading: { HomeMoreIconTile(systemImageName: "moon.stars", size: 32, colourFamily: DotPalette.indigo) },
            trailing: {
                DottieKitButton(title: "Stop", kind: .secondary) {
                    keepWorking.stop(matching: job.title)
                }
            }
        )
    }

    private func jobDetail(_ job: ClickyRoutine) -> String {
        let helperName = companionManager.clickyRoster.agent(withID: job.agentID)?.name ?? "A Dot"
        var detail = "\(helperName) · \(job.cadenceDescription) · \(job.runCount) run\(job.runCount == 1 ? "" : "s")"
        if let endsAt = job.keepWorking?.endsAt {
            detail += " · until \(endsAt.formatted(date: .omitted, time: .shortened))"
        }
        if job.keepWorking?.untilDone == true {
            detail += " · stops when done"
        }
        return detail
    }
}
