//
//  PageToSheetTests.swift
//  leanring-buddyTests
//
//  Unit tests for copying a web page's list or table into a spreadsheet
//  (DottiePageToSheetPlan): reading the columns and sort, cutting the page
//  into parts, the model's rows, merging the parts' overlap, sorting, the
//  CSV, the file name, finding the tab that has the page, the tool's
//  answer, a whole copy from page to sheet, the job record's "how it went",
//  the tool's place on Claude's list, and speed checks.
//

import Foundation
import Testing
@testable import Dottie

private typealias Plan = DottiePageToSheetPlan

/// The start of the TC directory Wasee asked for (14 Dec), as the page
/// script writes a table: one row a line, cells split by " | ".
private let directoryPageText = """
TABLE
Name | Company | Insured | Transaction Management Tool(s) | City / Area
Christine Healy | ProTC Services / NA / 661-733-0759 / proTCservices@gmail.com | Yes | zipForm, Glide, Docusign, Skyslope, KW Command, Dropbox, Folio | Antelope Valley
Fabiola Dees | F Dees Real Estate Services, Inc. / NA / 661-473-0272 / faby@fdeesrealestateservices.com | Yes | zipForm, Glide, Skyslope, Docusign, SweetAssist | Bakersfield
Teresa Arzate | Teresa Arzate / Https://teresa.sellkern.com / 661-742-0011 / teresa@arzaterealestate.com | No | Zipform, Skyslope, Dootlop, Brokermint, Side App, Sweet Assist, Glide, KW Command | Bakersfield
Kayla Gates | Harmony Transaction / https://www.linkedin.com/in/kayla-gates-65019735b/ / (530) 305-9459 / harmonytransaction@gmail.com | No | zipForm, MyCB Desk, Dropbox, HomeLight | Auburn
"""

private func row(_ values: [String], score: Double = 0, order: Int) -> Plan.Row {
    Plan.Row(values: values, sortScore: score, pageOrder: order)
}

@MainActor
struct PageToSheetAskTests {

    @Test func columnsAreReadFromCommasAndAnd() {
        #expect(Plan.columns(from: "name, company, city, phone, website and tools") == ["name", "company", "city", "phone", "website", "tools"])
        #expect(Plan.columns(from: "Name; Phone\nEmail") == ["Name", "Phone", "Email"])
    }

    @Test func repeatedAndEmptyColumnsAreDropped() {
        #expect(Plan.columns(from: "name, , Name, \"phone\"") == ["name", "phone"])
        #expect(Plan.columns(from: "   ").isEmpty)
    }

    @Test func columnsAreCappedAtTwenty() {
        let manyColumns = (1...30).map { "column \($0)" }.joined(separator: ", ")
        #expect(Plan.columns(from: manyColumns).count == Plan.maximumColumns)
    }

    @Test func aNamedColumnSortsOnTheMac() {
        let columns = ["Name", "Company", "Tools"]
        #expect(Plan.sortOrder(columns: columns, sortColumn: "name", descending: false, sortRule: nil) == .byColumn(index: 0, descending: false))
        #expect(Plan.sortOrder(columns: columns, sortColumn: "tool", descending: true, sortRule: "ignored") == .byColumn(index: 2, descending: true))
    }

    @Test func aRuleNeedingJudgementIsScored() {
        let order = Plan.sortOrder(columns: ["Name"], sortColumn: "price", descending: false,
                                   sortRule: "the ones with a website and the most tools at the top")
        #expect(order == .byScore)
    }

    @Test func noSortKeepsPageOrder() {
        #expect(Plan.sortOrder(columns: ["Name"], sortColumn: nil, descending: false, sortRule: "  ") == .none)
        #expect(Plan.sortOrder(columns: ["Name"], sortColumn: "", descending: false, sortRule: nil) == .none)
    }
}

@MainActor
struct PageToSheetPartTests {

    @Test func aShortPageIsOnePart() {
        let parts = Plan.parts(of: directoryPageText)
        #expect(parts.count == 1)
        #expect(parts[0] == directoryPageText)
    }

    @Test func aLongPageIsCutAtLineEndsWithAnOverlap() {
        let lines = (1...400).map { "Coordinator \($0) | Company \($0) | 555-000-\($0)" }
        let parts = Plan.parts(of: lines.joined(separator: "\n"), characterLimit: 2000, overlapCharacters: 200)
        #expect(parts.count > 5)
        for part in parts {
            #expect(part.count <= 2000)
            #expect(!part.hasPrefix(" "))
        }
        // The start of each part repeats the end of the one before.
        let firstPartLastLine = parts[0].components(separatedBy: "\n").last ?? ""
        #expect(parts[1].contains(firstPartLastLine))
        // Every line is in some part.
        let allText = parts.joined(separator: "\n")
        for line in lines { #expect(allText.contains(line)) }
    }

    @Test func aLineLongerThanAPartIsCutIntoPieces() {
        let longLine = String(repeating: "x", count: 5000)
        let parts = Plan.parts(of: longLine, characterLimit: 2000, overlapCharacters: 0)
        #expect(parts.count == 3)
        #expect(parts.allSatisfy { $0.count <= 2000 })
    }

    @Test func anEmptyPageHasNoParts() {
        #expect(Plan.parts(of: "  \n \n").isEmpty)
    }

    @Test func thePartPromptCarriesColumnsSortAndFilter() {
        let prompt = Plan.partPrompt(columns: ["Name", "Website"], sortRule: "website first", keepOnly: "only insured ones",
                                     pageTitle: "TC Directory", partText: "Row text", partNumber: 2, partCount: 3)
        #expect(prompt.contains("\"Name\", \"Website\""))
        #expect(prompt.contains("sort rule: website first"))
        #expect(prompt.contains("only keep entries that match: only insured ones"))
        #expect(prompt.contains("part 2 of 3"))
        #expect(prompt.hasSuffix("Row text"))
    }

    @Test func thePartPromptLeavesOutAnEmptySortAndFilter() {
        let prompt = Plan.partPrompt(columns: ["Name"], sortRule: nil, keepOnly: " ", pageTitle: "Page", partText: "x", partNumber: 1, partCount: 1)
        #expect(!prompt.contains("sort rule"))
        #expect(!prompt.contains("only keep"))
    }

    @Test func theInstructionForbidsMakingValuesUp() {
        #expect(Plan.systemInstruction.contains("never invent"))
        #expect(Plan.systemInstruction.contains("\"rows\""))
    }
}

@MainActor
struct PageToSheetRowTests {

    @Test func rowsAreReadFromTheModelsJSON() {
        let reply = """
        ```json
        {"rows":[{"v":["Christine Healy","ProTC Services"],"s":107},{"v":["Kayla Gates","Harmony Transaction"],"s":"4"}]}
        ```
        """
        let rows = Plan.rows(fromReply: reply, columnCount: 2, pageOrderStart: 10)
        #expect(rows?.count == 2)
        #expect(rows?[0].values == ["Christine Healy", "ProTC Services"])
        #expect(rows?[0].sortScore == 107)
        #expect(rows?[1].sortScore == 4)
        #expect(rows?[1].pageOrder == 11)
    }

    @Test func shortRowsArePaddedAndLongOnesCut() {
        let rows = Plan.rows(fromReply: #"{"rows":[{"v":["A"]},{"v":["B","C","D","E"]}]}"#, columnCount: 3, pageOrderStart: 0)
        #expect(rows?[0].values == ["A", "", ""])
        #expect(rows?[1].values == ["B", "C", "D"])
    }

    @Test func plainArraysNumbersAndListsBecomeText() {
        let rows = Plan.rows(fromReply: #"{"rows":[["Name  with\n space", 7, ["zipForm","Glide"]]]}"#, columnCount: 3, pageOrderStart: 0)
        #expect(rows?[0].values == ["Name with space", "7", "zipForm, Glide"])
        #expect(rows?[0].sortScore == 0)
    }

    @Test func emptyRowsAreSkipped() {
        let rows = Plan.rows(fromReply: #"{"rows":[{"v":["",""]},{"v":["A","B"]},"junk"]}"#, columnCount: 2, pageOrderStart: 0)
        #expect(rows?.count == 1)
    }

    @Test func anAnswerThatIsntRowsIsNil() {
        #expect(Plan.rows(fromReply: "sorry, I can't read that page", columnCount: 2, pageOrderStart: 0) == nil)
        #expect(Plan.rows(fromReply: #"{"answer":"none"}"#, columnCount: 2, pageOrderStart: 0) == nil)
    }

    @Test func noRowsIsAnEmptyListNotNil() {
        #expect(Plan.rows(fromReply: #"{"rows":[]}"#, columnCount: 2, pageOrderStart: 0)?.isEmpty == true)
    }
}

@MainActor
struct PageToSheetMergeAndSortTests {

    @Test func theOverlapsCopyIsDroppedAndTheFullerRowKept() {
        let firstPart = [row(["Christine Healy", "ProTC Services", ""], order: 0), row(["Fabiola Dees", "F Dees", "Yes"], order: 1)]
        let secondPart = [row(["christine  healy", "ProTC Services", "Yes"], order: 10_000), row(["Kayla Gates", "Harmony", "No"], order: 10_001)]
        let merged = Plan.merged([firstPart, secondPart])
        #expect(merged.count == 3)
        #expect(merged[0].values == ["christine  healy", "ProTC Services", "Yes"])
        #expect(merged[0].pageOrder == 0)
        #expect(merged.map(\.values.first) == ["christine  healy", "Fabiola Dees", "Kayla Gates"])
    }

    @Test func twoPeopleWithTheSameNameAtDifferentCompaniesStayApart() {
        let merged = Plan.merged([[row(["Jen Smith", "A Co"], order: 0)], [row(["Jen Smith", "B Co"], order: 1)]])
        #expect(merged.count == 2)
    }

    @Test func scoresSortHighestFirstAndTiesKeepPageOrder() {
        let rows = [row(["A"], score: 2, order: 0), row(["B"], score: 9, order: 1), row(["C"], score: 2, order: 2)]
        #expect(Plan.sorted(rows, by: .byScore).map { $0.values[0] } == ["B", "A", "C"])
    }

    @Test func noSortIsPageOrder() {
        let rows = [row(["B"], order: 5), row(["A"], order: 1)]
        #expect(Plan.sorted(rows, by: .none).map { $0.values[0] } == ["A", "B"])
    }

    @Test func aWordColumnSortsAToZWithEmptiesLast() {
        let rows = [row(["", "x"], order: 0), row(["beta", "y"], order: 1), row(["Alpha", "z"], order: 2), row(["item 10", "q"], order: 3), row(["item 9", "r"], order: 4)]
        let sortedNames = Plan.sorted(rows, by: .byColumn(index: 0, descending: false)).map { $0.values[0] }
        #expect(sortedNames == ["Alpha", "beta", "item 9", "item 10", ""])
    }

    @Test func aNumberColumnSortsByValueAndCanGoDescending() {
        let rows = [row(["$1,200"], order: 0), row(["95"], order: 1), row(["300"], order: 2)]
        #expect(Plan.sorted(rows, by: .byColumn(index: 0, descending: false)).map { $0.values[0] } == ["95", "300", "$1,200"])
        #expect(Plan.sorted(rows, by: .byColumn(index: 0, descending: true)).map { $0.values[0] } == ["$1,200", "300", "95"])
    }

    @Test func aColumnPastTheRowSortsAsEmpty() {
        let rows = [row(["A"], order: 0), row(["B", "1"], order: 1)]
        #expect(Plan.sorted(rows, by: .byColumn(index: 1, descending: false)).map { $0.values[0] } == ["B", "A"])
    }

    @Test func numbersAreReadFromMoneyAndPercents() {
        #expect(Plan.numericValue(of: "$1,200.50") == 1200.5)
        #expect(Plan.numericValue(of: "12%") == 12)
        #expect(Plan.numericValue(of: "£3") == 3)
        #expect(Plan.numericValue(of: "Yes") == nil)
    }
}

@MainActor
struct PageToSheetFileTests {

    @Test func theCSVHasAHeaderAndQuotesWhereNeeded() {
        let csv = Plan.csvText(columns: ["Name", "Tools"], rows: [row(["Jane \"JJ\" Doe", "zipForm, Glide"], order: 0), row(["Ali", "Dropbox"], order: 1)])
        #expect(csv == "Name,Tools\r\n\"Jane \"\"JJ\"\" Doe\",\"zipForm, Glide\"\r\nAli,Dropbox\r\n")
    }

    @Test func aCellThatLooksLikeAFormulaNeverRuns() {
        let csv = Plan.csvText(columns: ["Value"], rows: [row(["=HYPERLINK(\"x\")"], order: 0), row(["+SUM(A1)"], order: 1), row(["@cmd"], order: 2)])
        #expect(csv.contains("'=HYPERLINK"))
        #expect(csv.contains("'+SUM(A1)"))
        #expect(csv.contains("'@cmd"))
    }

    @Test func phoneNumbersAndNegativeNumbersStayAsTheyAre() {
        let csv = Plan.csvText(columns: ["Value"], rows: [row(["+1 555-0100"], order: 0), row(["-5"], order: 1)])
        #expect(csv == "Value\r\n+1 555-0100\r\n-5\r\n")
    }

    @Test func theFileIsNamedFromTheAskOrThePage() {
        #expect(Plan.fileName(requestedName: "TC leads.xlsx", pageTitle: "x") == "TC leads.csv")
        #expect(Plan.fileName(requestedName: nil, pageTitle: "TC Directory | C.A.R.") == "TC Directory C.A.R.csv")
        #expect(Plan.fileName(requestedName: "  ", pageTitle: "") == "Dottie sheet.csv")
        #expect(Plan.fileName(requestedName: "a/b:c", pageTitle: "") == "a b c.csv")
        #expect(Plan.fileName(requestedName: String(repeating: "n", count: 100), pageTitle: "").count == 64)
    }
}

@MainActor
struct PageToSheetTabTests {

    private let tabs: [(title: String, address: String)] = [
        (title: "YouTube", address: "https://www.youtube.com/watch?v=abc"),
        (title: "TC Directory", address: "https://www.car.org/transactions/transactioncoordinator/TC-Directory"),
        (title: "Inbox (3) - Gmail", address: "https://mail.google.com/mail/u/0/#inbox")
    ]

    @Test func theTabWithTheAddressIsFound() {
        #expect(Plan.bestTabIndex(matching: "car.org/transactions/transactioncoordinator/TC-Directory", tabs: tabs) == 1)
        #expect(Plan.bestTabIndex(matching: "https://car.org/transactions/transactioncoordinator/tc-directory/", tabs: tabs) == 1)
    }

    @Test func aShorterAddressFindsThePageUnderIt() {
        #expect(Plan.bestTabIndex(matching: "car.org/transactions", tabs: tabs) == 1)
    }

    @Test func wordsFromTheTitleFindTheTab() {
        #expect(Plan.bestTabIndex(matching: "the TC directory", tabs: tabs) == 1)
        #expect(Plan.bestTabIndex(matching: "my gmail inbox", tabs: tabs) == 2)
    }

    @Test func noMatchIsNil() {
        #expect(Plan.bestTabIndex(matching: "kaggle leaderboard", tabs: tabs) == nil)
        #expect(Plan.bestTabIndex(matching: "", tabs: tabs) == nil)
        #expect(Plan.bestTabIndex(matching: "the page", tabs: tabs) == nil)
    }

    @Test func addressesAreComparedWithoutSchemeWwwAndQuery() {
        #expect(Plan.comparableAddress("https://www.Car.org/a/b/?x=1#top") == "car.org/a/b")
        #expect(Plan.comparableAddress("car.org") == "car.org")
    }
}

@MainActor
struct PageToSheetAnswerTests {

    @Test func theAnswerSaysHowManyRowsAndWhere() {
        let answer = Plan.resultText(rowCount: 65, columns: ["Name", "Phone"], pageTitle: "TC Directory", appName: "Numbers",
                                     fileName: "TC Directory.csv", pageWasCut: false, unreadPartCount: 0,
                                     firstRows: [row(["Christine Healy", "661-733-0759"], order: 0)])
        #expect(answer.contains("copied 65 rows (Name, Phone)"))
        #expect(answer.contains("new Numbers sheet"))
        #expect(answer.contains("Christine Healy"))
        #expect(!answer.contains("too long"))
        #expect(!answer.contains("missing"))
    }

    @Test func theAnswerSaysWhatMightBeMissing() {
        let answer = Plan.resultText(rowCount: 10, columns: ["Name"], pageTitle: "Page", appName: "spreadsheet", fileName: "Page.csv",
                                     pageWasCut: true, unreadPartCount: 2, firstRows: [])
        #expect(answer.contains("too long"))
        #expect(answer.contains("2 part(s)"))
    }

    @Test func thePageScriptReadsTablesAndIsCappedAndJSON() {
        let pageScript = DottieBrowser.wholePageJavaScript(characterLimit: 1234)
        #expect(pageScript.contains("var limit=1234;"))
        #expect(pageScript.contains("querySelectorAll('table')"))
        #expect(pageScript.contains("JSON.stringify"))
    }
}

/// A whole copy from page to sheet, with the model's answers made up the
/// way it answers: the page cut into parts, each part's rows, the overlap
/// merged, sorted by the score and written as CSV.
@MainActor
struct PageToSheetJourneyTests {

    @Test func theDirectoryBecomesASortedSheet() {
        let columns = Plan.columns(from: "name, company, website, tools")
        let sortOrder = Plan.sortOrder(columns: columns, sortColumn: nil, descending: false,
                                       sortRule: "the ones with a website and the most tools at the top")
        #expect(sortOrder == .byScore)
        let parts = Plan.parts(of: directoryPageText, characterLimit: 500, overlapCharacters: 300)
        #expect(parts.count >= 2)

        // What the model answers for each part: every whole row it sees.
        let fakeAnswers: [String] = parts.map { part in
            var answerRows: [String] = []
            if part.contains("Christine Healy") {
                answerRows.append(#"{"v":["Christine Healy","ProTC Services","","zipForm, Glide, Docusign, Skyslope, KW Command, Dropbox, Folio"],"s":7}"#)
            }
            if part.contains("Fabiola Dees") {
                answerRows.append(#"{"v":["Fabiola Dees","F Dees Real Estate Services, Inc.","","zipForm, Glide, Skyslope, Docusign, SweetAssist"],"s":5}"#)
            }
            if part.contains("Teresa Arzate") {
                answerRows.append(#"{"v":["Teresa Arzate","Teresa Arzate","https://teresa.sellkern.com","Zipform, Skyslope, Dootlop, Brokermint, Side App, Sweet Assist, Glide, KW Command"],"s":108}"#)
            }
            if part.contains("Kayla Gates") {
                answerRows.append(#"{"v":["Kayla Gates","Harmony Transaction","https://www.linkedin.com/in/kayla-gates-65019735b/","zipForm, MyCB Desk, Dropbox, HomeLight"],"s":104}"#)
            }
            return "{\"rows\":[" + answerRows.joined(separator: ",") + "]}"
        }

        let rowsByPart = fakeAnswers.enumerated().compactMap { partIndex, answer in
            Plan.rows(fromReply: answer, columnCount: columns.count, pageOrderStart: partIndex * 10_000)
        }
        let sheetRows = Plan.sorted(Plan.merged(rowsByPart), by: sortOrder)
        #expect(sheetRows.map { $0.values[0] } == ["Teresa Arzate", "Kayla Gates", "Christine Healy", "Fabiola Dees"])

        let csv = Plan.csvText(columns: columns, rows: sheetRows)
        let csvLines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(csvLines.count == 5)
        #expect(csvLines[0] == "name,company,website,tools")
        #expect(csvLines[1].hasPrefix("Teresa Arzate,Teresa Arzate,https://teresa.sellkern.com,\"Zipform"))
    }
}

@MainActor
struct PageToSheetPlaceTests {

    @Test func claudeHasTheToolAndIsToldToUseIt() {
        #expect(DottieTalkerProtocol.requestToolNames.contains(Plan.functionName))
        #expect(DottieVoiceToolCatalog.directFunctionNames.contains(Plan.functionName))
        let prompt = DottieTalkerProtocol.requestSystemPrompt(personalityLine: "", profile: "")
        #expect(prompt.contains("copy_page_to_sheet, never a screen job"))
    }

    @Test func theToolIsDeclaredWithColumnsRequired() {
        let declaration = DottieVoiceTools.everyFunctionDeclaration.first { $0["name"] as? String == Plan.functionName }
        #expect(declaration != nil)
        let parameters = declaration?["parameters"] as? [String: Any]
        #expect((parameters?["required"] as? [String]) == ["columns"])
    }

    @Test func homeTagsTheAnswerWithTheSheet() {
        #expect(ConversationActionTagPlan.tag(forFunctionName: Plan.functionName, detail: nil)?.title == "Made a sheet")
    }

    @Test func itsCostIsItsOwnCategory() {
        #expect(DottieCostCategory.category(forCallerFile: "Dottie/DottiePageToSheet.swift") == "page_to_sheet")
    }

    @Test func noColumnsIsRefusedBeforeAnythingRuns() async {
        let answer = await DottiePageToSheet.copyPageToSheet(arguments: ["columns": " , "])
        #expect(answer.hasPrefix("error: give the sheet's columns"))
    }
}

/// "why not" after a stopped job: the record now says what the quick move
/// picker did and why it stopped (Wasee, 14 Dec).
@MainActor
struct LastScreenJobHowItWentTests {

    @Test func jevsMovesStuckReasonsAndHandOverAreKept() {
        var stats = DottieJevRunStats()
        stats.moves = 23
        stats.noteStuck(.screenUnchanged)
        stats.noteStuck(.screenUnchanged)
        stats.noteStuck(.lowConfidence)
        stats.userQuestions = 1
        stats.handOverReason = .stepBudget
        let howItWent = DottieLastScreenJob.howItWent(jevStats: stats)
        #expect(howItWent.contains("made 23 moves"))
        #expect(howItWent.contains("moves didn't change the screen (2x), Dottie was guessing (1x)"))
        #expect(howItWent.contains("asked the user 1 question and got 0 answers"))
        #expect(howItWent.contains("because: out of steps"))
    }

    @Test func noJevRunSaysNothing() {
        #expect(DottieLastScreenJob.howItWent(jevStats: nil).isEmpty)
        #expect(DottieLastScreenJob.howItWent(jevStats: DottieJevRunStats()).isEmpty)
    }

    @Test func theRecordHandsItToClaude() {
        let endedAt = Date()
        let record = DottieLastScreenJob(taskText: "copy the TC directory into numbers", resultText: "I stopped before finishing.",
                                         succeeded: false, moveSummaries: [], endedAt: endedAt,
                                         howItWent: "the quick move picker made 40 moves; it handed the job to the step model because: out of steps")
        let section = record.requestPromptSection(now: endedAt)
        #expect(section.contains("how it went: the quick move picker made 40 moves"))
        let plainRecord = DottieLastScreenJob(taskText: "x", resultText: "y", succeeded: true, moveSummaries: [], endedAt: endedAt)
        #expect(!plainRecord.requestPromptSection(now: endedAt).contains("how it went"))
    }
}

@MainActor
struct PageToSheetSpeedTests {

    /// A long directory (3,000 rows) cut into parts, merged and sorted on
    /// the main thread, well under a second's work each.
    @Test func cuttingMergingAndSortingABigPageIsQuick() {
        let pageText = (1...3000).map { "Coordinator \($0) | Company \($0) | 555-\($0) | zipForm, Glide" }.joined(separator: "\n")
        let startedAt = Date()
        let parts = Plan.parts(of: pageText)
        let rowsByPart: [[Plan.Row]] = parts.indices.map { partIndex -> [Plan.Row] in
            (0..<120).map { rowIndex -> Plan.Row in
                row(["Coordinator \(partIndex * 100 + rowIndex)", "Company", "555"], score: Double(rowIndex % 7), order: partIndex * 10_000 + rowIndex)
            }
        }
        let sortedRows = Plan.sorted(Plan.merged(rowsByPart), by: .byScore)
        _ = Plan.csvText(columns: ["Name", "Company", "Phone"], rows: sortedRows)
        _ = Plan.sorted(sortedRows, by: .byColumn(index: 0, descending: false))
        #expect(parts.count > 10)
        #expect(Date().timeIntervalSince(startedAt) < 3)
    }

    @Test func findingTheTabIsQuick() {
        let manyTabs = (1...300).map { (title: "Tab \($0)", address: "https://site\($0).com/page") }
        let startedAt = Date()
        for searchNumber in 0..<300 {
            _ = Plan.bestTabIndex(matching: "site\(searchNumber).com/page", tabs: manyTabs)
        }
        #expect(Date().timeIntervalSince(startedAt) < 3)
    }
}
