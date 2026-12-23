//
//  DottieAnchorMeasurePlan.swift
//  leanring-buddy
//
//  The pure parts of measuring where a drawing's anchors are (drawing plan
//  PR 1, Wasee 23 Dec: "start with precision"). A drawing used to rest on
//  one box guessed from a squeezed screenshot, a few grid steps off on a
//  Retina screen, so rings and arrows missed small words. Now the words the
//  anchor names are looked for in what the Mac reads on screen, and the
//  thing's real frame is used; the guessed box only picks between equal
//  matches or stands in when nothing was read. Foundation only, so it can
//  be unit tested.
//

import CoreGraphics
import Foundation

enum DottieAnchorMeasurePlan {

    /// One word read on screen, in global AppKit points.
    struct ScreenWord: Equatable, Sendable {
        let text: String
        let frame: CGRect
    }

    /// One line read on screen, its words left to right.
    struct ScreenLine: Equatable, Sendable {
        let words: [ScreenWord]
    }

    /// Where an anchor's frame came from, best first.
    enum Source: String, Equatable, Sendable {
        case accessibility
        case screenText = "screen text"
        case model
    }

    struct MeasuredAnchor: Equatable, Sendable {
        let frame: CGRect
        let source: Source
        /// The words found on screen, so the anchor can be found again
        /// before each step and while the drawing stays up.
        let wantedText: String?
        /// Where those words were read, which may be inside the frame (a
        /// button around its word).
        let textFrame: CGRect?

        /// The anchor after its words moved to a new place on screen: the
        /// frame moves with them.
        func moved(toTextFrame newTextFrame: CGRect) -> MeasuredAnchor {
            guard let textFrame else { return self }
            let moveX = newTextFrame.midX - textFrame.midX
            let moveY = newTextFrame.midY - textFrame.midY
            return MeasuredAnchor(frame: frame.offsetBy(dx: moveX, dy: moveY), source: source,
                                  wantedText: wantedText, textFrame: newTextFrame)
        }
    }

    // MARK: - What the description names

    /// Words before a name in a description: "the button labeled Export".
    private static let namingWords = ["labeled", "labelled", "called", "named", "titled", "reading", "says", "saying", "the word", "the words", "the text"]

    /// Words that end a name taken after a naming word. Smaller words
    /// ("in", "at") may be part of the name ("Sign in"), so the name is
    /// tried with fewer and fewer of its words instead.
    private static let nameStopWords: Set<String> = [
        "that", "which", "where", "with", "button", "link", "tab", "menu", "field", "near", "beside", "inside"
    ]

    /// Things that aren't text even when a label is named: the dot labeled
    /// A is the dot, not the letter beside it.
    private static let nonTextThingWords: Set<String> = [
        "dot", "point", "vertex", "corner", "end", "line", "curve", "arrow", "axis", "axes", "graph", "area",
        "region", "shape", "triangle", "square", "rectangle", "circle", "angle", "picture", "image", "photo",
        "icon", "chart", "bar", "segment", "edge", "tip", "logo", "plot", "diagram", "map", "video", "player",
        // The words are only part of these, so their frame isn't the thing.
        "row", "column", "cell", "table", "list", "paragraph", "section", "card", "window", "panel", "sidebar", "toolbar"
    ]

    /// Controls whose real frame Accessibility can give.
    private static let controlWords: Set<String> = [
        "button", "link", "tab", "menu", "field", "checkbox", "toggle", "switch", "box", "dropdown", "option", "item"
    ]

    /// The texts an anchor's description quotes or names, in the order
    /// they appear: "the “Export” button" → ["Export"], "the boxed
    /// equation y = -1/3 x + 29/3" → ["y = -1/3 x + 29/3"].
    static func wantedTexts(inDescription description: String) -> [String] {
        var found: [String] = []
        func keep(_ text: String) {
            let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!?").union(.whitespaces))
            guard !compact(trimmed).isEmpty, !found.contains(trimmed) else { return }
            found.append(trimmed)
        }
        // Quoted text, in straight or curly quotes.
        let quotePatterns = [#""([^"]{1,80})""#, #"“([^”]{1,80})”"#, #"(?:^|\s)'([^']{1,80})'(?=\s|$|[.,;:])"#, #"‘([^’]{1,80})’"#]
        for pattern in quotePatterns {
            for capture in captures(of: pattern, in: description) { keep(capture) }
        }
        // A name after a naming word: up to four words, stopping at words
        // like "in" or "button".
        for namingWord in namingWords {
            var searchStart = description.startIndex
            while let range = description.range(of: namingWord + " ", options: .caseInsensitive, range: searchStart..<description.endIndex) {
                searchStart = range.upperBound
                let followingText = description[range.upperBound...]
                guard !followingText.hasPrefix("\""), !followingText.hasPrefix("“"), !followingText.hasPrefix("'") else { continue }
                var nameWords: [String] = []
                for word in followingText.split(separator: " ").prefix(4) {
                    let bareWord = String(word).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()"))
                    if nameStopWords.contains(bareWord.lowercased()) || bareWord.isEmpty { break }
                    nameWords.append(bareWord)
                    if word.last.map({ ".,;:".contains($0) }) == true { break }
                }
                // Longest first: "Sign in at the", "Sign in at", "Sign in", "Sign".
                for wordCount in stride(from: nameWords.count, through: 1, by: -1) {
                    keep(nameWords.prefix(wordCount).joined(separator: " "))
                }
            }
        }
        // A control named by the words before it: "the Add track button".
        let controlPattern = #"(?i)\b(?:the|a|an)\s+((?:(?!\bthe\b)[^,;"“”]){1,40}?)\s+(?:button|link|tab|menu|field|checkbox|option)\b"#
        for capture in captures(of: controlPattern, in: description) { keep(capture) }
        // Math written out: "the equation y = 2x + 1".
        for mathWord in ["equation", "formula", "expression"] {
            if let range = description.range(of: mathWord + " ", options: .caseInsensitive) {
                let mathText = description[range.upperBound...]
                    .prefix { !",;".contains($0) }
                if mathText.contains("=") || mathText.contains(where: \.isNumber) { keep(String(mathText)) }
            }
        }
        return found
    }

    /// Whether the description is about text or a control with words on
    /// it, so the words' frame is the thing itself.
    static func describesTextItself(_ description: String) -> Bool {
        let words = Set(plainWords(description))
        return words.isDisjoint(with: nonTextThingWords)
    }

    /// Whether the thing is a control, so its whole frame (the button
    /// around the word) is wanted.
    static func describesControl(_ description: String) -> Bool {
        let words = Set(plainWords(description))
        return !words.isDisjoint(with: controlWords) && words.isDisjoint(with: nonTextThingWords)
    }

    // MARK: - Finding the words on screen

    /// Every place the text shows on screen: words that start and end on
    /// word edges, read without spaces or punctuation so "y = -1/3x" and
    /// "y = -1/3 x" match. Each frame is the union of the words it covers.
    static func matches(of wantedText: String, in screenLines: [ScreenLine]) -> [CGRect] {
        let wanted = compact(wantedText)
        guard !wanted.isEmpty else { return [] }
        var found: [CGRect] = []
        for line in screenLines {
            let compactWords = line.words.map { compact($0.text) }
            for startIndex in compactWords.indices where !compactWords[startIndex].isEmpty {
                guard wanted.hasPrefix(compactWords[startIndex]) else { continue }
                var joined = ""
                var frame = CGRect.null
                for endIndex in startIndex..<compactWords.count {
                    joined += compactWords[endIndex]
                    frame = frame.union(line.words[endIndex].frame)
                    if joined == wanted {
                        found.append(frame)
                        break
                    }
                    if joined.count >= wanted.count || !wanted.hasPrefix(joined) { break }
                }
            }
        }
        return found
    }

    /// How far a read match may be from the guessed box and still be the
    /// thing meant: its own size or more, at least 80 points.
    static func allowedDistance(fromGuess guessFrame: CGRect) -> CGFloat {
        max(80, hypot(guessFrame.width, guessFrame.height) * 1.5)
    }

    /// The anchor's frame: the words read on screen when they're clearly
    /// the thing (one long match, or the match nearest the guess), else
    /// the guessed box, else nothing.
    static func measuredAnchor(description: String, modelFrame: CGRect?, screenLines: [ScreenLine]) -> MeasuredAnchor? {
        if describesTextItself(description) {
            for wantedText in wantedTexts(inDescription: description) {
                let found = matches(of: wantedText, in: screenLines)
                guard !found.isEmpty else { continue }
                if let modelFrame {
                    let guessCenter = CGPoint(x: modelFrame.midX, y: modelFrame.midY)
                    let nearest = found.min { distance(from: $0, to: guessCenter) < distance(from: $1, to: guessCenter) }
                    if let nearest, distance(from: nearest, to: guessCenter) <= allowedDistance(fromGuess: modelFrame) {
                        return MeasuredAnchor(frame: nearest, source: .screenText, wantedText: wantedText, textFrame: nearest)
                    }
                } else if found.count == 1, compact(wantedText).count >= 3 {
                    return MeasuredAnchor(frame: found[0], source: .screenText, wantedText: wantedText, textFrame: found[0])
                }
            }
        }
        return modelFrame.map { MeasuredAnchor(frame: $0, source: .model, wantedText: nil, textFrame: nil) }
    }

    /// Whether the read words alone settle every anchor, so the drawing
    /// doesn't wait for the model's guess: each describes text with one
    /// clear match on screen.
    static func everyAnchorMeasuredWithoutGuess(descriptions: [String], screenLines: [ScreenLine]) -> Bool {
        !descriptions.isEmpty && descriptions.allSatisfy { description in
            measuredAnchor(description: description, modelFrame: nil, screenLines: screenLines)?.source == .screenText
        }
    }

    // MARK: - Finding it again

    /// Where an anchor's words are now: the match nearest where they
    /// were, when one is close enough (a scroll moves it, a different word
    /// far away is something else). nil when the words are gone.
    static func followedFrame(of wantedText: String, previousFrame: CGRect, in screenLines: [ScreenLine], maximumMove: CGFloat) -> CGRect? {
        let previousCenter = CGPoint(x: previousFrame.midX, y: previousFrame.midY)
        let nearest = matches(of: wantedText, in: screenLines)
            .min { distance(from: $0, to: previousCenter) < distance(from: $1, to: previousCenter) }
        guard let nearest, distance(from: nearest, to: previousCenter) <= maximumMove else { return nil }
        return nearest
    }

    /// The one move every followed anchor made (a scroll or a moved
    /// window), when they agree within a few points. nil when they moved
    /// different ways, so marks aren't dragged after a page that changed.
    static func sharedMove(from previousFrames: [CGRect], to currentFrames: [CGRect]) -> CGVector? {
        guard !previousFrames.isEmpty, previousFrames.count == currentFrames.count else { return nil }
        let moves = zip(previousFrames, currentFrames).map { CGVector(dx: $1.midX - $0.midX, dy: $1.midY - $0.midY) }
        let first = moves[0]
        guard moves.allSatisfy({ abs($0.dx - first.dx) <= 4 && abs($0.dy - first.dy) <= 4 }) else { return nil }
        return first
    }

    /// A move big enough to redraw the marks for.
    static func isWorthFollowing(_ move: CGVector) -> Bool {
        hypot(move.dx, move.dy) >= 3
    }

    /// The area read again around an anchor to find it after a scroll.
    static func followSearchArea(around frame: CGRect, displayFrame: CGRect) -> CGRect {
        frame.insetBy(dx: -max(220, frame.width), dy: -max(260, frame.height * 3)).intersection(displayFrame)
    }

    // MARK: - Helpers

    /// Lowercase letters and digits only.
    static func compact(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    private static func plainWords(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
    }

    private static func distance(from frame: CGRect, to point: CGPoint) -> CGFloat {
        hypot(frame.midX - point.x, frame.midY - point.y)
    }

    private static func captures(of pattern: String, in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }
}
