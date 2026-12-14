//
//  DottiePageToSheet.swift
//  leanring-buddy
//
//  copy_page_to_sheet: copies a list or table from a web page into a new
//  spreadsheet with no screen job. The page is read straight from the tab
//  that has it (any browser Dottie can script), cut into parts the model
//  turns into rows side by side, and the rows are merged, sorted and saved
//  as a CSV in Documents/Dottie Sheets, opened in Numbers. Wasee (14 Dec):
//  a screen job scrolled a 65-row directory for minutes and copied nothing.
//  The pure parts are in DottiePageToSheetPlan.
//

import AppKit
import Foundation

@MainActor
enum DottiePageToSheet: DottieToolModule {
    static let answerTimeoutSeconds: TimeInterval = 90
    private static let numbersBundleIdentifier = "com.apple.iWork.Numbers"
    private static let excelBundleIdentifier = "com.microsoft.Excel"

    static var tools: [DottieTool] {
        [
            DottieTool(
                name: DottiePageToSheetPlan.functionName,
                description: "Copy a list or table from a web page into a new spreadsheet (Numbers by default, Excel if they ask and have it), with the columns, filter and sort the user wants. Reads the page straight from the browser tab that has it, in any browser, so it's fast and needs no screen job: use it for \"copy every X on this page into a sheet\", \"put these listings in a spreadsheet\", \"make a sheet of the people in this directory\", even when they say \"on my screen\". Never use do_task_on_screen for copying a page into a sheet. If the page isn't open, give its address and it opens it.",
                parameters: [
                    "type": "OBJECT",
                    "properties": [
                        "page": ["type": "STRING", "description": "The page's address, or words from its title (\"the TC directory\"). Leave empty for the page open in front."],
                        "columns": ["type": "STRING", "description": "The sheet's columns in order, comma separated (\"name, company, city, phone, website, tools\"). If the user named none, the details the page shows for each entry."],
                        "sort": ["type": "STRING", "description": "Optional. A sort that needs judgement, in the user's words (\"the ones with a website and the most tools first\")."],
                        "sort_column": ["type": "STRING", "description": "Optional. A plain sort by one column instead (\"name\", \"price\")."],
                        "descending": ["type": "BOOLEAN", "description": "Optional. With sort_column: largest or Z first."],
                        "keep_only": ["type": "STRING", "description": "Optional. Which entries to keep (\"only insured ones\"); leave empty for every entry."],
                        "file_name": ["type": "STRING", "description": "Optional. A name for the sheet."],
                        "app": ["type": "STRING", "description": "Optional. Numbers (default) or Excel."]
                    ],
                    "required": ["columns"]
                ],
                run: { arguments in
                    await copyPageToSheet(arguments: arguments)
                }
            )
        ]
    }

    static func copyPageToSheet(arguments: [String: Any]) async -> String {
        func text(_ key: String) -> String? {
            (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let columns = DottiePageToSheetPlan.columns(from: text("columns") ?? "")
        guard !columns.isEmpty else { return "error: give the sheet's columns, comma separated." }
        let pageWords = text("page") ?? ""

        var pageRead = await DottieBrowser.readWholePage(matching: pageWords)
        // An address that no open tab has: open it, give it a moment, read again.
        let pageIsMissing = pageRead == .notOpen || (Self.namesAnAddress(pageWords) && !Self.readPageMatches(pageRead, pageWords))
        if pageIsMissing, Self.namesAnAddress(pageWords),
           let pageURL = URL(string: pageWords.contains("://") ? pageWords : "https://" + pageWords) {
            await DottieBrowser.openInUsersBrowser(pageURL)
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            pageRead = await DottieBrowser.readWholePage(matching: pageWords)
        }
        let pageTitle: String
        let pageText: String
        let pageWasCut: Bool
        switch pageRead {
        case .page(let readTitle, _, let readText, let readWasCut, _):
            pageTitle = readTitle
            pageText = readText
            pageWasCut = readWasCut
        case .notOpen:
            return "no open browser tab has that page, and no browser Dottie can read is open. give the page's address, or ask the user to open it in Safari, Chrome, Brave, Edge, Vivaldi or Arc."
        case .unavailable(let reason):
            return "couldn't read the page: \(reason)"
        }
        guard !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "the page \"\(pageTitle)\" has no text to copy yet (it may still be loading). try again in a moment."
        }

        let sortOrder = DottiePageToSheetPlan.sortOrder(
            columns: columns, sortColumn: text("sort_column"), descending: (arguments["descending"] as? Bool) ?? false, sortRule: text("sort")
        )
        let sortRule = sortOrder == .byScore ? text("sort") : nil
        let pageParts = DottiePageToSheetPlan.parts(of: pageText)
        DottieLog.notice("📋 Copying a page into a sheet: \(pageParts.count) part(s), \(columns.count) columns")
        let partAnswers = await askForRows(pageParts: pageParts, columns: columns, sortRule: sortRule, keepOnly: text("keep_only"), pageTitle: pageTitle)

        var rowsByPart: [[DottiePageToSheetPlan.Row]] = []
        var unreadPartCount = 0
        for (partIndex, partAnswer) in partAnswers.enumerated() {
            guard let partAnswer,
                  let partRows = DottiePageToSheetPlan.rows(fromReply: partAnswer, columnCount: columns.count, pageOrderStart: partIndex * 10_000) else {
                unreadPartCount += 1
                continue
            }
            rowsByPart.append(partRows)
        }
        let sortedRows = DottiePageToSheetPlan.sorted(DottiePageToSheetPlan.merged(rowsByPart), by: sortOrder)
        guard !sortedRows.isEmpty else {
            return unreadPartCount > 0
                ? "the model couldn't be reached to read the page, so nothing was copied. try again in a moment."
                : "found nothing on \"\(pageTitle)\" that fits those columns, so no sheet was made."
        }

        let fileName = DottiePageToSheetPlan.fileName(requestedName: text("file_name"), pageTitle: pageTitle)
        guard let sheetURL = saveSheet(DottiePageToSheetPlan.csvText(columns: columns, rows: sortedRows), named: fileName) else {
            return "made \(sortedRows.count) rows but couldn't save the sheet in Documents/Dottie Sheets."
        }
        let appName = await openSheet(sheetURL, wantsExcel: (text("app") ?? "").lowercased().contains("excel"))
        DottieLog.notice("📋 Copied \(sortedRows.count) rows into a sheet")
        return DottiePageToSheetPlan.resultText(
            rowCount: sortedRows.count, columns: columns, pageTitle: pageTitle, appName: appName, fileName: sheetURL.lastPathComponent,
            pageWasCut: pageWasCut, unreadPartCount: unreadPartCount, firstRows: Array(sortedRows.prefix(3))
        )
    }

    private static func namesAnAddress(_ pageWords: String) -> Bool {
        let comparableWords = DottiePageToSheetPlan.comparableAddress(pageWords)
        return !comparableWords.contains(" ") && comparableWords.contains(".")
    }

    private static func readPageMatches(_ pageRead: DottieBrowser.WholePageRead, _ pageWords: String) -> Bool {
        guard case .page(let title, let address, _, _, _) = pageRead else { return false }
        return DottiePageToSheetPlan.bestTabIndex(matching: pageWords, tabs: [(title: title, address: address)]) != nil
    }

    /// Every part of the page asked about at once, a few at a time. Each
    /// answer is in its part's place, nil when that part got no answer.
    private static func askForRows(pageParts: [String], columns: [String], sortRule: String?, keepOnly: String?, pageTitle: String) async -> [String?] {
        let prompts = pageParts.enumerated().map { partIndex, partText in
            DottiePageToSheetPlan.partPrompt(columns: columns, sortRule: sortRule, keepOnly: keepOnly, pageTitle: pageTitle,
                                             partText: partText, partNumber: partIndex + 1, partCount: pageParts.count)
        }
        var answers = [String?](repeating: nil, count: prompts.count)
        await withTaskGroup(of: (Int, String?).self) { group in
            var nextPromptIndex = 0
            while nextPromptIndex < min(DottiePageToSheetPlan.partsAtOnce, prompts.count) {
                let promptIndex = nextPromptIndex
                let prompt = prompts[promptIndex]
                group.addTask { (promptIndex, await Self.askForPartRows(prompt: prompt)) }
                nextPromptIndex += 1
            }
            for await (promptIndex, answer) in group {
                answers[promptIndex] = answer
                if nextPromptIndex < prompts.count {
                    let nextIndex = nextPromptIndex
                    let nextPrompt = prompts[nextIndex]
                    group.addTask { (nextIndex, await Self.askForPartRows(prompt: nextPrompt)) }
                    nextPromptIndex += 1
                }
            }
        }
        return answers
    }

    private static func askForPartRows(prompt: String) async -> String? {
        let requestBody: [String: Any] = [
            "provider": "request",
            "model": DottieModelPicker.normalModelName,
            "systemInstruction": ["parts": [["text": DottiePageToSheetPlan.systemInstruction]]],
            "contents": [["role": "user", "parts": [["text": prompt]]]],
            "generationConfig": ["maxOutputTokens": DottiePageToSheetPlan.maximumAnswerTokens]
        ]
        return await DottieChat.send(requestBody, timeout: answerTimeoutSeconds)
    }

    /// Saves the sheet in Documents/Dottie Sheets, never over an older one.
    private static func saveSheet(_ csvText: String, named fileName: String) -> URL? {
        guard let documentsFolder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let sheetsFolder = documentsFolder.appendingPathComponent("Dottie Sheets", isDirectory: true)
        try? FileManager.default.createDirectory(at: sheetsFolder, withIntermediateDirectories: true)
        let baseName = (fileName as NSString).deletingPathExtension
        var sheetURL = sheetsFolder.appendingPathComponent(fileName)
        var copyNumber = 2
        while FileManager.default.fileExists(atPath: sheetURL.path) {
            sheetURL = sheetsFolder.appendingPathComponent("\(baseName) \(copyNumber).csv")
            copyNumber += 1
        }
        // A byte order mark so Numbers and Excel read accents and symbols right.
        guard let csvData = ("\u{FEFF}" + csvText).data(using: .utf8) else { return nil }
        do {
            try csvData.write(to: sheetURL, options: .atomic)
            return sheetURL
        } catch {
            DottieLog.warning("📋 Couldn't save the sheet: \(error.localizedDescription)")
            return nil
        }
    }

    /// Opens the sheet in Numbers (or Excel when asked and installed), else
    /// the Mac's app for CSV files. Returns the app's name.
    private static func openSheet(_ sheetURL: URL, wantsExcel: Bool) async -> String {
        let preferredApps = wantsExcel
            ? [(excelBundleIdentifier, "Excel"), (numbersBundleIdentifier, "Numbers")]
            : [(numbersBundleIdentifier, "Numbers")]
        for (bundleIdentifier, appName) in preferredApps {
            guard let applicationURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { continue }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            if (try? await NSWorkspace.shared.open([sheetURL], withApplicationAt: applicationURL, configuration: configuration)) != nil {
                return appName
            }
        }
        _ = NSWorkspace.shared.open(sheetURL)
        return "spreadsheet"
    }
}
