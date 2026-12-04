//
//  HomeDotsPlan.swift
//  leanring-buddy
//
//  The pure parts of the revamp's Dots page (design step 4, 50-dots.js and
//  52-dot-tabs.js): which state a Dot is in (working, needs you, done,
//  failed, idle) and which filter shows it, the short time beside it in the
//  list, and its Activity tab built from its chat: the latest task, the
//  steps it took as a checklist, its latest answer and the tasks before.
//  Kept apart from the views so they can be tested.
//

import Foundation

enum HomeDotsPlan {
    enum DotState: Equatable {
        case working
        case needsYou
        case done
        case failed
        case idle
    }

    /// The list's chips: All, Working, Needs me, Done.
    enum ListFilter: Int, CaseIterable {
        case all
        case working
        case needsMe
        case done

        var title: String {
            switch self {
            case .all: return "All"
            case .working: return "Working"
            case .needsMe: return "Needs me"
            case .done: return "Done"
            }
        }

        /// A failed Dot needs the user too, so it shows under Needs me.
        func shows(_ dotState: DotState) -> Bool {
            switch self {
            case .all: return true
            case .working: return dotState == .working
            case .needsMe: return dotState == .needsYou || dotState == .failed
            case .done: return dotState == .done
            }
        }
    }

    /// Working beats everything; then a question or approval it's waiting
    /// on; then how its latest turn ended (an error, or an answer); a Dot
    /// with nothing yet is idle.
    static func dotState(isRunning: Bool, isWaitingForTheUser: Bool, latestMessageKind: ClickyAgentTranscriptItem.Kind?) -> DotState {
        if isRunning { return .working }
        if isWaitingForTheUser { return .needsYou }
        switch latestMessageKind {
        case .error: return .failed
        case .assistant: return .done
        default: return .idle
        }
    }

    /// The kind of a Dot's latest message that says how its work stands
    /// (tool steps, status lines and run markers don't).
    static func latestMessageKind(in transcript: [ClickyAgentTranscriptItem]) -> ClickyAgentTranscriptItem.Kind? {
        transcript.last { [.assistant, .error, .user, .computerUseRequest, .needsApproval].contains($0.kind) }?.kind
    }

    /// "6 min" while it's recent, the time today, "Yesterday", the weekday
    /// this week, else the day and month.
    static func listTimeText(lastActivityAt: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let secondsAgo = now.timeIntervalSince(lastActivityAt)
        if secondsAgo < 60 { return "now" }
        if secondsAgo < 3600 { return "\(Int(secondsAgo / 60)) min" }
        let dateFormatter = DateFormatter()
        dateFormatter.locale = locale
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        if calendar.isDate(lastActivityAt, inSameDayAs: now) {
            dateFormatter.timeStyle = .short
            dateFormatter.dateStyle = .none
            return dateFormatter.string(from: lastActivityAt)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(lastActivityAt, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        dateFormatter.setLocalizedDateFormatFromTemplate(secondsAgo < 6 * 86_400 ? "EEE" : "dMMM")
        return dateFormatter.string(from: lastActivityAt)
    }

    // MARK: - Activity

    enum StepState: Equatable {
        case done
        case failed
        case inProgress
    }

    struct ActivityStep: Equatable {
        let text: String
        let state: StepState
    }

    struct EarlierTask: Equatable {
        let text: String
        let startedAt: Date
        let isRoutineRun: Bool
    }

    struct Activity: Equatable {
        /// What the latest task asked (the user's message or the routine run).
        let taskText: String?
        let steps: [ActivityStep]
        let latestReply: String?
        let earlierTasks: [EarlierTask]
    }

    /// How many earlier tasks the Activity tab lists.
    static let maximumEarlierTaskCount = 5
    /// Steps beyond this are counted, not listed, so a long job stays readable.
    static let maximumListedStepCount = 12

    /// The Activity tab from a Dot's chat: everything after the last task
    /// it was given (a user message or a routine run starting).
    static func activity(from transcript: [ClickyAgentTranscriptItem], isRunning: Bool) -> Activity {
        let taskStartIndices = transcript.indices.filter { transcript[$0].kind == .user || transcript[$0].kind == .routineRun }
        guard let latestTaskIndex = taskStartIndices.last else {
            return Activity(taskText: nil, steps: [], latestReply: nil, earlierTasks: [])
        }
        let itemsSinceTheTask = transcript[(latestTaskIndex + 1)...]
        let toolItems = itemsSinceTheTask.filter { $0.kind == .tool }
        var steps = toolItems.map { toolItem -> ActivityStep in
            let stepState: StepState
            switch toolItem.toolSucceeded {
            case .some(true): stepState = .done
            case .some(false): stepState = .failed
            case .none: stepState = isRunning ? .inProgress : .done
            }
            return ActivityStep(text: toolItem.text, state: stepState)
        }
        if steps.count > maximumListedStepCount {
            let leftOutCount = steps.count - maximumListedStepCount
            steps = [ActivityStep(text: "\(leftOutCount) earlier step\(leftOutCount == 1 ? "" : "s")", state: .done)]
                + steps.suffix(maximumListedStepCount)
        }
        let latestReply = itemsSinceTheTask.last { $0.kind == .assistant || $0.kind == .error }?.text
        let earlierTasks = taskStartIndices.dropLast().reversed().prefix(maximumEarlierTaskCount).map { taskIndex in
            EarlierTask(text: transcript[taskIndex].text, startedAt: transcript[taskIndex].createdAt,
                        isRoutineRun: transcript[taskIndex].kind == .routineRun)
        }
        return Activity(taskText: transcript[latestTaskIndex].text, steps: steps, latestReply: latestReply, earlierTasks: earlierTasks)
    }

    /// "step 4 of 7"-style progress isn't known ahead, so the status line
    /// says how many steps are done: "Working · 3 steps done · 6 min".
    static func statusLine(dotState: DotState, doneStepCount: Int, timeText: String) -> String {
        let stateText: String
        switch dotState {
        case .working: stateText = "Working"
        case .needsYou: stateText = "Needs you"
        case .done: stateText = "Done"
        case .failed: stateText = "Stopped with a problem"
        case .idle: stateText = "Ready for a task"
        }
        guard dotState != .idle else { return stateText }
        var parts = [stateText]
        if doneStepCount > 0 { parts.append(doneStepCount == 1 ? "1 step done" : "\(doneStepCount) steps done") }
        parts.append(timeText)
        return parts.joined(separator: " \u{00B7} ")
    }
}
