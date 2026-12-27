# Roadmap

What Dottie is for: working in apps and websites that have no API, and learning an app by watching someone use it. Everything is judged against that. How each part works is in [AGENTS.md](AGENTS.md).

Status key: ✅ written, ⏳ in progress, ⬜ not started. "Written" means the code exists and its tests pass on a Mac runner. Only trying it by hand on a real Mac shows that clicks, sound and drawing are right.

## The core

- ✅ Screen jobs: Jev picks each move, Claude helps when it's stuck, saved tasks are done again without a model call per step
- ✅ One safety check before anything that sends, posts, pays, deletes or quits, in every kind of screen job, and a question on the phone while you're away
- ✅ Learning an app: watching you, teaching by pointing while talking, typed notes, and app memory once you say yes to it
- ✅ Guides: Dottie points and you click, and a running screen job waits meanwhile
- ✅ Forget one app or site everywhere, or everything learned
- ⬜ One store for everything known about an app. Tasks, guides, how-tos, lessons, notes, replays and tips are still separate files

## Around it

- ✅ Voice: Apple Speech in, Groq and Claude, Kokoro out, with typing as an equal way in
- ✅ Dictation into any app, on the Mac
- ✅ Dots: background helpers with their own folders, skills and routines
- ✅ Meeting notes, written down on the Mac with no audio sent
- ✅ Teaching board, notes board and drawing on the screen
- ✅ Sign-in, plans and payments (⏳ still on the test accounts of Clerk and Paddle)

## Hidden for now

Kept in the code and out of the way, because they aren't what Dottie is for: smart home and TV, games and levels, the code editor, gameplay recording and the human auto typer. The owner can show them again in Home → Admin.
