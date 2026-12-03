//
//  DottieNotesPagePlan.swift
//  leanring-buddy
//
//  The pure parts of the revamp's notes board and the drawing saved to it
//  (design step 7, 95-drawing-example.js and 96-notes-board.js): the page
//  as white paper or dark (both are drawn and Wasee hasn't picked, so the
//  board's More menu switches), the colours of each, the line under a
//  saved drawing and the saved status in the title bar. Foundation only,
//  so it can be unit tested.
//

import Foundation

enum DottieNotesPagePlan {
    enum PageStyle: String, CaseIterable, Sendable {
        case dark
        case white

        var title: String {
            switch self {
            case .dark: return "Dark page"
            case .white: return "White page"
            }
        }

        var isDark: Bool { self == .dark }

        var backgroundHex: Int { isDark ? 0x14171F : 0xFFFFFF }
        var primaryTextHex: Int { isDark ? 0xF5F5F7 : 0x1D1D1F }
        var secondaryTextHex: Int { isDark ? 0xAEAEB2 : 0x6E6E73 }
        var tertiaryTextHex: Int { isDark ? 0x8E8E93 : 0x8E8E93 }
        var hairlineHex: Int { isDark ? 0x2C2F38 : 0xE5E5EA }
    }

    static let pageStyleDefaultsKey = "notesBoardPageStyle"

    /// Today's dark page until Wasee picks one.
    static func pageStyle(in defaults: UserDefaults = .standard) -> PageStyle {
        defaults.string(forKey: pageStyleDefaultsKey).flatMap(PageStyle.init(rawValue:)) ?? .dark
    }

    static func choosePageStyle(_ pageStyle: PageStyle, in defaults: UserDefaults = .standard) {
        defaults.set(pageStyle.rawValue, forKey: pageStyleDefaultsKey)
    }

    /// The title bar's status: "Saved to Notes" once the page is on disk.
    static func savedStatusText(hasSavedFile: Bool, isWriting: Bool) -> String? {
        if isWriting { return "Writing\u{2026}" }
        return hasSavedFile ? "Saved to Notes" : nil
    }
}

enum DottieBoardSnapshotPlan {
    /// The line under a drawing saved from the board: "Drawing from 4 Dec · 6 steps".
    static func caption(drawnAt drawingDate: Date, stepCount: Int, calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_GB")) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.calendar = calendar
        dateFormatter.timeZone = calendar.timeZone
        dateFormatter.locale = locale
        dateFormatter.setLocalizedDateFormatFromTemplate("d MMM")
        let dateText = dateFormatter.string(from: drawingDate)
        guard stepCount > 0 else { return "Drawing from \(dateText)" }
        return "Drawing from \(dateText) \u{00B7} \(stepCount) \(stepCount == 1 ? "step" : "steps")"
    }
}
