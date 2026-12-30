//
//  DottieRequestKnowHow.swift
//  leanring-buddy
//
//  What Claude needs to know beyond the short rules in
//  DottieTalkerProtocol.requestSystemPrompt: which tool each kind of ask
//  goes to, and what's set up on this Mac (connected apps, learned jobs,
//  projects, devices). All of it used to sit in the long prompt written for
//  Gemini Live, which nothing sent any more (the teardown, 27 Dec), so
//  "how do I…" never reached the guide and Dottie forgot what she had
//  learned by watching. Kept short: it rides along with every request.
//  Foundation only, so it can be unit tested.
//

import Foundation

nonisolated enum DottieRequestKnowHow {
    /// The arguments of the tools the rules name, as use_tool takes them.
    /// Naming a tool without them made Claude skip find_tool and guess
    /// (the pre-ship check, 30 Dec: "remember" without its fact, then a
    /// calendar event without its start). Tests hold each one against the
    /// tool's own declaration, and every tool the rules name to be here.
    static let argumentsByToolName: [(toolName: String, argumentsJSON: String)] = [
        ("guide_user", #"{"goal": "…", "mode": "steps"}"#),
        ("remember", #"{"fact": "…"}"#),
        ("recall_memory", #"{"query": "…"}"#),
        ("ask_brain", #"{"question": "…"}"#),
        ("send_to_higher_model", #"{"question": "…"}"#),
        ("check_helper", #"{"helper_name": "…"}"#),
        ("save_app_lesson", #"{"app": "…", "lesson": "…"}"#),
        ("read_closely", #"{"what": "…"}"#),
        ("get_schedule", #"{"start": "YYYY-MM-DDTHH:MM", "end": "YYYY-MM-DDTHH:MM"}"#),
        ("add_calendar_event", #"{"title": "…", "start": "YYYY-MM-DDTHH:MM"}"#),
        ("form_details", #"{"action": "list"}"#),
        ("watch_and_learn", #"{"action": "start", "note": "…"}"#),
        ("away_mode", #"{"action": "on"}"#),
        ("about_me", #"{"action": "how_to", "about": "…"}"#)
    ]

    /// The same on every request, so it stays in Claude's prompt cache.
    static let rules = """
    which tool for what (run the ones not in your list with use_tool):
    - "how do i…", "where do i…", "walk me through…" in an app: guide_user, mode steps; a tour or rundown: mode tour. never teach an app from memory, it changes. during a guide, next or done is guide_next, stop is stop_guide.
    - they correct you about how an app works: save_app_lesson. their own form details: form_details. "remember this": remember. "what was i doing yesterday": recall_memory. their files, folders or repos: ask_brain. their day: get_schedule, a new event: add_calendar_event.
    - helpers change without you: call list_helpers or check_helper before saying how one is doing, and give more work on something to the helper that made it. never say a helper is on it without start_helper. on-screen work is never a helper's.
    - "watch me do this": watch_and_learn. doing again what you learned that way is do_task_on_screen. "when i say x, do y": do y now, the app keeps the shortcut.
    - leaving the mac or back: away_mode. about yourself, your settings or a permission: about_me, never a guess. small print or maths on screen: read_closely first. a hard question about what's on screen: send_to_higher_model.
    \(DottieWorkRoutes.voiceAskBeforeSayingNo)
    use_tool's arguments_json, with exactly these names: \(argumentsByToolName.map { "\($0.toolName) \($0.argumentsJSON)" }.joined(separator: "; ")). any other tool not in your list: find_tool first, never guess its arguments.
    asked for something you did before: do it again. if a tool fails, try one other way before saying so, and say what you tried.
    """

    /// What's on this Mac right now. Every part may be empty.
    struct Facts {
        var brainAnswers = ""
        var connectedApps: [(name: String, toolNames: [String])] = []
        var watchedJobs: [String] = []
        var smartReplayLines: [String] = []
        var projectNames: [String] = []
        var savedPictureCount = 0
        var routinesLine = ""
        var smartHomeSummary = ""
        var isNewUser = false
    }

    static let longestFactsText = 3_500
    private static let mostToolNamesPerApp = 20

    static func factsText(_ facts: Facts) -> String {
        var lines: [String] = []
        if !facts.connectedApps.isEmpty {
            let appLines = facts.connectedApps.map { app -> String in
                guard !app.toolNames.isEmpty else { return app.name }
                let moreText = app.toolNames.count > mostToolNamesPerApp ? ", …" : ""
                return "\(app.name) (\(app.toolNames.prefix(mostToolNamesPerApp).joined(separator: ", "))\(moreText))"
            }
            lines.append("connected apps, tried before the screen, with use_app_tool (apps_and_tools gives arguments): " + appLines.joined(separator: "; "))
        }
        if !facts.watchedJobs.isEmpty {
            lines.append("jobs you learned by watching them: " + facts.watchedJobs.joined(separator: ", "))
        }
        if !facts.smartReplayLines.isEmpty {
            lines.append("smart replays (use_tool smart_replays run): " + facts.smartReplayLines.joined(separator: ", "))
        }
        if !facts.projectNames.isEmpty {
            lines.append("their projects (start_helper's project): " + facts.projectNames.joined(separator: ", "))
        }
        if facts.savedPictureCount > 0 {
            lines.append("\(facts.savedPictureCount) saved pictures; use_tool find_pictures names them, and do_task_on_screen's reference_images takes a name")
        }
        if !facts.routinesLine.isEmpty { lines.append(facts.routinesLine) }
        if !facts.smartHomeSummary.isEmpty {
            lines.append("smart home (use_tool control_device): " + facts.smartHomeSummary.replacingOccurrences(of: "\n", with: "; "))
        }
        if facts.isNewUser { lines.append("they're new: after your first answer, offer a quick tour in a few words") }
        // Last, so it's what gives way when there's too much.
        if !facts.brainAnswers.isEmpty {
            lines.append("already found out for them (look again at what changes):\n" + facts.brainAnswers)
        }
        guard !lines.isEmpty else { return "" }
        return String(("on this mac:\n- " + lines.joined(separator: "\n- ")).prefix(longestFactsText))
    }

    static func section(_ facts: Facts) -> String {
        let hereText = factsText(facts)
        return hereText.isEmpty ? rules : rules + "\n" + hereText
    }
}
