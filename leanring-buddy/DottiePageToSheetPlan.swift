//
//  DottiePageToSheetPlan.swift
//  leanring-buddy
//
//  The pure parts of copying a web page's list or table into a spreadsheet
//  (copy_page_to_sheet). Wasee (14 Dec) asked Dottie to copy the 65
//  coordinators of a directory page into a new Numbers sheet and sort it;
//  as a screen job she scrolled, opened Numbers and Safari, got stuck and
//  copied nothing. Now the page is read straight from the browser, cut into
//  parts that the model turns into rows at the same time, and the rows are
//  merged, sorted and written as a CSV that opens in Numbers. Foundation
//  only, so it can be unit tested.
//

import Foundation

enum DottiePageToSheetPlan {
    static let functionName = "copy_page_to_sheet"

    /// Each part of the page the model reads at once. Small parts answer
    /// faster, and they're read side by side.
    static let partCharacterLimit = 6000
    /// Text repeated at the start of the next part, so an entry cut at a
    /// part's end is still read whole once (the copy is dropped on merge).
    static let partOverlapCharacters = 600
    /// Parts asked about at the same time.
    static let partsAtOnce = 6
    /// A page longer than this is cut, and the answer says so.
    static let pageCharacterLimit = 300_000
    static let maximumColumns = 20
    static let maximumAnswerTokens = 8192

    struct Row: Equatable {
        var values: [String]
        /// From the model, when the sort needs judgement: higher goes first.
        var sortScore: Double
        /// Where the row came from on the page, to keep page order on ties.
        var pageOrder: Int
    }

    enum SortOrder: Equatable {
        case none
        /// Sort on the Mac by one column, A to Z (or smallest first) unless descending.
        case byColumn(index: Int, descending: Bool)
        /// The model gave each row a score; highest first.
        case byScore
    }

    // MARK: - What the tool was asked

    /// "name, company, phone" or "name; company and phone" → the columns.
    static func columns(from columnsText: String) -> [String] {
        let separatedText = columnsText
            .replacingOccurrences(of: #"\s+and\s+"#, with: ",", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "\n", with: ",")
        var seenColumns = Set<String>()
        var columns: [String] = []
        for piece in separatedText.split(separator: ",") {
            let column = piece.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
            guard !column.isEmpty, seenColumns.insert(column.lowercased()).inserted else { continue }
            columns.append(column)
            if columns.count == maximumColumns { break }
        }
        return columns
    }

    /// How to sort: a column and a direction sort on the Mac; a rule that
    /// needs judgement ("the ones with a website and the most tools first")
    /// is scored by the model.
    static func sortOrder(columns: [String], sortColumn: String?, descending: Bool, sortRule: String?) -> SortOrder {
        if let sortColumn = sortColumn?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !sortColumn.isEmpty,
           let columnIndex = columns.firstIndex(where: { $0.lowercased() == sortColumn })
            ?? columns.firstIndex(where: { $0.lowercased().contains(sortColumn) || sortColumn.contains($0.lowercased()) }) {
            return .byColumn(index: columnIndex, descending: descending)
        }
        if let sortRule = sortRule?.trimmingCharacters(in: .whitespacesAndNewlines), !sortRule.isEmpty {
            return .byScore
        }
        return .none
    }

    // MARK: - Reading the page in parts

    /// The page cut into parts at line ends, each repeating the end of the
    /// one before. A page of fewer characters than a part is one part.
    static func parts(of pageText: String, characterLimit: Int = partCharacterLimit, overlapCharacters: Int = partOverlapCharacters) -> [String] {
        let lines = pageText.components(separatedBy: "\n")
        var parts: [String] = []
        var currentLines: [String] = []
        var currentLength = 0
        for line in lines {
            // A line longer than a whole part is cut into pieces of its own.
            let linePieces = line.count > characterLimit
                ? stride(from: 0, to: line.count, by: characterLimit).map { offset -> String in
                    let start = line.index(line.startIndex, offsetBy: offset)
                    let end = line.index(start, offsetBy: min(characterLimit, line.count - offset))
                    return String(line[start..<end])
                }
                : [line]
            for linePiece in linePieces {
                if currentLength + linePiece.count + 1 > characterLimit, !currentLines.isEmpty {
                    parts.append(currentLines.joined(separator: "\n"))
                    // Carry the last lines over, up to the overlap.
                    var carriedLines: [String] = []
                    var carriedLength = 0
                    for carriedLine in currentLines.reversed() {
                        guard carriedLength + carriedLine.count + 1 <= overlapCharacters else { break }
                        carriedLines.insert(carriedLine, at: 0)
                        carriedLength += carriedLine.count + 1
                    }
                    currentLines = carriedLines
                    currentLength = carriedLength
                }
                currentLines.append(linePiece)
                currentLength += linePiece.count + 1
            }
        }
        let lastPart = currentLines.joined(separator: "\n")
        if !lastPart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(lastPart)
        }
        return parts
    }

    // MARK: - Asking the model for rows

    static let systemInstruction = """
    You copy entries from part of a web page into spreadsheet rows. Copy every entry in this part exactly as the page writes it: never invent, guess or fill in a value the page doesn't show (leave it ""). An entry cut off at the very start or end of the part is copied only if all of its values are there. Skip headers, menus, ads and anything that isn't an entry.
    Reply with JSON only: {"rows":[{"v":["value for column 1","value for column 2"],"s":0}]}. "v" has one value per column, in the columns' order. "s" is the row's sort score (a number) when a sort rule is given, otherwise 0.
    """

    /// The ask for one part of the page.
    static func partPrompt(columns: [String], sortRule: String?, keepOnly: String?, pageTitle: String, partText: String,
                           partNumber: Int, partCount: Int) -> String {
        var lines = [
            "page: \(pageTitle)",
            "columns, in order: \(columns.map { "\"\($0)\"" }.joined(separator: ", "))"
        ]
        if let sortRule = sortRule?.trimmingCharacters(in: .whitespacesAndNewlines), !sortRule.isEmpty {
            lines.append("sort rule: \(sortRule). give each row a score \"s\" so that sorting every row of the whole page by it, highest first, follows this rule (for example 100 for having a website plus 1 for each tool). score only from what the row shows.")
        }
        if let keepOnly = keepOnly?.trimmingCharacters(in: .whitespacesAndNewlines), !keepOnly.isEmpty {
            lines.append("only keep entries that match: \(keepOnly)")
        }
        lines.append("this is part \(partNumber) of \(partCount) of the page:")
        lines.append(partText)
        return lines.joined(separator: "\n")
    }

    /// The rows in a model's answer, each with exactly `columnCount` values.
    /// nil when the answer isn't rows at all.
    static func rows(fromReply replyText: String, columnCount: Int, pageOrderStart: Int) -> [Row]? {
        guard let replyObject = DottieReplyJSON.object(in: replyText),
              let rawRows = replyObject["rows"] as? [Any] else { return nil }
        var rows: [Row] = []
        for rawRow in rawRows {
            let rawValues: [Any]
            var sortScore = 0.0
            if let rowObject = rawRow as? [String: Any] {
                rawValues = (rowObject["v"] as? [Any]) ?? (rowObject["values"] as? [Any]) ?? []
                sortScore = number(from: rowObject["s"] ?? rowObject["score"]) ?? 0
            } else if let rowArray = rawRow as? [Any] {
                rawValues = rowArray
            } else {
                continue
            }
            var values = rawValues.prefix(columnCount).map(cellText(from:))
            guard values.contains(where: { !$0.isEmpty }) else { continue }
            while values.count < columnCount { values.append("") }
            rows.append(Row(values: values, sortScore: sortScore, pageOrder: pageOrderStart + rows.count))
        }
        return rows
    }

    private static func cellText(from rawValue: Any) -> String {
        if let text = rawValue as? String {
            return text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let number = rawValue as? NSNumber {
            return number.stringValue
        }
        if let list = rawValue as? [Any] {
            return list.map(cellText(from:)).filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return ""
    }

    private static func number(from rawValue: Any?) -> Double? {
        if let number = rawValue as? NSNumber { return number.doubleValue }
        if let text = rawValue as? String { return Double(text.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    // MARK: - Merging and sorting

    /// The rows of every part in page order, with the copies an overlap
    /// made dropped: two rows are one entry when their first two values
    /// match (ignoring case and spaces); the fuller one is kept.
    static func merged(_ rowsByPart: [[Row]]) -> [Row] {
        var mergedRows: [Row] = []
        var indexByKey: [String: Int] = [:]
        for row in rowsByPart.flatMap({ $0 }) {
            let key = row.values.prefix(2).map { normalized($0) }.joined(separator: "|")
            if let existingIndex = indexByKey[key] {
                let existingRow = mergedRows[existingIndex]
                let existingFilled = existingRow.values.filter { !$0.isEmpty }.count
                let newFilled = row.values.filter { !$0.isEmpty }.count
                if newFilled > existingFilled {
                    mergedRows[existingIndex] = Row(values: row.values, sortScore: row.sortScore, pageOrder: existingRow.pageOrder)
                }
                continue
            }
            indexByKey[key] = mergedRows.count
            mergedRows.append(row)
        }
        return mergedRows
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }

    /// Sorted the way the tool was asked; ties keep page order.
    static func sorted(_ rows: [Row], by sortOrder: SortOrder) -> [Row] {
        switch sortOrder {
        case .none:
            return rows.sorted { $0.pageOrder < $1.pageOrder }
        case .byScore:
            return rows.sorted { firstRow, secondRow in
                firstRow.sortScore != secondRow.sortScore ? firstRow.sortScore > secondRow.sortScore : firstRow.pageOrder < secondRow.pageOrder
            }
        case .byColumn(let columnIndex, let descending):
            let columnValues = rows.map { columnIndex < $0.values.count ? $0.values[columnIndex] : "" }
            let nonEmptyValues = columnValues.filter { !$0.isEmpty }
            let sortsAsNumbers = !nonEmptyValues.isEmpty && nonEmptyValues.allSatisfy { numericValue(of: $0) != nil }
            return rows.sorted { firstRow, secondRow in
                let firstValue = columnIndex < firstRow.values.count ? firstRow.values[columnIndex] : ""
                let secondValue = columnIndex < secondRow.values.count ? secondRow.values[columnIndex] : ""
                // Empty cells always go last.
                if firstValue.isEmpty != secondValue.isEmpty { return secondValue.isEmpty }
                let comparison: ComparisonResult
                if sortsAsNumbers, let firstNumber = numericValue(of: firstValue), let secondNumber = numericValue(of: secondValue) {
                    comparison = firstNumber == secondNumber ? .orderedSame : (firstNumber < secondNumber ? .orderedAscending : .orderedDescending)
                } else {
                    comparison = firstValue.localizedStandardCompare(secondValue)
                }
                if comparison == .orderedSame { return firstRow.pageOrder < secondRow.pageOrder }
                return descending ? comparison == .orderedDescending : comparison == .orderedAscending
            }
        }
    }

    /// "$1,200", "12", "3.5%" → a number; words → nil.
    static func numericValue(of text: String) -> Double? {
        let digitsOnly = text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^[$£€]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "%", with: "")
        return Double(digitsOnly)
    }

    // MARK: - Writing the sheet

    /// The rows as CSV (a header row, then one line per row; quotes where needed).
    static func csvText(columns: [String], rows: [Row]) -> String {
        var lines = [columns.map(csvField).joined(separator: ",")]
        for row in rows {
            lines.append(row.values.map(csvField).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func csvField(_ value: String) -> String {
        var safeValue = value
        // A cell starting with = or @ (or + or - before words, like
        // "+SUM(") would run as a formula when the sheet opens. Phone
        // numbers ("+1 555") and negative numbers stay as they are.
        if let firstCharacter = safeValue.first {
            let startsAFormula = firstCharacter == "=" || firstCharacter == "@"
                || ((firstCharacter == "+" || firstCharacter == "-") && safeValue.dropFirst().contains(where: { $0.isLetter || $0 == "(" }))
            if startsAFormula { safeValue = "'" + safeValue }
        }
        guard safeValue.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return safeValue }
        return "\"" + safeValue.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// A file name from the user's words, or from the page's title.
    static func fileName(requestedName: String?, pageTitle: String) -> String {
        let trimmedRequestedName = requestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let source = trimmedRequestedName.isEmpty ? pageTitle : trimmedRequestedName
        var cleanName = source
            .replacingOccurrences(of: #"\.(csv|numbers|xlsx?)$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"[/:\\?%*|"<>]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        if cleanName.count > 60 { cleanName = String(cleanName.prefix(60)).trimmingCharacters(in: .whitespaces) }
        return (cleanName.isEmpty ? "Dottie sheet" : cleanName) + ".csv"
    }

    // MARK: - Finding the tab

    /// The tab whose address or title best matches the words the user gave
    /// for the page ("car.org/transactions/transactioncoordinator/TC-Directory",
    /// "the TC directory"). nil when none does.
    static func bestTabIndex(matching pageWords: String, tabs: [(title: String, address: String)]) -> Int? {
        let wantedText = pageWords.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wantedText.isEmpty else { return nil }
        let wantedAddress = comparableAddress(wantedText)
        if wantedAddress.contains(".") || wantedAddress.contains("/") {
            if let exactIndex = tabs.firstIndex(where: { comparableAddress($0.address) == wantedAddress }) {
                return exactIndex
            }
            if let prefixIndex = tabs.firstIndex(where: { comparableAddress($0.address).hasPrefix(wantedAddress) }) {
                return prefixIndex
            }
        }
        let wantedWords = Set(wantedText.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            .filter { $0.count > 1 && !fillerWords.contains($0) })
        guard !wantedWords.isEmpty else { return nil }
        var bestIndex: Int?
        var bestShare = 0.0
        for (tabIndex, tab) in tabs.enumerated() {
            let tabWords = Set((tab.title + " " + tab.address).lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            let share = Double(wantedWords.intersection(tabWords).count) / Double(wantedWords.count)
            if share > bestShare {
                bestShare = share
                bestIndex = tabIndex
            }
        }
        return bestShare >= 0.5 ? bestIndex : nil
    }

    private static let fillerWords: Set<String> = [
        "the", "my", "page", "tab", "site", "website", "in", "on", "of", "open", "this", "that", "from", "www", "https", "http", "com"
    ]

    /// "https://www.car.org/a/b/" → "car.org/a/b".
    static func comparableAddress(_ address: String) -> String {
        address.lowercased()
            .replacingOccurrences(of: #"^[a-z]+://"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[#?].*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    // MARK: - What the tool answers

    static func resultText(rowCount: Int, columns: [String], pageTitle: String, appName: String, fileName: String,
                           pageWasCut: Bool, unreadPartCount: Int, firstRows: [Row]) -> String {
        var lines = ["copied \(rowCount) rows (\(columns.joined(separator: ", "))) from \"\(pageTitle)\" into a new \(appName) sheet, saved as \(fileName) in Documents/Dottie Sheets."]
        if pageWasCut {
            lines.append("the page was too long to read whole, so only its first part was copied.")
        }
        if unreadPartCount > 0 {
            lines.append("\(unreadPartCount) part(s) of the page couldn't be read, so some rows may be missing.")
        }
        if !firstRows.isEmpty {
            lines.append("first rows: " + firstRows.map { $0.values.filter { !$0.isEmpty }.prefix(3).joined(separator: ", ") }.joined(separator: "; "))
        }
        lines.append("tell the user how many rows are in the sheet in one short sentence.")
        return lines.joined(separator: "\n")
    }
}
