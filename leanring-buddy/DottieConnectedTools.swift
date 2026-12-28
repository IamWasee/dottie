//
//  DottieConnectedTools.swift
//  leanring-buddy
//
//  Lets Dottie (and helpers that take registry tools) use the apps
//  connected in Home → Tools: `apps_and_tools` says what's connected and
//  what each app can do, `use_app_tool` runs one of an app's tools.
//  Helpers also hear which command-line tools are on the Mac.
//

import Foundation

@MainActor
enum DottieConnectedTools: DottieToolModule {
    /// Longest answer handed back, so a big page can't swamp the reply.
    private static let maximumResultLength = 6000

    static var tools: [DottieTool] {
        [
            DottieTool(
                name: "apps_and_tools",
                description: "Lists the apps the user connected (Notion, GitHub, Slack, a browser…) and the tools each one has. Give `app` to see that app's tools and their arguments.",
                parameters: [
                    "type": "OBJECT",
                    "properties": [
                        "app": ["type": "STRING", "description": "An app's name from the list, to see its tools in detail. Leave out for the list."]
                    ]
                ],
                run: { arguments in
                    let store = DottieToolsStore.shared
                    if let app = arguments.dottieString("app") {
                        return await store.toolDetailsForAssistant(server: app)
                    }
                    return await store.summaryForAssistant()
                }
            ),
            DottieTool(
                name: "use_app_tool",
                description: "Runs one tool of a connected app. Check apps_and_tools first for the app's tool names and arguments. Try this before doing the same thing on the screen.",
                parameters: [
                    "type": "OBJECT",
                    "properties": [
                        "app": ["type": "STRING", "description": "The app's name, as apps_and_tools lists it."],
                        "tool": ["type": "STRING", "description": "The tool's exact name."],
                        "arguments": ["type": "STRING", "description": "The tool's arguments as a JSON object, like {\"query\": \"budget\"}. Use {} for none."]
                    ],
                    "required": ["app", "tool"]
                ],
                run: { arguments in
                    await useAppTool(arguments)
                }
            )
        ]
    }

    static var helperPromptSection: String {
        DottieCLIToolsManager.helperInstructions
    }

    private static func useAppTool(_ arguments: [String: Any]) async -> String {
        let store = DottieToolsStore.shared
        guard let requestedApp = arguments.dottieString("app"),
              let toolName = arguments.dottieString("tool") else {
            return "say which app and which tool to use."
        }
        guard let serverName = store.matchServer(requestedApp) else {
            let summary = await store.summaryForAssistant()
            return "there's no connected app called \(requestedApp). " + summary
        }

        var toolArguments: [String: Any] = [:]
        if let argumentsObject = arguments["arguments"] as? [String: Any] {
            toolArguments = argumentsObject
        } else if let argumentsText = arguments.dottieString("arguments") {
            guard let argumentsData = argumentsText.data(using: .utf8),
                  let parsedArguments = try? JSONSerialization.jsonObject(with: argumentsData) as? [String: Any] else {
                return "the arguments must be a JSON object, like {\"query\": \"budget\"}."
            }
            toolArguments = parsedArguments
        }

        // A close-but-wrong tool name gets the real list back.
        var resolvedToolName = toolName
        if let knownTools = store.toolsByServer[serverName], !knownTools.contains(where: { $0.name == toolName }) {
            if let match = knownTools.first(where: { $0.name.caseInsensitiveCompare(toolName) == .orderedSame }) {
                resolvedToolName = match.name
            } else {
                let details = await store.toolDetailsForAssistant(server: serverName)
                return "\(serverName) has no tool called \(toolName). " + details
            }
        }

        let isGitHubServer = DottieGitHubLogin.isGitHubServer(store.config(for: serverName))
        if isGitHubServer, let rememberedArguments = DottieGitHubLogin.argumentsWithRememberedRepository(toolArguments) {
            toolArguments = rememberedArguments
        }
        var result = await store.callTool(server: serverName, tool: resolvedToolName, arguments: toolArguments)
        if isGitHubServer, DottieGitHubLogin.looksNotFound(result), resolvedToolName != "get_me" {
            // Who the token belongs to, so the model stops guessing owners
            // (and a broken sign-in shows up as one).
            let whoAmIResult = await store.callTool(server: serverName, tool: "get_me", arguments: [:])
            if let correctedResult = await retriedWithClosestRepository(
                store: store, serverName: serverName, toolName: resolvedToolName,
                toolArguments: toolArguments, whoAmIResult: whoAmIResult) {
                result = correctedResult
            } else {
                result += "\n" + DottieGitHubLogin.notFoundHint
                result += "\n" + DottieGitHubLogin.signedInAccountNote(fromGetMeResult: whoAmIResult)
            }
        }
        result = compactedJSONText(result)
        guard result.count > maximumResultLength else { return result }
        return String(result.prefix(maximumResultLength)) + "\n…(cut short; \(result.count) characters in all)"
    }

    /// After a GitHub 404 on a call that named a repository: lists the
    /// signed-in user's repositories, tries the closest name once ("dotty"
    /// → IamWasee/dottie, since speech writes Dottie as dotty), and
    /// remembers it when that works. Nil when nothing close was found or
    /// the retry failed too.
    private static func retriedWithClosestRepository(
        store: DottieToolsStore, serverName: String, toolName: String,
        toolArguments: [String: Any], whoAmIResult: String
    ) async -> String? {
        guard let requestedRepositoryName = toolArguments["repo"] as? String,
              let login = DottieGitHubLogin.login(fromGetMeResult: whoAmIResult) else { return nil }
        let searchResult = await store.callTool(
            server: serverName, tool: "search_repositories",
            arguments: ["query": "user:\(login)", "perPage": 100])
        let repositoryFullNames = DottieGitHubLogin.repositoryFullNames(inSearchResult: searchResult)
        let requestedOwner = toolArguments["owner"] as? String ?? ""
        guard let closestFullName = DottieGitHubLogin.closestRepositoryFullName(to: requestedRepositoryName, among: repositoryFullNames),
              closestFullName.caseInsensitiveCompare("\(requestedOwner)/\(requestedRepositoryName)") != .orderedSame,
              let correctedArguments = DottieGitHubLogin.arguments(toolArguments, pointingAt: closestFullName) else { return nil }
        let retriedResult = await store.callTool(server: serverName, tool: toolName, arguments: correctedArguments)
        guard !DottieGitHubLogin.looksNotFound(retriedResult) else { return nil }
        DottieGitHubLogin.rememberRepository(fullName: closestFullName, forSpokenName: requestedRepositoryName)
        return "(there's no \(requestedOwner)/\(requestedRepositoryName); this is \(closestFullName), the user's closest repository name. say which one you used.)\n" + retriedResult
    }

    /// Many apps answer with pretty-printed JSON; the indents and empty
    /// fields are often half of it, and every character slows the spoken
    /// answer. Same data, without the padding. Anything else stays as is.
    private static func compactedJSONText(_ resultText: String) -> String {
        let trimmedText = resultText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let firstCharacter = trimmedText.first, firstCharacter == "{" || firstCharacter == "[",
              let resultData = trimmedText.data(using: .utf8),
              let parsedObject = try? JSONSerialization.jsonObject(with: resultData),
              let compactData = try? JSONSerialization.data(withJSONObject: withoutEmptyValues(parsedObject), options: [.withoutEscapingSlashes]),
              let compactText = String(data: compactData, encoding: .utf8),
              compactText.count < trimmedText.count else { return resultText }
        return compactText
    }

    /// Drops nulls, empty strings, empty lists and empty objects.
    private static func withoutEmptyValues(_ value: Any) -> Any {
        if let dictionary = value as? [String: Any] {
            var keptValues: [String: Any] = [:]
            for (key, childValue) in dictionary {
                let cleanedValue = withoutEmptyValues(childValue)
                if cleanedValue is NSNull { continue }
                if let text = cleanedValue as? String, text.isEmpty { continue }
                if let list = cleanedValue as? [Any], list.isEmpty { continue }
                if let object = cleanedValue as? [String: Any], object.isEmpty { continue }
                keptValues[key] = cleanedValue
            }
            return keptValues
        }
        if let list = value as? [Any] {
            return list.map(withoutEmptyValues)
        }
        return value
    }
}
