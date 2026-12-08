# Dottie designer brief

## 1. Product, people and design rules

**Dottie is a little dot who lives in your Mac's notch and does your computer work for you.** You talk to her (hold a shortcut) or type to her. She answers, points at things on screen, does jobs inside any app or website (even ones with no API), learns an app when you show her once, draws explanations on your screen, and runs a team of helpers called **Dots** that work in the background.

### Who it's for

| Person | What they want from Dottie |
| --- | --- |
| Everyday Mac user (free) | Quick answers, open things, music, reminders, "do this on screen for me" |
| Office worker doing repetitive data entry (ERP, billing, logistics, catalog) | Show Dottie once, then she repeats the job across many records |
| Student | Dottie draws and explains on screen, like a tutor at a whiteboard |
| Power user (Premium) | Many Dots working at once, skills from the marketplace, connected apps |

### The feel

- **A companion, not a tool.** She has eyes in the notch, a personality and a voice. She should feel alive but never in the way.
- **Quiet by default.** She stays at the edges of the screen (notch, right-side dock, menu bar) and only grows when there's something to show. Wasee's complaint about today's app: it "feels bad" and is annoying. Less talking, fewer pop-ups, more glanceable status.
- **Show the work.** Like Claude's checklist: you always see what she and each Dot did and are doing right now.
- **Native Mac.** Looks like it belongs on macOS: system font, Apple-style sidebar and forms, light and dark mode.

### Hard design rules

1. Mac only (macOS 14.2 and later). Design at 1x in points; screens are 2x Retina.
2. Follow Apple's macOS Human Interface Guidelines and use SF Symbols for UI icons.
3. Every Home screen works in light and dark. The notch, the Dots dock, the cursor and on-screen cards are always dark.
4. Nothing on screen steals focus from the app the user is working in. Floating things never cover what she's clicking.
5. Every surface must work on Macs with a notch and without one (then the notch becomes a pill at the top centre), and on any of several displays.
6. Every clickable thing shows a pointer cursor and a hover state.
7. Text contrast at least 4.5:1, touch/click targets at least 28 pt on Mac (44 pt for anything on the floating surfaces).

## 2. App map

Five surfaces. Four sit at the screen's edges and stay small: the notch, the menu bar panel, the Dots dock and the on-screen layer. The fifth, the Home window, is a normal Mac window for anything that needs room. This is the proposed new map. It cuts today's 15 Home pages to 8: Smart Home, Code, Pictures, Meetings, Phone, Profile/levels, Brain and Smart Replays move out of the sidebar into Settings or go away for launch (Wasee to confirm each).

## 3. The floating surfaces

### Notch island

One black shape that grows out of the hardware notch, like the iPhone's Dynamic Island. It has three sizes: **closed** (hugs the notch), **wings** (small extensions left and right of the notch), and **card** (drops down below the notch). Spring animation between sizes. On a Mac without a notch it is a black pill at the top centre.

| State | Size | What shows | Actions |
| --- | --- | --- | --- |
| Idle | Closed | Nothing, or a tiny dot if something is unread | Hover = peek |
| Hover peek | Card | Last answer, newest files from Dots as thumbnails | Click a file, drag it out |
| Listening | Wings | Dottie's eyes (left), live waveform (right) | Release shortcut to send, Esc to cancel |
| Thinking | Wings | Eyes, three thinking dots | Esc to stop |
| Speaking / answer | Card | Answer text (can hold math, colours, bold), live caption while Kokoro talks | Copy, follow up, mute voice, dismiss; auto-hides after a few seconds |
| Type to ask | Card | Text field (option+space opens it from any app) | Return to send, Esc to close |
| Screen job running | Card | Goal, current step, round 3 of 10 for repeated jobs, small progress bar | Stop, add a hint ("use the search bar") |
| Screen job asks a question | Card | Her question, answer field or buttons | Answer by voice or typing |
| Screen job done / stopped | Card | Result line, or why she stopped and how far she got | Retry, open details |
| Approval needed | Card | What she or a Dot wants to do ("click Send in Mail") | Allow, Always allow, Not now |
| Watch me | Wings | Red recording dot, time left (max 15 min) | Done, cancel |
| Learning | Card | "Learning how you did it…" then "Learned 2 tasks in OpenEMR" | Open what she learned |
| Permission missing | Card | Which permission, one line why | Open System Settings |
| Limit reached | Card | "You've used today's screen jobs" + reset time | Upgrade |
| Level up / fun | Card | Short celebration (keep or cut: Wasee) | Dismiss |

### Menu bar panel

Clicking Dottie's menu bar icon (cursor + dot, template image) opens a small dark rounded panel under it. It doesn't steal focus and closes on an outside click. Contents: Dottie's status (ready, listening, offline), the talk shortcut hint, voice on/off and voice picker, how many Dots are working, "Open Home", permissions warning if any, Quit.

### On-screen layer

A transparent, click-through layer over all apps and all displays.

- **Blue cursor**: Dottie's own pointer. Flies on a curved arc to a target and points at it with a short label. Can turn into a pet shape (cat, any emoji) as a fun unlock.
- **Pointing label**: small dark bubble next to the cursor with the thing's name.
- **Drawings** (Wasee's focus area): Dottie draws explanations over the screen or on a board beside it, step by step, like a tutor. Style direction (Cognito, YouTube): white board, grey pens, colour only for meaning (a word and the diagram part it names share a colour), new items in an accent colour that fade to grey, old work faded not erased, one clean rounded all-caps font that wipes in left to right, timed to her voice. Elements: lines, arrows, curves, circles, angles, braces, measurements, axes and real plots, handwritten-looking math, sketches ("draw a plant cell"), highlights and red marks on screen text.
- **Notes board**: a separate notebook window beside the screen that scrolls both ways: headings, paragraphs, lists, equations, dividers, pictures. Saves as notes. Today it's dark; to match the drawing style it should probably go white (Wasee decides).
- **Watch me frame**: a thin coloured border around the screen while she's watching, so the user always knows.

## 4. Home window, page by page

A standard Mac window: translucent sidebar on the left, page on the right, title bar with traffic lights. Resizable; design at 1100 × 720 pt and check at 900 × 600 (minimum). The sidebar has Dottie's eyes and name at the top, the pages, and the plan badge (Free / Premium) plus usage meter at the bottom.

### Conversation

- **Purpose:** everything you said to Dottie and what she answered, voice and typed.
- **Shows:** message list (you on the right, Dottie on the left), small tags on her messages for what she did ("opened Notes", "screen job: 12 steps", "started Dot Kiki-7"), pictures you added, links to drawings and notes.
- **Actions:** type box with send and a mic button, add a picture (with a name), delete a message (hover trash, right-click menu), clear history.
- **Empty:** Dottie's eyes and 3 tap-to-try asks.

### Dots

See section 5 for the dock. In Home:

- **List** (left column): every Dot with its logo, name, status light (working, needs you, done, idle), last line. Filters: All, Working, Needs me, Done. A "New Dot" button.
- **Dot page** (right): header with big logo, name, what it's for, its skills; tabs **Activity** (the same checklist as the dock card, full history of runs), **Chat** (talk to this Dot, see tool activity), **Files** (what it made, Quick Look thumbnails), **Routines** (repeats like "every hour check X": pause, run now, delete), **Settings** (name, logo shape and colour, skills on/off, allowed to use the computer: Ask / Always / Never, folders it may read).
- **New Dot:** name, one-line job, pick logo (shape + colour, or random), pick skills from installed ones.
- **Free users:** Dots are Premium only (Wasee said so on 29 Nov). Free users see this page with a locked state and an upgrade button. (Wasee: confirm Dots are still Premium-only now that they're a core feature.)

### Skills marketplace

See section 6.

### Apps she knows

- **Purpose:** what Dottie has learned about each app and website, so users trust her and can correct her.
- **List:** each app or site with its icon, how many tasks she knows, last used.
- **App page:** a short "how this app works" card she wrote; named tasks ("Add a patient", "Export as PDF") each with steps, times done, success rate, problems and fixes; keyboard shortcuts she knows for that app; your notes and a box to teach her by typing; buttons **Watch me teach a task**, **Forget this app** (with confirm).
- **Empty:** "Show me how you do something and I'll remember it" + Watch me button.

### Notes and drawings

Every notes board page and saved drawing as cards with a preview, newest first. Open, rename, export, delete.

### Connections

Apps Dottie and the Dots can use: sign-in connectors (Notion, GitHub, Google…), Claude account for Dots, phone (Telegram pairing with QR code), smart home if kept. Each row: logo, name, connected or not, Connect / Disconnect. (This may merge into the Skills marketplace; see section 6.)

### Usage and plan

Today's and this month's use against the plan's caps (voice asks, screen jobs, Dot tasks), a simple bar per cap, the plan card with Upgrade, billing history once payments exist.

### Settings

Grouped native forms: **General** (open at login, show Dottie's cursor, notch on/off), **Voice** (5 Kokoro voices with preview: Jarvis, Butler, Heart, Bella, Emma; how much she talks; personality), **Shortcuts** (talk, dictation, type-to-ask, fix text), **Permissions** (each of the 12 with status and a fix button, "Allow everything"), **Privacy and memory** (remember what's on screen, keep typed text out of watch me, forget everything), **Working on its own** (away mode, phone questions), **Updates**, **Check everything** (self-test), **About**.

### Hidden: Admin

Owner-only tab unlocked by a secret phrase. No design needed beyond plain forms.

## 5. Dots: the dock, the card and the logos

Dots are Dottie's helpers that work in the background (research, files, data entry, repeating jobs). Wasee wants to **see them working at all times** without opening anything.

### The dock (right edge)

- A vertical, dark, rounded strip pinned to the **right edge of the main display**, vertically centred. Each running Dot is one **square tile (40 × 40 pt, 10 pt corners) showing its logo**.
- **Minimized by default:** tiles only, no text. It never takes focus and never covers the app the user is clicking in (Dottie's own clicks avoid it).
- **Tuck away:** drag it into the edge or press a shortcut and it becomes a thin tab (6 pt) with a count; hover the tab to slide it back out.
- **Order:** Dots that need you first, then working, then done-but-unseen. Idle Dots are not shown (they live in Home).
- **Overflow:** as many tiles as fit the screen height (about 12 to 14 on a laptop); the last tile becomes **+N**, which opens a scrollable grid of all running Dots. The limit is 1,000 Dots at once (see logos below), so the +N grid needs search and filters (Needs me, Working, Done).
- **Tile states:** working = a thin animated ring around the tile showing progress; needs you = orange badge, gentle pulse once; done = green check badge until opened; failed = red badge; paused = logo greyed.
- **Hover a tile:** a tooltip with the Dot's name and its current step.
- Drag a tile to reorder, right-click for Pause, Stop, Open in Home.

### The card (click a tile)

A dark card slides out to the left of the dock, next to the tile (about 320 pt wide, grows to fit, max 70% of screen height then scrolls). Same look as the notch cards.

1. **Header:** logo, Dot name, status ("working, step 4 of 7"), elapsed time.
2. **Now:** one line of what it is doing this second.
3. **So far:** a 1 to 3 line summary of what it has done.
4. **Checklist:** the Claude-style list. ✓ done, ✱ in progress (bold, with a spinner), ○ not started. Done steps can expand to show detail (files made, links).
5. **Waiting on you:** if it needs an answer or approval, a highlighted block with the question and buttons (Allow / Always / Not now, or a reply box).
6. **Results:** file thumbnails it made, drag out or click to open.
7. **Actions:** Open in Home, Message, Pause, Stop.

Click outside or the tile again to close. Several cards can't be open at once (one at a time).

### The logo system: 20 shapes × 50 colours = 1,000 Dots

I read "bibi and kiki" as the **bouba/kiki** idea: round, soft shapes feel "bouba", sharp, spiky shapes feel "kiki" (Wasee, correct me if you meant something else). Every Dot gets one shape and one colour. 20 × 50 = **1,000 unique logos, which is also the limit of Dots running at once**, so no two running Dots ever look the same.

**Shapes: 10 bouba + 10 kiki** (designer draws all 20 as solid vector glyphs on a 32 pt grid, optically equal in size):

| # | Bouba (round) | # | Kiki (sharp) |
| --- | --- | --- | --- |
| B1 | Circle | K1 | 5-point star |
| B2 | Pebble (soft oval) | K2 | Burst (12 spikes) |
| B3 | Cloud | K3 | Lightning bolt |
| B4 | Bean | K4 | Shard (broken glass) |
| B5 | Round-petal flower | K5 | Spiky ball |
| B6 | Drop | K6 | Crown |
| B7 | Squircle | K7 | Triangle |
| B8 | Peanut (two joined blobs) | K8 | Zigzag |
| B9 | Puddle | K9 | Asterisk |
| B10 | Heart-ish blob | K10 | Crystal (diamond) |

Optional: give each glyph two small eyes like Dottie's so every Dot looks like her family (Wasee decides). Shapes must be told apart at 24 pt and in greyscale.

**Colours: 10 families × 5 tones = 50.** Made in OKLCH so each tone has the same brightness across families. Each Dot's name is its shape + number + colour, like "Kiki-07 Coral 3" (users can rename).

| Family | 1 (light) | 2 | 3 | 4 | 5 (deep) |
| --- | --- | --- | --- | --- | --- |
| Coral | #FFC4BD | #FF9B93 | #F97770 | #E15955 | #C04442 |
| Amber | #FACF9E | #F3AE58 | #E38F00 | #CB7400 | #AE5E00 |
| Lemon | #E3D99C | #D1BF53 | #BDA500 | #A58C00 | #8B7400 |
| Lime | #C6E3AB | #A2CE72 | #83B83F | #699F08 | #548500 |
| Mint | #A9E8C6 | #68D7A1 | #12C281 | #00AA67 | #008F52 |
| Teal | #98E9E3 | #2FD8D0 | #00C3BB | #00AAA3 | #009089 |
| Sky | #A0E2FF | #53CDFF | #00B5F5 | #009BDE | #0082BF |
| Indigo | #C3D6FF | #9DB9FF | #7E9DFF | #6582F2 | #516BD1 |
| Violet | #E4CBFF | #D1A8FF | #BC88F4 | #A56CDE | #8B57BE |
| Pink | #FFC2DF | #FC9AC9 | #ED76B3 | #D4599B | #B54481 |

Rules: the glyph sits on the dark tile, so all 50 must read on #1E1E1E (they do; the deep tones are the weakest, check them). When choosing a new Dot's logo, Dottie picks the shape and colour family least used among running Dots, so neighbours in the dock look different. Deliver each shape as SVG; colour is applied in code.

## 6. Skills marketplace

The Skills tab becomes a **marketplace**, like Claude's directory of connectors: browse, search, read a detail page, add with one click, turn on per Dot. A skill is a how-to package that teaches Dottie and the Dots a kind of job ("Make a slide deck", "File expenses in Xero", "Clean up Downloads").

**Proposal:** put connectors (Notion, GitHub, Google Drive…) and command-line tools in the same marketplace with a type filter, so there is one place to "add abilities". Then the separate Connections page can go. (Wasee decides.)

### Browse page

- **Top:** search field, then type chips: All, Skills, Connectors, Tools. Then category chips: Work & office, Data entry, Writing, Research, Files, Coding, Design, Study, Fun.
- **Featured row:** 3 large cards picked by Dottie.
- **Grid of cards:** 3 columns at 1100 pt (2 at 900). Card = 40 pt icon, name, maker ("by Dottie", "by you", "community"), one-line description, a small badge (Premium, New, Learned by watching), button **Add** or **Added ✓**.
- **Left or top tabs:** Discover, Installed, Made by me.
- Sort: Popular, New, A–Z.

### Detail page (or large sheet)

Icon, name, maker, short description, "What it can do" list, example asks ("Make a pitch deck from my notes"), what it needs (a connection, a permission, Premium), which Dots use it with a toggle for each, version and last updated, **Add / Remove**, and for connectors **Connect** (opens the service's sign-in in the browser).

### Installed

List of added skills: on/off for Dottie, a row of Dot logos showing which Dots have it (click to toggle), update available, remove.

### Made by me

Skills the user or their Dots created, and **how-tos Dottie learned by watching** (they become skills automatically). Buttons: **New skill** (name, what it's for, steps in plain words, or "let Dottie write it"), **Add a skill folder**, edit, share (later).

### States

Empty search ("No skills match. Ask Dottie to make one?"), loading cards (grey placeholders), offline (installed skills only), Premium lock on a card, install failed with retry.

Note: today skills are local files only. A real marketplace needs a catalog server (who publishes skills, review, ratings). Not built; design it anyway, starting with Dottie-made and user-made skills.

## 7. Key flows, step by step

Design each as a sequence of frames.

### A. First run (about 2 minutes)

1. Open Dottie from the DMG. A welcome screen in Home: Dottie's eyes appear in the notch and blink; one line on what she is.
2. "Let me see and help": one screen listing the 5 must-have permissions (Accessibility, Screen Recording, Microphone, Speech Recognition, Input Monitoring) with a reason each and a single **Allow** button that walks through them. Each row turns green as it's granted. macOS may ask to quit and reopen after Screen Recording: design that moment ("Dottie will reopen").
3. Pick a voice (5 cards with play buttons) and how much she talks.
4. "Hold ctrl + option and say hi." Notch shows listening, she answers.
5. Demo: her blue cursor flies to something on screen and names it.
6. Done: Home → Conversation with tap-to-try asks. If signed-in accounts come later, a sign-in step goes before step 2.

### B. Ask by voice or text

Hold shortcut → notch wings (listening) → release → thinking → answer card + Kokoro speaks (or text only) → card hides. If she did something (opened an app), the card says so in one line.

### C. Do a job on screen

"Add these 3 patients in OpenEMR" → notch card "Working: round 1 of 3" with the current step → blue cursor moves and clicks in the app → user can type a hint or Stop → if stuck, she asks a question in the card → done card with result and time taken. Risky clicks (send, pay, delete) always stop for Allow.

### D. Teach by showing

"Watch me" (voice or button) → screen frame + wings with a timer → user does the task, can type "NOTE: …" to narrate → "Done" → "Learning…" card → "Learned 'Add a patient' in OpenEMR" with Open → Apps she knows page with the new task.

### E. Start a Dot and watch it

Ask Dottie ("have a Dot file this month's invoices") or New Dot in Home → a new tile pops into the dock with its logo (small arrival animation) → ring shows progress → orange badge if it needs approval; click → card with question → Allow → continues → green check when done; notification if the user is away → click tile → card with summary, checklist and files.

### F. Add a skill

Home → Skills → search "slides" → card → detail → Add → choose which Dots get it → Added ✓. For a connector: Connect → browser sign-in → back in Dottie with "Connected".

### G. Draw and explain

"Explain this graph" (or circle part of the screen while holding the shortcut) → Dottie draws step by step on screen or opens the board beside it, voice in sync → "Save to notes" → appears in Notes and drawings.

### H. Hit a limit and upgrade

Limit card in the notch → Upgrade → plan page in Home (Free vs Premium side by side) → checkout in the browser (provider not chosen) → back in Dottie with Premium badge. Price is a placeholder: \[PRICE\].

## 8. States every screen needs

Design each of these once as a pattern, then apply it everywhere.

| State | When | Pattern |
| --- | --- | --- |
| Empty | New user, nothing yet | Dottie's eyes, one sentence, one main button, optional 3 examples |
| Loading | Waiting on a model or the network | Thinking dots in the notch; grey placeholder rows/cards in Home; spinner only on the ✱ checklist step |
| Long-running | Screen jobs, Dots (minutes) | Progress ring or "step 4 of 7", elapsed time, always a Stop |
| Needs you | Question or approval | Orange accent, the question, buttons; on the dock a badge; a Mac notification if the user is in another app |
| Error | Network down, model failed, a job stopped | Plain words of what happened and what got done, Retry; never a code |
| Offline | No internet | Small banner: "Offline. I can still open apps and control music." |
| Permission missing | A macOS permission is off | Row with the permission, one-line reason, Open System Settings; blocking screen if Accessibility or Screen Recording is off |
| Limit reached | Free plan cap hit | Card with what ran out, when it resets, Upgrade |
| Locked (Premium) | Free user taps a Premium feature (Dots, some skills) | Feature preview faded behind a lock card with Upgrade |
| Screen locked | Mac locks during a job | "Waiting for you to unlock" on the job card |
| Risky action | Buy, send, post, delete | Confirm card naming the exact button and app; Allow / Deny |
| Private field | Password, card number | "You type this part" prompt; Dottie never types it |
| Destructive confirm | Forget an app, delete a Dot, clear history | Native Mac alert with a red button |
| Update required | After public launch, old version | Full blocking screen with Update Dottie |

### Permissions: when each is asked

- At first run: Accessibility, Screen Recording, Microphone, Speech Recognition, Input Monitoring.
- The first time they're needed, with a pre-prompt card before macOS's dialog: Notifications (first Dot), Automation (first browser or Finder action), Calendars, Reminders, Contacts (first ask about them).
- If denied: the feature shows its permission-missing row; Dottie says once, in one line, what she can't do. Never nag again unless the user tries it.

## 9. Components, tokens, type, icons and motion

### Components to build once

| Component | Variants |
| --- | --- |
| Notch island | closed, wings (listening, thinking, recording), card (answer, job, question, approval, permission, limit) |
| Dot tile | 6 states × any logo; 40 pt and 24 pt (small lists) |
| Dot logo | 20 shapes × 50 colours; sizes 16, 24, 40, 64 pt |
| Dot card | working, needs you, done, failed |
| Checklist row | done ✓, in progress ✱, not started ○, expandable detail |
| Approval card | Allow / Always allow / Not now |
| Skill card | default, hover, added, Premium-locked, featured (large) |
| Sidebar item | default, hover, selected, with badge count |
| Message bubble | user, Dottie, Dottie with action tag, with picture |
| Buttons | primary (accent), secondary, destructive, plain, icon-only; all with hover and pressed |
| Form rows | toggle, picker, text field, shortcut recorder, slider (native Mac grouped style) |
| Permission row | granted, missing, not asked |
| Banner | offline, error, info |
| Plan badge + usage meter | Free, Premium, near limit, at limit |
| Pointing bubble | dark label next to the blue cursor |

### Colour tokens (already in code; keep the names)

| Token | Light | Dark |
| --- | --- | --- |
| background | #FFFFFF | #1E1E1E |
| surface1 / 2 / 3 / 4 | #F5F5F7 / #EDEDF0 / #E3E3E8 / #D8D8DE | #262628 / #2F2F32 / #39393C / #434347 |
| borderSubtle / borderStrong | #E0E0E5 / #C7C7CC | #3A3A3D / #505055 |
| textPrimary / Secondary / Tertiary | #1D1D1F / #48484D / #6E6E73 | #F5F5F7 / #C7C7CC / #98989D |
| accent / accentHover | #0066CC / #0058B0 | #0A6CDB / #095FC2 |
| destructive / success / warning / info | #D70015 / #248A3D / #C26A00 / #0071A4 | #FF453A / #30D158 / #FF9F0A / #64D2FF |
| cursor blue | #3380FF | same |
| brand gradient (logo, celebrations) | #8F46EB → #E84D9E → #FF8C33 | same |

The app icon is gold-violet; the accent is blue. The revamp is a good moment to decide whether the accent should move toward the brand gold-violet (Wasee decides).

### Type

SF Pro (system font) everywhere in the UI. Sizes: 11 caption, 13 body, 15 emphasised, 17 headline, 22 to 28 page titles. Drawings use one clean rounded all-caps font (designer to pick; must be licensed for apps). Math in drawings and the notes board uses real symbols (x², √, θ).

### Spacing and shape

8 pt grid (4 for tight spots). Corner radii 6, 8, 10, 12 pt; cards 12, tiles 10, the dock strip 14. Floating surfaces get a soft shadow; Home stays flat like native Mac.

### Icons

SF Symbols for all UI icons (sidebar, buttons). Custom art only for: app icon, menu bar icon (template, 18 pt), Dottie's eyes, the 20 Dot shapes, skill icons that aren't a company's logo, empty-state art.

### Motion

- Notch: spring between closed, wings and card (about 0.35 s, slight bounce).
- Blue cursor: curved arc flight, 0.3 s before a click.
- Dock: new tile pops in (scale 0.6 → 1 with a little bounce), done tiles do one small hop; card slides out 0.2 s.
- Drawing: strokes draw at about 330 px/s, text wipes left to right, equations grow a piece every 1.5 to 3 s, timed to speech.
- Respect Reduce Motion: replace flights and bounces with fades.

## 10. Deliverables, file setup and order of work

### File structure (Figma or any canvas tool)

1. **Foundations:** colour styles named as the tokens above (light + dark modes), type styles, spacing, radii, shadows.
2. **Dot logos:** the 20 shapes, the 50-colour table, a sheet of sample combos at 16 / 24 / 40 / 64 pt.
3. **Components:** every component in section 9 with its variants.
4. **Notch:** every state from section 3 on a 14" notch, 16" notch and the no-notch pill.
5. **Dots dock and card:** dock with 1, 5, 14 and +N tiles; tucked tab; every tile state; card in every state.
6. **Home:** each page from section 4, light and dark, at 1100 × 720.
7. **Skills marketplace:** browse, detail, installed, made by me, states.
8. **Drawings and notes board:** a full worked example (say, explaining a graph) frame by frame.
9. **Flows:** A to H from section 7 as clickable prototypes.
10. **States:** the patterns from section 8.
11. **Archive:** anything cut.

### Assets to hand over

| Asset | Format |
| --- | --- |
| UI icons | SF Symbol names; custom ones as SF Symbol templates (SVG) |
| Dot shapes, illustrations | SVG (single colour, colour applied in code) |
| App icon | 1024 px PNG master + vector source (the current vector source is lost; please keep one) |
| Menu bar icon | Template SVG or PDF, 18 pt |
| Website images | PNG or WebP |
| Animations | Timing and easing written next to frames (built in code, no video files) |

### Order of work (suggested)

1. Foundations + Dot logos (the logos are new and set the tone).
2. Dots dock and card (Wasee's top ask).
3. Notch states.
4. Skills marketplace.
5. Home pages.
6. Drawings and notes board.
7. First run, states, prototypes.

Review low-fidelity first, then polish each piece after Wasee approves it.

### Still open for Wasee

- [ ] "Bibi and kiki": is bouba/kiki (round vs spiky) what you meant?
- [ ] Should Dot logos have Dottie-style eyes?
- [ ] Are Dots still Premium-only, or do free users get one or two?
- [ ] Merge connectors and tools into the Skills marketplace?
- [ ] How much Kokoro talks by default.
- [ ] Keep levels, cursor pets and celebrations?
- [ ] Which pages to cut: Smart Home, Code, Pictures, Meetings, Phone, Brain, Smart Replays.
- [ ] Accent colour: stay blue or move to the brand gold-violet?
- [ ] Notes board white (like the drawings) or dark?
