//
//  DottieStreamedMovesPlan.swift
//  leanring-buddy
//
//  The pure parts of a screen step whose answer streams in move by move
//  (`"streamMoves": true` on the Worker's /chat). The step model can give
//  several sure moves in one answer ("click the search box, type cats,
//  press Return"), and each runs the moment its line arrives instead of
//  one model round trip per move. A move written for the screen as it was
//  is held back once an earlier move brought another page or window to the
//  front, so nothing lands on a page the model never saw. Foundation only,
//  so it can be unit tested.
//

import Foundation

nonisolated enum DottieStreamedMovesPlan {
    /// One streamed line as the event data `GeminiServerSentEvents.parts`
    /// reads, or nil for a line that carries no event (blank lines, event
    /// names, comments).
    static func eventData(fromLine line: String) -> Data? {
        let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedLine.hasPrefix("data:") else { return nil }
        let eventJSON = trimmedLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard eventJSON.hasPrefix("{") else { return nil }
        return Data(("data: " + eventJSON).utf8)
    }

    /// What tells one front window from another: the app and the window's
    /// title (a browser's title changes with its page).
    static func windowKey(processID: Int32, title: String) -> String {
        "\(processID)|\(title.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    /// The answer to a move held back because the page changed under it.
    static let notDoneAfterPageChangedResult =
        "not done: an earlier move in this answer brought another page or window to the front, so this move was planned on a screen that's gone. Look at the new screen and decide again."
}
