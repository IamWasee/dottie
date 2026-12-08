//
//  HomeSkillsPlan.swift
//  leanring-buddy
//
//  The pure parts of the revamp's Skills marketplace (design step 5,
//  60-skills.js and 62-skills-tabs.js): one list of things that give Dottie
//  and the Dots new abilities (skills, connectors to apps and services,
//  command-line tools), each with its maker, category, card line and
//  details; the search, type and category filters and the sort; a library
//  skill's readable name; and which of the user's own skills were learned
//  by watching. Kept apart from the views so they can be tested.
//

import Foundation

enum HomeSkillsPlan {
    enum Kind: Int, CaseIterable, Sendable {
        case skill
        case connector
        case tool

        var title: String {
            switch self {
            case .skill: return "Skill"
            case .connector: return "Connector"
            case .tool: return "Tool"
            }
        }
    }

    /// The type chips: All, Skills, Connectors, Tools.
    enum KindFilter: Int, CaseIterable, Sendable {
        case all
        case skills
        case connectors
        case tools

        var title: String {
            switch self {
            case .all: return "All"
            case .skills: return "Skills"
            case .connectors: return "Connectors"
            case .tools: return "Tools"
            }
        }

        func shows(_ kind: Kind) -> Bool {
            switch self {
            case .all: return true
            case .skills: return kind == .skill
            case .connectors: return kind == .connector
            case .tools: return kind == .tool
            }
        }
    }

    enum Category: String, CaseIterable, Sendable {
        case workAndOffice = "Work & office"
        case dataEntry = "Data entry"
        case writing = "Writing"
        case research = "Research"
        case files = "Files"
        case coding = "Coding"
        case design = "Design"
        case study = "Study"
        case fun = "Fun"
    }

    enum Maker: Equatable, Sendable {
        case dottie
        case you
        case community

        var title: String {
            switch self {
            case .dottie: return "by Dottie"
            case .you: return "by you"
            case .community: return "community"
            }
        }
    }

    enum SortOrder: Int, CaseIterable, Sendable {
        case popular
        case alphabetical

        var title: String {
            switch self {
            case .popular: return "Popular"
            case .alphabetical: return "A\u{2013}Z"
            }
        }
    }

    enum Source: Equatable, Sendable {
        case starterSkill(skillName: String)
        case librarySkill(skillName: String)
        case connectorPreset(presetID: String)
        case commandLineTool(toolID: String)
    }

    struct Item: Identifiable, Equatable, Sendable {
        let id: String
        let kind: Kind
        let name: String
        let maker: Maker
        let category: Category
        let summary: String
        let symbolName: String
        let badgeText: String?
        let isFeatured: Bool
        let whatItCanDo: [String]
        let exampleAsks: [String]
        let needs: [String]
        let source: Source

        /// "by Dottie", "community · Connector".
        var makerLine: String {
            kind == .skill ? maker.title : "\(maker.title) \u{00B7} \(kind.title)"
        }
    }

    /// A library skill's folder name read as words: "weekly-report" →
    /// "Weekly report", "watched-add-a-patient-in-openemr" → "Add a patient in openemr".
    static func displayName(fromSkillName skillName: String) -> String {
        var words = skillName.split(separator: "-").map(String.init)
        if words.first == "watched", words.count > 1 { words.removeFirst() }
        guard let firstWord = words.first else { return skillName }
        return ([firstWord.prefix(1).uppercased() + firstWord.dropFirst()] + words.dropFirst()).joined(separator: " ")
    }

    /// How-tos Dottie learned by watching are saved as "Watched: …" skills.
    static func isLearnedByWatching(skillName: String) -> Bool {
        skillName.hasPrefix("watched-")
    }

    static func item(for starterSkill: DottieStarterSkill) -> Item {
        Item(id: "skill:" + starterSkill.skillName, kind: .skill, name: starterSkill.displayName, maker: .dottie,
             category: starterSkill.category, summary: starterSkill.summary, symbolName: starterSkill.symbolName,
             badgeText: nil, isFeatured: starterSkill.isFeatured, whatItCanDo: starterSkill.whatItCanDo,
             exampleAsks: starterSkill.exampleAsks, needs: starterSkill.needs,
             source: .starterSkill(skillName: starterSkill.skillName))
    }

    /// A skill in the user's library that isn't one of Dottie's starters.
    static func item(forLibrarySkillNamed skillName: String, description: String) -> Item {
        let isWatched = isLearnedByWatching(skillName: skillName)
        return Item(id: "skill:" + skillName, kind: .skill, name: displayName(fromSkillName: skillName), maker: .you,
                    category: isWatched ? .workAndOffice : category(forWords: skillName + " " + description),
                    summary: description, symbolName: isWatched ? "eye" : "wand.and.stars",
                    badgeText: isWatched ? "Learned by watching" : nil, isFeatured: false,
                    whatItCanDo: [], exampleAsks: [], needs: [], source: .librarySkill(skillName: skillName))
    }

    static func item(forConnectorPresetID presetID: String, title: String, summary: String, symbolName: String,
                     needsKey: Bool, signsInInTheBrowser: Bool, launcher: String?) -> Item {
        var needs: [String] = []
        if signsInInTheBrowser { needs.append("Sign in once in your browser") }
        if needsKey { needs.append("A key from the service") }
        if launcher == "uvx" { needs.append("uv") }
        return Item(id: "connector:" + presetID, kind: .connector, name: title, maker: .community,
                    category: category(forWords: presetID + " " + title + " " + summary), summary: summary,
                    symbolName: symbolName, badgeText: nil, isFeatured: false, whatItCanDo: [], exampleAsks: [],
                    needs: needs, source: .connectorPreset(presetID: presetID))
    }

    static func item(forCommandLineToolID toolID: String, title: String, summary: String) -> Item {
        Item(id: "tool:" + toolID, kind: .tool, name: title, maker: .community,
             category: category(forWords: toolID + " " + title + " " + summary), summary: summary,
             symbolName: "terminal", badgeText: nil, isFeatured: false, whatItCanDo: [], exampleAsks: [],
             needs: ["Homebrew"], source: .commandLineTool(toolID: toolID))
    }

    /// A category from the words in a name and summary; Work & office when none fit.
    /// A keyword counts only as a whole word (or its plural), or as the start of a
    /// word when it's five letters or more, so "report" isn't read as "repo".
    static func category(forWords text: String) -> Category {
        let lowercasedText = text.lowercased()
        let textWords = lowercasedText.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        func textMentions(_ keyword: String) -> Bool {
            if keyword.contains(" ") { return lowercasedText.contains(keyword) }
            return textWords.contains { textWord in
                textWord == keyword || textWord == keyword + "s" || (keyword.count >= 5 && textWord.hasPrefix(keyword))
            }
        }
        let wordsByCategory: [(Category, [String])] = [
            (.coding, ["code", "git", "repo", "repositor", "database", "sql", "javascript", "python", "terminal", "programs", "deploy", "errors", "crash", "api"]),
            (.design, ["design", "figma", "picture", "image", "photo", "canva", "webflow", "colour", "color"]),
            (.files, ["file", "folder", "pdf", "drive", "dropbox", "download", "cloud storage", "trash", "finder"]),
            (.dataEntry, ["spreadsheet", "sheet", "csv", "json", "yaml", "data", "airtable", "form", "chart"]),
            (.research, ["search", "web page", "research", "wikipedia", "news", "reads any", "questions and answers"]),
            (.writing, ["write", "writing", "markdown", "document", "notes", "email", "slide", "deck"]),
            (.study, ["learn", "study", "summar", "explain"]),
            (.fun, ["game", "music", "video", "audio", "youtube", "spotify", "fun"])
        ]
        for (category, categoryWords) in wordsByCategory where categoryWords.contains(where: textMentions) {
            return category
        }
        return .workAndOffice
    }

    /// The Discover list: the type chip, the category (when one is picked)
    /// and every search word in the name, maker, summary or category.
    static func items(_ allItems: [Item], kindFilter: KindFilter, category: Category?, searchText: String) -> [Item] {
        let searchWords = searchText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        return allItems.filter { item in
            guard kindFilter.shows(item.kind) else { return false }
            if let category, item.category != category { return false }
            let searchableText = [item.name, item.makerLine, item.summary, item.category.rawValue].joined(separator: " ").lowercased()
            return searchWords.allSatisfy { searchableText.contains($0) }
        }
    }

    /// Popular keeps the catalog's order (Dottie's own skills first, then
    /// connectors, then tools); A–Z sorts by name.
    static func sorted(_ items: [Item], by sortOrder: SortOrder) -> [Item] {
        switch sortOrder {
        case .popular: return items
        case .alphabetical: return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    /// The three big cards at the top of Discover, when nothing narrows the list.
    static func featuredItems(_ allItems: [Item]) -> [Item] {
        Array(allItems.filter(\.isFeatured).prefix(3))
    }

    /// "5 added", "5 added · 1 update available".
    static func installedSummary(addedCount: Int) -> String {
        addedCount == 1 ? "1 added" : "\(addedCount) added"
    }

    /// The line under a skill in Installed and Made by me.
    static func usageLine(usingDotCount: Int, totalDotCount: Int) -> String {
        if totalDotCount == 0 { return "No Dots yet" }
        if usingDotCount == 0 { return "No Dot uses it" }
        if usingDotCount == totalDotCount { return totalDotCount == 1 ? "Your Dot uses it" : "All \(totalDotCount) Dots use it" }
        return "\(usingDotCount) of \(totalDotCount) Dots use it"
    }

    /// What a Dot is asked when the user wants Dottie to write a skill.
    static func writeSkillTaskText(describing skillDescription: String) -> String {
        let trimmedDescription = skillDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        Write a new skill for the skills library: \(trimmedDescription)
        Save it as its own folder with a SKILL.md (front matter with name and a one-line description of when to use it, then clear numbered steps a Dot can follow with the tools it has). Never include passwords or keys. Reply with the skill's name and one line on what it does.
        """
    }
}
