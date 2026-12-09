# Dottie revamp: design hand-off

Everything an agent needs to apply the revamp to the app is in this folder. Start here.

| File | What it is |
|---|---|
| `brief.md` | The designer brief: product, rules, every surface, flows, states, tokens, motion |
| `../leanring-buddy/DesignTokens.swift` | Colours, Dot palette, spacing and radii exported from the Figma file (moved into the app in step 1) |
| `figma-builder/src/*.js` | The Figma plugin that drew every screen. **This is the exact spec**: sizes, padding, colours (by token name), copy and layout for each frame |
| `figma-builder/tests/mock-run.js` | Smoke test for the plugin (`cd figma-builder && ./build.sh && node tests/mock-run.js`) |

The Figma file itself ("Dottie — App revamp") is private to the owner. You don't need it: every
frame in it comes from `figma-builder/src/`. Read the builder for a screen to see what it looks like.

## Decisions that override the brief

- **Sidebar (owner decision, 4 Dec 2026):** Conversation, with **Apps she knows**, **Notes and
  drawings** and **Connections** nested under it; then **Dots**; then **Skills**. That's all.
  **Usage and plan** moves inside Settings. **Settings** is not a sidebar page: it opens from a gear
  icon beside the account row at the bottom of the sidebar. (`35-home-kit.js` → `homeWindow`.)
- **More (owner request, 9 Dec 2026):** a collapsible **More** item under Skills holds Projects, Code,
  Pictures, Smart Replays, Smart Home, Brain, Meetings, Phone, Profile and Admin (Admin only once
  unlocked). It's closed unless one of those pages is showing. (`MORE_PAGES` in `35-home-kit.js`.)
- **Keys are never shown:** MCP tokens, Home Assistant tokens and the like show as "set ••••" with
  Edit, and live in the Keychain. (Brain → Tools and privacy, Smart Home.)
- **Permissions:** all 12 the app defines in `DottiePermissions.swift` (the brief lists 10).
- **Still undecided, don't guess:** accent blue or gold-violet; notes board white or dark (both are
  drawn); Dots Premium-only or not; merging Connections into Skills; which old pages are cut.

## Where each design goes in the app

| Figma section | Plugin source | Swift files |
|---|---|---|
| Home sidebar (every Home frame) | `35-home-kit.js` (`homeWindow`) | `HomeSpaceRootView.swift`: replace the 15-page enum with the sidebar above |
| Home · Conversation | `40-conversation.js` | Conversation page in `HomeSpaceRootView.swift`; data in `ConversationStore.swift` |
| Home · Conversation sections | `90-apps-she-knows.js`, `91-notes-connections.js` | `DottieAppLessons.swift`, `DottieWatchAndLearn.swift`, `DottieNotesBoard.swift`, `DottieConnectedTools.swift`, `DottiePhoneBridge.swift`, `DottieClaudeAccount.swift` |
| Home · Dots (+ Chat, Files, Routines, Settings tabs) | `50-dots.js`, `52-dot-tabs.js` | `HomeClickysView.swift`, `ClickyRoster.swift`, `ClickyRoutines.swift` (Dots are "Clickys" in type names) |
| Home · Skills (+ Installed, Made by me, states) | `60-skills.js`, `62-skills-tabs.js` | `HomeSkillsView.swift`, `ClickySkillLibrary.swift`, `HomeToolsView.swift`, `HomeAddToolViews.swift` |
| Settings (10 groups + Account) | `80-settings.js` | `DottieSettingsViews.swift`, `DottieEverydaySettings.swift`, `DottiePermissions.swift`, `DottieUsage.swift`, `DottieUpdater.swift`, `DottieSelfCheck.swift`, `DottieAwayMode.swift` |
| Home · More: Projects, Pictures | `93-more-work.js` | `HomeLibraryViews.swift`, `DottieProjects.swift`, `DottieImageMemory.swift` |
| Home · More: Code | `93-more-work.js` (`codePage`) | `HomeCodeView.swift`, `DottieCodeWorkspace.swift` |
| Home · More: Smart Replays (list + editor) | `93-more-work.js` (`replaysPage`) | `HomeSmartReplaysView.swift`, `DottieSmartReplays.swift` |
| Home · More: Smart Home | `94-more-home.js` | `HomeSmartHomeView.swift`, `DottieSmartHome.swift` |
| Home · More: Brain (3 tabs) | `94-more-home.js` | `HomeBrainView.swift`, `DottieEpisodicMemoryTimeline.swift`, `DottieBrain.swift` |
| Home · More: Meetings, Phone, Profile, Admin | `94b-more-you.js` | `HomeMeetingsView.swift`, `HomePhoneView.swift`, `HomeProfileView.swift`, `HomeFormDetailsSection.swift`, `HomeAdminView.swift` |
| Notch island (17 states) and Notch · 14", 16", no notch | `10-notch.js`, `97-surfaces.js` (`notchOnMac`) | `NotchRootView.swift`, `NotchPresenter.swift`, `NotchWindowManager.swift`, `NotchPeekFiles.swift` |
| Menu bar panel | `70-menubar.js` | `MenuBarPanelManager.swift`, `CompanionPanelView.swift` |
| Dots dock + card, every state | `97-surfaces.js` (`dotTile`, `dockOnEdge`, `overflowGrid`, `dotCard`) | **New.** No dock exists yet: a non-activating `NSPanel` pinned to the main display's right edge, like the notch window |
| On-screen layer; Drawings · worked example | `97-surfaces.js`, `95-drawing-example.js` | `OverlayWindow.swift`, `ScreenAnnotationManager.swift`, `DottieDrawingOverlay.swift`, `DottieSketchArtist.swift` |
| Notes board | `96-notes-board.js` | `DottieNotesBoard.swift` |
| Components · Home kit | `98c-components.js` | Shared SwiftUI views, one per component |
| States · patterns (14) | `98-states-assets.js` | Shared empty / loading / error / offline / locked views |
| Flows A–H | `98f-flows.js` | First run (flow A) is new; the others are the screens above working together |
| Assets: menu bar icon | `98-states-assets.js` (`MENUBAR_SVG`) | Template PDF in `Assets.xcassets`, 18 pt |

## Translating the plugin to SwiftUI

- `K.C('surface1')` etc. → `DS.Colors.surface1`. `K.F('panel')` → `DS.Colors.floatPanel`.
  `K.dotVar('coral', 3)` → `DotPalette.coral[2]`.
- Text styles: `cap` 11, `capE` 11 semibold, `body` 13, `bodyE` 13 semibold, `head` 17 semibold,
  `t3` 20 semibold, `t1` 28 bold, all the system font (Figma uses Inter as a stand-in for SF Pro).
- `box('HORIZONTAL' | 'VERTICAL', …, { itemSpacing, padding… })` → `HStack` / `VStack` with that
  spacing and padding. `layoutGrow = 1` → `Spacer()` / `.frame(maxWidth: .infinity)`.
- Icons are SVG in the plugin; use the SF Symbol with the same meaning. Only the menu bar icon,
  Dottie's eyes and the 20 Dot glyphs are custom art.
- Home stays flat (native Mac). Floating surfaces get the soft shadow. 8 pt grid; radii 6/8/10/12,
  cards 12, tiles 10, dock strip 14.
- Motion: notch spring ~0.35 s; cursor arc 0.3 s; dock tile pop 0.6 → 1; card slide 0.2 s.
  Reduce Motion → fades.

## Order of work (one pull request each)

1. Move `DesignTokens.swift` into `leanring-buddy/`, then build the shared components from
   `98c-components.js` as SwiftUI views. Nothing visible changes yet.
2. Sidebar + Settings window (the new navigation).
3. Conversation and its three sections, then the More pages.
4. Dots page, then the dock and card.
5. Skills marketplace.
6. Notch states and sizes, menu bar panel.
7. Drawings style and the notes board.
8. First run (flow A) and the state patterns everywhere.

Each pull request must build in CI (`.github/workflows/build.yml`, macOS runner). The unit tests need
a real Mac with permissions, so the owner checks the look on their Mac before merging. Follow the
repo's `CLAUDE.md` for code style and architecture.

## Prompt for a cloud agent

> Read `design/README.md` and `design/brief.md`. Do step N of "Order of work" on a new branch.
> Match sizes, padding, colours and copy to the plugin source in `design/figma-builder/src/`
> exactly, using `DS.Colors` and `DesignTokens.swift`. Keep the change to that step, make sure the
> CI build passes, and open a pull request with screenshots-to-check listed in the description.
