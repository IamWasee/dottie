//
//  ConversationMarkdown.swift
//  leanring-buddy
//
//  Dottie's answers in Home → Conversation, shown the way they're meant to
//  look: **bold**, *italic*, `code` and links drawn as such instead of the
//  raw stars and backticks, list dashes as bullets and "# " headings in
//  bold. Line breaks are kept. Foundation only, so it can be unit tested.
//

import Foundation

enum ConversationMarkdown {
    /// The answer with its markdown applied. Text that isn't valid markdown
    /// comes back as it was written.
    static func attributedText(from rawText: String) -> AttributedString {
        let preparedText = textWithBulletsAndHeadings(rawText)
        let parsingOptions = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: preparedText, options: parsingOptions)) ?? AttributedString(rawText)
    }

    /// "- item" and "* item" become "• item"; "# Title" (any level) becomes
    /// "**Title**". The inline parser leaves block syntax alone, so these
    /// are turned into what it does draw.
    static func textWithBulletsAndHeadings(_ rawText: String) -> String {
        rawText
            .components(separatedBy: "\n")
            .map { line -> String in
                let leadingSpaces = String(line.prefix { $0 == " " })
                let restOfLine = line.dropFirst(leadingSpaces.count)
                if restOfLine.hasPrefix("- ") || restOfLine.hasPrefix("* ") {
                    return leadingSpaces + "• " + restOfLine.dropFirst(2)
                }
                if restOfLine.hasPrefix("#") {
                    let headingText = restOfLine.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                    if !headingText.isEmpty && restOfLine.drop(while: { $0 == "#" }).first == " " {
                        return leadingSpaces + "**" + headingText + "**"
                    }
                }
                return line
            }
            .joined(separator: "\n")
    }
}
