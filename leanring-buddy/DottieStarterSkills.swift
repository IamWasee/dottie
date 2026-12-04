//
//  DottieStarterSkills.swift
//  leanring-buddy
//
//  The skills Dottie offers in Home → Skills → Discover before there is a
//  catalog server (design/brief.md §6): each is a real SKILL.md a Dot can
//  follow, written for the tools a Dot has (a shell in its folder, files,
//  the web, AppleScript and the command-line tools on the Mac). Adding one
//  writes it into the skills library like any other skill. Foundation
//  only, so it can be unit tested.
//

import Foundation

struct DottieStarterSkill: Equatable, Sendable {
    let displayName: String
    /// The front matter's description: when a Dot should use it.
    let whenToUse: String
    /// One line for the card.
    let summary: String
    let category: HomeSkillsPlan.Category
    let symbolName: String
    let whatItCanDo: [String]
    let exampleAsks: [String]
    let needs: [String]
    let isFeatured: Bool
    let instructions: String

    var skillName: String { ClickySkillLibrary.skillName(from: displayName) }
}

enum DottieStarterSkills {
    static let all: [DottieStarterSkill] = [
        DottieStarterSkill(
            displayName: "Make a slide deck",
            whenToUse: "When the user wants slides, a deck or a presentation made from notes, a document or a chat.",
            summary: "Turns notes, a doc or a chat into a clean Keynote deck.",
            category: .writing, symbolName: "rectangle.on.rectangle", whatItCanDo: [
                "Outline a deck from rough notes",
                "One idea per slide, with speaker notes",
                "Charts from numbers you give it"
            ],
            exampleAsks: ["Make a pitch deck from my notes", "Ten slides on Q3 sales"],
            needs: ["Keynote", "Automation permission"], isFeatured: true,
            instructions: """
            1. Read what the user gave you (notes, a file, numbers). If there is no clear audience or length, assume 8 to 12 slides for a general audience.
            2. Write the outline first in output/deck-outline.md: a title slide, then one slide per idea with a short title (under 8 words), at most 4 bullet lines, and speaker notes underneath.
            3. Build the deck in Keynote with AppleScript (osascript): make a new document with the default theme, add one slide per outline entry using the "Title & Bullets" layout, set the title and body, and put the speaker notes in each slide's presenter notes.
            4. For numbers, make a chart: write the data to a CSV in output/ and add a chart slide, or describe the chart in the notes if Keynote can't make it.
            5. Save it as output/<short name>.key and also export a PDF next to it.
            6. Reply with the file names and the slide titles in one list. Never send or share the deck yourself.
            """
        ),
        DottieStarterSkill(
            displayName: "Weekly research digest",
            whenToUse: "When the user wants to follow topics and get one page of what changed, once or on a schedule.",
            summary: "Collects what changed on topics you follow into one page.",
            category: .research, symbolName: "book", whatItCanDo: [
                "Search the web for news on each topic",
                "Keep only what's new since the last digest",
                "One page with links, newest first"
            ],
            exampleAsks: ["Every Monday, a digest on AI agents and Swift", "What's new on knee MRI research this week?"],
            needs: [], isFeatured: true,
            instructions: """
            1. Take the topics from the task. Keep a file output/digest-topics.md with them so later runs use the same list.
            2. For each topic, search the web (the search command you were given) for the last 7 days, and open the 3 to 5 best results to read them.
            3. Compare with the last digest in output/ (digest-YYYY-MM-DD.md) and leave out anything already reported.
            4. Write output/digest-<today>.md: a heading per topic, then 2 to 5 lines each, every line a plain sentence with its link at the end.
            5. If nothing is new on any topic and this is a routine run, reply with exactly NOTHING NEW.
            6. Otherwise reply with the three most important lines and the file name. If the user asked for a schedule, set it up as a routine.
            """
        ),
        DottieStarterSkill(
            displayName: "Clean up Downloads",
            whenToUse: "When the user asks to tidy, sort or clean a folder such as Downloads or the Desktop.",
            summary: "Sorts files into folders by type and date, and finds duplicates.",
            category: .files, symbolName: "folder", whatItCanDo: [
                "Sort files into folders by kind",
                "Find exact duplicates",
                "List big files nobody opened in months"
            ],
            exampleAsks: ["Clean up my Downloads", "Sort my Desktop by month"],
            needs: ["Access to the folder"], isFeatured: true,
            instructions: """
            Never delete anything. Moving to the Trash or removing files needs the user's yes first, every time.

            1. List the folder (not inside apps or packages). Count files by kind: Pictures, Documents, PDFs, Spreadsheets, Archives, Installers, Videos, Audio, Other.
            2. Write the plan to output/cleanup-plan.md: which file goes to which folder, duplicates (same size and same SHA-256; keep the oldest) and big files (over 200 MB, not opened in 90 days).
            3. Show the user the plan in short: how many files move where, how many duplicates, how much space the big ones take. Ask before moving if they didn't say "go ahead".
            4. Move files into subfolders of the same folder (Pictures, Documents…). Never overwrite: add " 2" to a name that's taken.
            5. Save output/cleanup-undo.sh that moves every file back, and say it's there.
            """
        ),
        DottieStarterSkill(
            displayName: "Rename photos by date",
            whenToUse: "When the user wants photos or videos renamed or sorted by when they were taken.",
            summary: "Renames photos from when they were taken, in bulk.",
            category: .files, symbolName: "photo.on.rectangle", whatItCanDo: [
                "Read the date each photo was taken",
                "Rename to 2026-12-03 14.05.22.jpg style",
                "Sort into a folder per month"
            ],
            exampleAsks: ["Rename the photos in Pictures/Trip by date", "Sort my camera folder by month"],
            needs: ["ExifTool"], isFeatured: false,
            instructions: """
            1. Check that exiftool is installed (command -v exiftool). If not, say so and ask the user to add ExifTool from Home → Skills → Tools.
            2. Do a dry run first: exiftool -d '%Y-%m-%d %H.%M.%S%%-c.%%e' '-testname<DateTimeOriginal' on the folder, and show the user 5 example renames and the total.
            3. Files with no DateTimeOriginal keep their names; list them.
            4. After the user says go ahead, run the same command with -FileName instead of -testname. For "by month", use -d '%Y-%m/%Y-%m-%d %H.%M.%S%%-c.%%e' '-Directory<DateTimeOriginal'.
            5. Never delete originals. Reply with how many were renamed and where.
            """
        ),
        DottieStarterSkill(
            displayName: "Summarize a PDF",
            whenToUse: "When the user wants a long PDF, report or paper read and summed up.",
            summary: "Reads a long PDF and writes a one-page summary with the key numbers.",
            category: .study, symbolName: "doc.text", whatItCanDo: [
                "Pull the text out of any PDF",
                "A one-page summary with page numbers",
                "Key numbers and dates in a table"
            ],
            exampleAsks: ["Summarize the PDF on my Desktop", "What does this contract say about cancelling?"],
            needs: [], isFeatured: false,
            instructions: """
            1. Get the text: pdftotext -layout file.pdf output/<name>.txt if pdftotext exists, otherwise read the PDF with Python (pypdf) or your own file reader. A scanned PDF with no text: say so and try tesseract if it's installed.
            2. Read it all. Note the page of each important point.
            3. Write output/<name>-summary.md: what it is (one line), the 5 to 8 main points with (p. N), a table of key numbers and dates, and anything the user must act on.
            4. If the user asked a question about it, answer that first, quoting the exact sentence and its page.
            5. Reply with the answer or the main points, and the file name.
            """
        ),
        DottieStarterSkill(
            displayName: "Spreadsheet to chart",
            whenToUse: "When the user wants a chart, totals or a quick analysis of a spreadsheet or CSV file.",
            summary: "Turns a spreadsheet into totals and a clear chart.",
            category: .dataEntry, symbolName: "chart.bar", whatItCanDo: [
                "Read Excel, Numbers exports and CSV",
                "Totals, averages and the biggest changes",
                "A PNG chart ready to paste"
            ],
            exampleAsks: ["Chart my monthly spending from this CSV", "Which product sold best last quarter?"],
            needs: ["Python 3"], isFeatured: false,
            instructions: """
            1. Open the file with Python (pandas with openpyxl for .xlsx; the csv module if pandas isn't there). For a .numbers file, ask the user to export it as CSV or Excel.
            2. Show the columns and the first rows to yourself, and pick what the user asked about. If it's unclear, chart the main number over time.
            3. Work out the totals, averages and the biggest changes, and write them to output/<name>-numbers.md.
            4. Make one chart with matplotlib: a clear title, labelled axes, no more than 8 categories (group the rest as Other). Save output/<name>-chart.png.
            5. Never change the user's original file. Reply with the 3 most useful findings and the file names.
            """
        ),
        DottieStarterSkill(
            displayName: "Meeting notes to action items",
            whenToUse: "When the user gives meeting notes or a transcript and wants the decisions and to-dos.",
            summary: "Turns notes or a transcript into decisions, owners and dates.",
            category: .workAndOffice, symbolName: "checklist", whatItCanDo: [
                "Find every decision and to-do",
                "Who does what, by when",
                "Add them to Reminders if asked"
            ],
            exampleAsks: ["Pull the action items out of today's meeting notes", "Who promised what in this transcript?"],
            needs: [], isFeatured: false,
            instructions: """
            1. Read the notes or transcript the user gave (Dottie's meeting notes are Markdown files the user can point you to).
            2. Write output/<meeting>-actions.md with three parts: Decisions (one line each), Action items (a checklist: what, who, by when; write "no date" when none was said) and Open questions.
            3. Only list what was really said; don't invent owners or dates.
            4. If the user asked, add each action item with a date to Reminders with AppleScript (list "Dottie" unless they name one).
            5. Reply with the action items as a short list and the file name.
            """
        ),
        DottieStarterSkill(
            displayName: "Draft email replies",
            whenToUse: "When the user wants replies written for emails, in their own voice, without sending them.",
            summary: "Writes replies in your voice and leaves them as drafts.",
            category: .writing, symbolName: "envelope", whatItCanDo: [
                "Read the email you point to",
                "Match how you usually write",
                "Leave a draft in Mail, never send"
            ],
            exampleAsks: ["Draft a reply to the last email from Sam", "Say no politely to this invite"],
            needs: ["Mail", "Automation permission"], isFeatured: false,
            instructions: """
            Never send an email. Drafts only.

            1. Find the email the user means with AppleScript in Mail (by sender, subject or the selected message). Read it and the thread before it.
            2. Look at 3 of the user's own sent emails to the same person or similar ones, to match their greeting, length and sign-off.
            3. Write the reply: answer every question asked, keep it short, and say clearly what happens next.
            4. Save it as a draft reply in Mail (make a reply to the message, set its content, save, don't send). Also write the text to output/draft-<subject>.md.
            5. Reply to the user with the draft text and say it's waiting in Mail's Drafts.
            """
        )
    ]

    static func starterSkill(named skillName: String) -> DottieStarterSkill? {
        all.first { $0.skillName == skillName }
    }
}
