//
//  DottieAppMap.swift
//  leanring-buddy
//
//  The shape of an app, worked out on the Mac from the pages app memory
//  saw. App memory keeps one page per window title, so a mail app was two
//  hundred "pages" named after subjects, and the text about it was a list
//  of those titles (Wasee, 24 Dec: "its a wad of texts"). Here pages that
//  carry the same controls become one kind of page ("a message", seen 40
//  times), the controls that are on most kinds of page are the app's own
//  menu, and a control only one page has (a subject line, a file name) is
//  left out of a kind seen more than once. No model call; what comes out is
//  the evidence DottieAppGuide is written from.
//

import Foundation

struct DottieAppMap: Equatable {
    struct Control: Equatable, Hashable {
        let label: String
        let kind: String
    }

    /// A click that led from this kind of page to another page.
    struct Lead: Equatable {
        let label: String
        let opensTitle: String
        let timesSeen: Int
    }

    struct PageKind: Equatable {
        /// The newest page's title, and one more when there is one.
        let exampleTitles: [String]
        let pageCount: Int
        let controls: [Control]
        let leads: [Lead]
        /// A close reading of one of its pages, when a job asked for one.
        let closeReading: String?
        /// Clicks that did nothing there, with what worked instead.
        let mistakes: [String]
        let lastSeen: Date
    }

    /// On nearly every page: the app's own menu, sidebar or toolbar.
    let alwaysThere: [Control]
    /// The kinds seen most often first.
    let kinds: [PageKind]
}

enum DottieAppMapPlan {
    /// A control on this share of the kinds of page is part of the app's
    /// own menu. Kinds and not pages: with forty messages and two settings
    /// pages, "Reply" is on nearly every page and still isn't the menu.
    static let alwaysThereShare = 0.7
    /// How alike two pages are before the menu is known, menu included.
    static let sameKindShareWithMenu = 0.8
    /// How alike they are with the menu left out.
    static let sameKindShare = 0.5
    /// A control has to be on more than this share of a kind's pages to
    /// belong to it, so one message's own links don't.
    static let commonInKindShare = 0.5
    static let maximumAlwaysThere = 24
    static let maximumControlsPerKind = 16
    static let maximumLeadsPerKind = 8
    static let maximumKinds = 20

    /// A page with its controls named once: working out the words is most
    /// of the work, and a browser can have two hundred pages.
    private struct NamedPage {
        let page: DottieAppPage
        /// In the page's own order, so lists read top to bottom.
        let controls: [(controlKey: String, control: DottieAppMap.Control)]

        /// What the page is recognised by: its controls that other pages
        /// have too, or all of them when no other page shares any.
        func signature(recurringKeys: Set<String>, leavingOut leftOutKeys: Set<String>) -> Set<String> {
            let ownKeys = Set(controls.map(\.controlKey)).subtracting(leftOutKeys)
            let recurringOwnKeys = ownKeys.intersection(recurringKeys)
            return recurringOwnKeys.isEmpty ? ownKeys : recurringOwnKeys
        }
    }

    /// Pages while they're being put into kinds.
    private struct Group {
        var pages: [NamedPage]
        /// The first page's own controls, which later pages are compared with.
        let controlKeys: Set<String>
    }

    static func map(of pages: [DottieAppPage]) -> DottieAppMap {
        let newestFirst = pages.sorted { $0.lastSeen > $1.lastSeen }.map { NamedPage(page: $0, controls: namedControls(on: $0)) }
        var pageCountsByControl: [String: Int] = [:]
        var controlsByKey: [String: DottieAppMap.Control] = [:]
        for named in newestFirst.flatMap(\.controls) {
            pageCountsByControl[named.controlKey, default: 0] += 1
            if controlsByKey[named.controlKey] == nil { controlsByKey[named.controlKey] = named.control }
        }
        let recurringKeys = Set(pageCountsByControl.filter { $0.value >= 2 }.keys)
        // Once to find the menu, then again without it.
        let firstGroups = groupedPages(newestFirst, recurringKeys: recurringKeys, leavingOut: [], alikeFrom: sameKindShareWithMenu)
        let alwaysThereKeys = menuKeys(in: firstGroups)
        let groups = groupedPages(newestFirst, recurringKeys: recurringKeys, leavingOut: alwaysThereKeys, alikeFrom: sameKindShare)
        let kinds = groups
            .map { pageKind(from: $0.pages, leavingOut: alwaysThereKeys) }
            .sorted { ($0.pageCount, $0.lastSeen) > ($1.pageCount, $1.lastSeen) }
        let alwaysThere = alwaysThereKeys
            .sorted { (pageCountsByControl[$0] ?? 0, $1) > (pageCountsByControl[$1] ?? 0, $0) }
            .compactMap { controlsByKey[$0] }
        return DottieAppMap(alwaysThere: Array(alwaysThere.prefix(maximumAlwaysThere)), kinds: Array(kinds.prefix(maximumKinds)))
    }

    private static func groupedPages(_ pages: [NamedPage], recurringKeys: Set<String>, leavingOut leftOutKeys: Set<String>,
                                     alikeFrom neededAlikeness: Double) -> [Group] {
        var groups: [Group] = []
        for page in pages {
            let signature = page.signature(recurringKeys: recurringKeys, leavingOut: leftOutKeys)
            let closest = groups.indices
                .map { (index: $0, alike: alikeness(groups[$0].controlKeys, signature)) }
                .max { $0.alike < $1.alike }
            if let closest, closest.alike >= neededAlikeness {
                groups[closest.index].pages.append(page)
            } else {
                groups.append(Group(pages: [page], controlKeys: signature))
            }
        }
        return groups
    }

    /// The controls on most kinds of page. One kind alone can't tell its
    /// own controls from the menu.
    private static func menuKeys(in groups: [Group]) -> Set<String> {
        let groupsWithControls = groups.filter { !$0.controlKeys.isEmpty }
        guard groupsWithControls.count >= 2 else { return [] }
        var kindCountsByControl: [String: Int] = [:]
        for controlKey in groupsWithControls.flatMap(\.controlKeys) { kindCountsByControl[controlKey, default: 0] += 1 }
        return Set(kindCountsByControl.filter { $0.value >= 2 && Double($0.value) >= Double(groupsWithControls.count) * alwaysThereShare }.keys)
    }

    /// A page's controls by the words that name them, counts and dates left
    /// out ("Inbox (3)" and "Inbox (5)" are one control).
    private static func namedControls(on page: DottieAppPage) -> [(controlKey: String, control: DottieAppMap.Control)] {
        var seenKeys = Set<String>()
        return (page.controls ?? []).compactMap { control in
            let controlKey = DottieLooseLabels.coreWords(control.label).joined(separator: " ")
            guard !controlKey.isEmpty, seenKeys.insert(controlKey).inserted else { return nil }
            return (controlKey: controlKey, control: DottieAppMap.Control(label: control.label, kind: control.kind))
        }
    }

    /// Shared controls over all of them. Two pages with no controls of
    /// their own aren't known to be alike, so they stay apart.
    private static func alikeness(_ firstKeys: Set<String>, _ secondKeys: Set<String>) -> Double {
        guard !firstKeys.isEmpty, !secondKeys.isEmpty else { return 0 }
        let sharedCount = firstKeys.intersection(secondKeys).count
        return Double(sharedCount) / Double(firstKeys.count + secondKeys.count - sharedCount)
    }

    private static func pageKind(from namedPages: [NamedPage], leavingOut alwaysThereKeys: Set<String>) -> DottieAppMap.PageKind {
        let pages = namedPages.map(\.page)
        var countsByKey: [String: Int] = [:]
        var orderedControls: [(controlKey: String, control: DottieAppMap.Control)] = []
        for named in namedPages.flatMap(\.controls) where !alwaysThereKeys.contains(named.controlKey) {
            if countsByKey[named.controlKey] == nil { orderedControls.append(named) }
            countsByKey[named.controlKey, default: 0] += 1
        }
        let commonControls = orderedControls
            .filter { Double(countsByKey[$0.controlKey] ?? 0) > Double(pages.count) * commonInKindShare }
            .map(\.control)
        return DottieAppMap.PageKind(
            exampleTitles: exampleTitles(of: pages), pageCount: pages.count,
            controls: Array(commonControls.prefix(maximumControlsPerKind)), leads: leads(from: pages),
            closeReading: pages.compactMap(\.smartDescription).first { !$0.isEmpty },
            mistakes: Array(pages.flatMap(mistakeLines).prefix(4)),
            lastSeen: pages.map(\.lastSeen).max() ?? .distantPast
        )
    }

    private static func exampleTitles(of pages: [DottieAppPage]) -> [String] {
        var titles: [String] = []
        for page in pages where !page.title.isEmpty && !titles.contains(page.title) {
            titles.append(page.title)
            if titles.count == 2 { break }
        }
        return titles
    }

    /// Clicks that opened something else, the most used first. The same
    /// button on many pages of a kind counts once, added up.
    private static func leads(from pages: [DottieAppPage]) -> [DottieAppMap.Lead] {
        var leadsByLabel: [String: DottieAppMap.Lead] = [:]
        for page in pages {
            for click in page.clicks where click.resultPageKey != page.key {
                let labelKey = DottieAppMemoryPlan.comparableWords(click.label)
                guard !labelKey.isEmpty else { continue }
                let timesBefore = leadsByLabel[labelKey]?.timesSeen ?? 0
                leadsByLabel[labelKey] = DottieAppMap.Lead(
                    label: leadsByLabel[labelKey]?.label ?? click.label,
                    opensTitle: leadsByLabel[labelKey]?.opensTitle ?? click.resultPageTitle,
                    timesSeen: timesBefore + click.timesSeen
                )
            }
        }
        return Array(leadsByLabel.values.sorted { ($0.timesSeen, $1.label) > ($1.timesSeen, $0.label) }.prefix(maximumLeadsPerKind))
    }

    /// Misses are forgotten by the clicking code after 3 days, but one with
    /// a known fix says how the page works, so it's kept as evidence.
    private static func mistakeLines(on page: DottieAppPage) -> [String] {
        (page.misses ?? []).compactMap { miss in
            miss.fixLabel.map { "clicking \"\(miss.label)\" did nothing, \"\($0)\" worked" }
        }
    }
}
