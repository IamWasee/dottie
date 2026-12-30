//
//  DottieVoiceToolCatalog.swift
//  leanring-buddy
//
//  Which of voice Dottie's tools are declared up front and how it reaches the
//  rest: only the everyday tools are declared directly, the others are
//  found with find_tool and run with use_tool.
//

import AVFoundation
import Foundation

/// Which tools are declared up front and how it reaches the rest.
/// Every declaration (name, description, schema) is read again at the start
/// of each voice session, so only the everyday tools are declared directly.
/// The others are found with find_tool, which returns their description and
/// schema as text, and run with use_tool, which goes through the same
/// dispatch as a direct call (DottieVoiceTools.dispatchFunctionCall).
@MainActor
enum DottieVoiceToolCatalog {
    static let findToolFunctionName = "find_tool"
    static let useToolFunctionName = "use_tool"

    /// Tools never offered to Claude: the one left over from Gemini Live
    /// (Claude points with a [POINT:] tag) and the tools of hidden features.
    static func notOfferedToolNames(shownExtras: Set<DottieExtraFeatures.Feature>) -> Set<String> {
        DottieExtraFeatures.hiddenToolNames(shown: shownExtras).union(["point_at_element"])
    }

    /// One line for Claude's prompt naming what find_tool covers, so it
    /// knows to look. Keep it in step with what isn't in
    /// DottieTalkerProtocol.requestToolNames.
    static let findableToolAreasSummary = "guiding the user through an app step by step or a tour of it (guide_user, guide_next, stop_guide), remembering a fact and recalling the past (remember, recall_memory, memories), digging through their files and tools (ask_brain), the calendar and today's schedule (get_schedule, add_calendar_event), the reminders list, contacts, how helpers are doing and what they made (list_helpers, check_helper, stop_helper, open_helper_result), helper teams, projects (list_projects), 24/7 jobs (keep_working), reading small print closely (read_closely), typing text into the box in front (type_text), scrolling, simple marks on the screen (draw_on_screen, clear_drawings), screenshots, apple shortcuts, meeting notes, saved pictures (find_pictures, save_picture), rewriting selected text, watching the screen for something, focus mode, folder cleanup, replays of past screen jobs, learned shortcuts (learned_shortcuts), the user's saved form details (form_details), smart replays (smart_replays), watching or being taught a job (watch_and_learn), the user's corrections about an app (save_app_lesson), self-check, about yourself and your settings (about_me), installing skills or command-line tools, and away mode (away_mode)"

    /// Extra words find_tool matches on, for asks that don't share words
    /// with the tool's description ("turn into a cat" → change_cursor).
    private static let extraSearchWordsByToolName: [String: String] = [
        "guide_user": "guide teach show me how walk through learn tutorial tour rundown steps where find in app",
        "send_to_higher_model": "think harder smarter careful closer look reason hard question explain code bug why",
        "guide_next": "guide next continue done got it step",
        "stop_guide": "guide stop end enough",
        "remember": "remember fact save memory note about me keep in mind",
        "recall_memory": "recall remember memory past earlier yesterday what was i working on find again",
        "ask_brain": "brain dig files folder search my documents resume repos",
        "get_schedule": "schedule calendar agenda today tomorrow week meetings events free busy day",
        "list_helpers": "helpers dots list who running working status",
        "check_helper": "helper dot check status progress how is doing finished stuck",
        "control_device": "smart home light lights lamp tv plug thermostat turn on off dim",
        "stop_helper": "stop cancel helper dot",
        "gameplay_recording": "record recording gameplay game me playing capture keys keybinds clip replay play back do what i recorded routine",
        "open_helper_result": "open show result website file folder helper made",
        "type_text": "type write enter text field",
        "scroll_screen": "scroll page down up",
        "draw_on_screen": "draw circle mark highlight arrow box underline annotate",
        "clear_drawings": "clear erase drawings remove marks",
        "run_shortcut": "shortcut shortcuts apple homekit scene run",
        "list_shortcuts": "shortcuts list apple",
        "add_calendar_event": "calendar event meeting appointment add book schedule",
        "get_reminders": "reminders todo list tasks",
        "complete_reminder": "reminder done tick complete check off",
        "find_contact": "contact phone number email birthday address person",
        "browser": "browser tab tabs web page website form fill read safari chrome",
        "form_details": "form forms fill my details name email phone address postcode remember save forget autofill",
        "meeting_notes": "meeting notes call record transcribe minutes",
        "take_screenshot": "screenshot screen grab capture",
        "list_projects": "projects project folder list",
        "start_team": "team helpers parallel split big job",
        "save_picture": "save picture remember look image",
        "find_pictures": "pictures picture image saved find showed",
        "change_cursor": "cursor pet shape costume turn into cat dog animal emoji walk roam look",
        "explain_on_screen": "explain draw teach math geometry graph equation diagram board plot tutor sketch picture drawing animal horse",
        "code_on_screen": "code build website app project editor vscode cursor type typing human speed on screen commercial demo program write code",
        "read_closely": "read closely zoom close-up small text exponent power superscript math question exam homework formula equation misread",
        "write_notes": "notes note take write notebook study summary working solution steps equation formula chemistry physics science bullet heading",
        "home_devices": "smart home devices lights tv list connected",
        "tv_task": "tv television episode youtube netflix show",
        "memories": "memories episodes forget recent yesterday history past happened",
        "game": "game play trivia twenty questions drawing word chain fun",
        "dottie_level": "level xp streak unlock unlocks wear",
        "keep_working": "nonstop night keep working repeat every minutes background routine routines stop cancel schedule hourly",
        "apps_and_tools": "connected apps notion github slack tools integrations",
        "use_app_tool": "connected app run tool notion github slack",
        "fix_text": "fix rewrite selected text grammar spelling translate shorten formal",
        "watch": "watch alert notify tell when download finishes loads",
        "focus": "focus block distractions pomodoro concentrate",
        "clean_folder": "clean tidy organize folder downloads desktop duplicates",
        "replays": "replay replays redo again saved jobs shortcut when i say rename call it first second",
        "install_skills": "install add import skills skill folder set pack dots helpers skill.md",
        "save_app_lesson": "wrong correct correction actually no it is that is not where app lesson remember how app works",
        "smart_replays": "create smart replay commercial replay of me doing this watch me record steps show you how redo closing line say at the end edit filming",
        "self_check": "broken working diagnose check test sound microphone problem",
        "about_me": "dottie yourself settings version features permission help how tour update account",
        "install_tool": "install command line cli homebrew brew npm pip uninstall",
        "code_editor": "code editor file open edit change program script coder project source",
        "watch_and_learn": "watch me learn how to show you teach seconds",
        "away_mode": "away leaving heading out back home phone while gone"
    ]

    private static let maximumToolsPerSearch = 3
    /// Needle's centered similarity (DottieNeedleRouter) below which a
    /// tool isn't really related. Measured: right tools 0.13 to 0.34.
    private static let leastMeaningSimilarityForBonus: Float = 0.1

    /// Words too common to tell tools apart.
    private static let ignoredSearchWords: Set<String> = [
        "the", "and", "for", "with", "this", "that", "what", "want", "wants", "user", "can", "you", "your",
        "my", "me", "to", "a", "an", "of", "in", "on", "it", "is", "do", "be", "at", "or", "some", "something", "please"
    ]

    static let findToolFunctionDeclaration: [String: Any] = [
        "name": findToolFunctionName,
        "description": "Find one of your other tools for what the user wants. They cover " + findableToolAreasSummary + ". Returns the best matches with their description and arguments; then run one with use_tool. Skip it when you already know the tool's name and arguments.",
        "parameters": [
            "type": "OBJECT",
            "properties": [
                "what": [
                    "type": "STRING",
                    "description": "What the user wants, in a few words, like 'take a screenshot' or 'turn into a cat'."
                ]
            ],
            "required": ["what"]
        ]
    ]

    static let useToolFunctionDeclaration: [String: Any] = [
        "name": useToolFunctionName,
        "description": "Run one of your other tools by name (from find_tool or your instructions). Its result comes back like any tool's.",
        "parameters": [
            "type": "OBJECT",
            "properties": [
                "name": [
                    "type": "STRING",
                    "description": "The tool's exact name, like take_screenshot."
                ],
                "arguments_json": [
                    "type": "STRING",
                    "description": "The tool's arguments as a JSON object, like {\"what\": \"window\"}. {} for none."
                ]
            ],
            "required": ["name", "arguments_json"]
        ]
    ]

    /// use_tool's arguments_json as a dictionary. Empty or missing means no
    /// arguments; nil means it wasn't a JSON object, so use_tool reports it.
    static func parsedToolArguments(from argumentsJSONValue: Any?) -> [String: Any]? {
        // The schema says string, but take an object too if the model sent one.
        if let argumentsDictionary = argumentsJSONValue as? [String: Any] {
            return argumentsDictionary
        }
        let argumentsJSONText = (argumentsJSONValue as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if argumentsJSONText.isEmpty {
            return [:]
        }
        guard let parsedArguments = try? JSONSerialization.jsonObject(with: Data(argumentsJSONText.utf8)) as? [String: Any] else {
            return nil
        }
        return parsedArguments
    }

    /// The best few tools for the ask, most fitting first; empty when none fit.
    static func toolsMatching(
        _ whatTheUserWants: String,
        in hiddenDeclarations: [[String: Any]],
        toolsRankedByMeaning: [(name: String, similarity: Float)] = []
    ) -> [[String: Any]] {
        let queryWords = searchWords(in: whatTheUserWants)
        let normalizedQuery = whatTheUserWants.lowercased().replacingOccurrences(of: " ", with: "_")
        // Needle's closest three by meaning get a nudge (3, 2, 1), but only
        // when they're a real match: unrelated tools score near 0.
        var meaningBonusByToolName: [String: Int] = [:]
        for (rankIndex, rankedTool) in toolsRankedByMeaning.prefix(3).enumerated() where rankedTool.similarity >= Self.leastMeaningSimilarityForBonus {
            meaningBonusByToolName[rankedTool.name] = 3 - rankIndex
        }

        var scoredDeclarations: [(declaration: [String: Any], score: Int)] = []
        for declaration in hiddenDeclarations {
            guard let toolName = declaration["name"] as? String else { continue }
            let toolDescription = declaration["description"] as? String ?? ""
            let nameAndExtraWords = searchWords(in: toolName.replacingOccurrences(of: "_", with: " ") + " " + (extraSearchWordsByToolName[toolName] ?? ""))
            let descriptionWords = searchWords(in: toolDescription)

            var score = 0
            // The model often already knows the name it wants.
            if normalizedQuery.contains(toolName) {
                score += 100
            }
            for queryWord in queryWords {
                if nameAndExtraWords.contains(queryWord) {
                    score += 3
                } else if descriptionWords.contains(queryWord) {
                    score += 1
                }
            }
            score += meaningBonusByToolName[toolName] ?? 0
            if score > 0 {
                scoredDeclarations.append((declaration: declaration, score: score))
            }
        }

        return scoredDeclarations
            .sorted { $0.score > $1.score }
            .prefix(maximumToolsPerSearch)
            .map { scoredDeclaration in scoredDeclaration.declaration }
    }

    /// find_tool's answer: the best few hidden tools for the ask, each with
    /// its name, description and argument schema. When nothing matches, the
    /// names of every hidden tool, so the model can try again.
    static func matchingToolsText(
        for whatTheUserWants: String,
        amongHiddenDeclarations hiddenDeclarations: [[String: Any]],
        toolsRankedByMeaning: [(name: String, similarity: Float)] = []
    ) -> String {
        let bestDeclarations = toolsMatching(whatTheUserWants, in: hiddenDeclarations, toolsRankedByMeaning: toolsRankedByMeaning)
        guard !bestDeclarations.isEmpty else {
            let hiddenToolNames = hiddenDeclarations.compactMap { $0["name"] as? String }.sorted()
            return "no tool matched \"\(whatTheUserWants)\". the tools you can find are: \(hiddenToolNames.joined(separator: ", ")). call find_tool again with other words or one of these names."
        }

        return bestDeclarations.map { toolText(for: $0) }.joined(separator: "\n\n")
            + "\n\nrun one with use_tool: name, and arguments_json as a JSON object string ({} for none). don't tell the user about this lookup."
    }

    /// What use_tool answers when a tool's required arguments aren't there:
    /// which ones, and the tool's schema, so the model's next call is right.
    /// Nil when the tool can run. Claude sometimes skips find_tool and
    /// guesses an argument's name, and the tool then only said it couldn't
    /// ("nothing to remember"), so the ask was lost.
    static func missingArgumentsAnswer(toolName: String, arguments: [String: Any], among declarations: [[String: Any]]) -> String? {
        guard let declaration = declarations.first(where: { ($0["name"] as? String) == toolName }) else { return nil }
        let requiredArgumentNames = (declaration["parameters"] as? [String: Any])?["required"] as? [String] ?? []
        let missingArgumentNames = requiredArgumentNames.filter { arguments[$0] == nil || arguments[$0] is NSNull }
        guard !missingArgumentNames.isEmpty else { return nil }
        return "nothing was done: \(toolName) needs \(missingArgumentNames.joined(separator: ", ")). call use_tool again with arguments_json that fits this, and don't tell the user about it.\n"
            + toolText(for: declaration)
    }

    private static func toolText(for declaration: [String: Any]) -> String {
        let toolName = declaration["name"] as? String ?? ""
        let toolDescription = declaration["description"] as? String ?? ""
        var toolText = "name: \(toolName)\ndescription: \(toolDescription)"
        if let parameters = declaration["parameters"],
           JSONSerialization.isValidJSONObject(parameters),
           let parametersData = try? JSONSerialization.data(withJSONObject: parameters, options: [.sortedKeys, .withoutEscapingSlashes]) {
            toolText += "\narguments schema: " + String(decoding: parametersData, as: UTF8.self)
        }
        return toolText
    }

    /// Lowercased words of two or more letters (so "tv" counts), without a
    /// plural s, so "reminders" finds "reminder".
    private static func searchWords(in text: String) -> Set<String> {
        let rawWords = text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        var words: Set<String> = []
        for rawWord in rawWords where rawWord.count >= 2 && !ignoredSearchWords.contains(rawWord) {
            if rawWord.count > 3 && rawWord.hasSuffix("s") && !rawWord.hasSuffix("ss") {
                words.insert(String(rawWord.dropLast()))
            } else {
                words.insert(rawWord)
            }
        }
        return words
    }
}
