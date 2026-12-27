# Dottie

Dottie works in the apps and websites that have no API, and learns them by watching you. Hold **ctrl + option** (or a shortcut you pick in Settings) and talk: she does the job on your screen, shows you where to click, or answers out loud. While you hold it, circle something with the cursor and Dottie knows that's what you mean.

No Gemini model anywhere: Groq chats, Claude does requests, Jev and Claude do the screen, GLM runs the background Dots, Kokoro speaks on the Mac and Needle handles everyday Mac actions on the Mac.

| | Dottie |
|---|---|
| Voice companion | Apple Speech in, Groq and Claude thinking, Kokoro voice out |
| Pointing | `[POINT:x,y]` tags, checked by Jev |
| Keys needed | Anthropic, Z.ai, Jev (and a free Groq key), all on the Worker |

See [ROADMAP.md](ROADMAP.md) for which features are done and what's next.

## Install

**[Download Dottie.dmg](https://github.com/IamWasee/dottie-releases/releases/latest/download/Dottie.dmg)**. [INSTALL.md](INSTALL.md) walks through installing it on any Mac, and the one-time setup that makes GitHub build the app and its server for you (no Mac tools needed).

## Build from source

You need a Mac with macOS 14.2+, Xcode 16+, Node 18+, a free [Cloudflare](https://cloudflare.com) account, and the model keys above.

### 1. Deploy the Worker

The Worker holds the model keys so they never ship inside the app.

```bash
cd worker
npm install
npx wrangler secret put ANTHROPIC_API_KEY
npx wrangler secret put ZAI_API_KEY
npx wrangler secret put JEV_API_KEY
npx wrangler secret put GROQ_API_KEY
npx wrangler secret put APP_SHARED_SECRET   # optional: any random string
npx wrangler deploy
```

Wrangler prints a URL like `https://dottie.yourname.workers.dev`. (The Release workflow does all of this for you; see [INSTALL.md](INSTALL.md).) Model names live in `worker/wrangler.toml` under `[vars]`, so you can switch models without rebuilding the app.

For local Worker development, put the same values in `worker/.dev.vars` and run `npx wrangler dev`.

### 2. Point the app at your Worker

Open `leanring-buddy/Info.plist` and set the keys below (or leave the URL empty and paste it into Home → Settings → Connection after launching):

| Key | Value |
|---|---|
| `ClickyWorkerBaseURL` | your Worker URL |
| `ClickyAppSharedSecret` | the same string as `APP_SHARED_SECRET`, or leave empty |
| `OnboardingVideoURL` | optional intro video; empty skips it |
| `PostHogAPIKey` | optional, your own PostHog key; empty disables analytics |
| `GeminiCLIPath` | optional, where `gemini` is installed if the app can't find it |
| `GeminiAgentModel` | optional, the model background Dots use (default `gemini-3.8-flash`) |
| `CuaDriverPath` | optional, where `cua-driver` is installed if the app can't find it |

### Background Dots (optional)

Dots are helpers that work on their own in a folder on your Mac and report back in the notch. They run on Google's open-source [Gemini CLI](https://github.com/google-gemini/gemini-cli). Nothing to install: on first launch Dottie downloads pinned copies of Node.js and Gemini CLI (about 70 MB, checked against hashes in `DotsRuntimeInstaller.swift`) into `~/Library/Application Support/Dottie/Runtime`. A Gemini CLI you installed yourself works too. The app points Gemini CLI at your Worker, which answers its model calls with GLM, so no Gemini key is needed. Create Dots in Home → Dots, or just ask Dottie out loud to hand a task off.

Dots click and type in your apps through the open-source [cua-driver](https://github.com/trycua/cua/tree/main/libs/cua-driver), which the build puts inside Dottie.app for you (a build phase downloads a pinned release once, checks its checksum and caches it). It runs under Dottie's own Accessibility and Screen Recording permissions, so there's nothing extra to install or allow. If the build was offline, Settings says the driver is missing; rebuild online, or install it yourself with `/bin/bash -c "$(curl -fsSL https://cua.ai/driver/install.sh)"`.

Everyday asks worded loosely ("pop Safari open", "kill Zoom", "stop the song", "remind me tomorrow at 7 pm to call mom") are understood on your Mac by [Cactus Needle](https://github.com/cactus-compute/needle), a 35 MB model that answers in about a tenth of a second with no internet. The build puts it inside Dottie.app the same way (pinned, checksum-checked, cached); without it, Dottie works as before. Turn it off in Settings → Instant commands.

Dots can always look at your apps, but they ask before they click or type, or have Dottie do something on your screen: an Allow / Always / Not now card appears in the notch. You can let them act without asking in Settings. Your Documents, Desktop and Downloads are open to a Dot only in a turn you allowed, unless you open them for good in Settings.

To have a Dot repeat a task, just say how often ("check my repos for new issues every morning"). It does the task once and sets up a routine; each later run's answer lands in its chat and the notch. Routines run while your Mac is awake and Dottie is open, and you can run, pause or delete them from the Dot's chat.

The notch keeps you posted: a blue light pulses beside it while a Dot works, and a number shows how many have something new. Hover the notch to see each Dot's latest line, and click one to open its chat. The newest files your Dots made show there too: click one to open it, or drag it straight into another app. When you're in another app, a Mac notification also brings each reply (macOS asks once to allow them), and a Dot asking to use your Mac can be answered from the notification. Turn them off in Home → Settings.

Skills are saved instructions a Dot follows when a task calls for them, like your report format or the steps of a chore. Make them in Home → Skills, add a skill folder you downloaded, or tell a Dot "remember how to do this" and it saves one itself. Turn skills on per Dot from the ✨ menu in its chat.

### 3. Build and run

```bash
open leanring-buddy.xcodeproj
```

1. Select the `leanring-buddy` scheme (the typo is kept on purpose).
2. Under Signing & Capabilities, pick your own team. Change the bundle identifier if you like.
3. Press **Cmd + R**.

Dottie opens with a short first run that asks for the permissions she needs (Microphone, Speech Recognition, Accessibility and Screen Recording). After that she lives in the menu bar, the notch and the Dock.

Don't build with `xcodebuild` from a terminal; it resets the macOS privacy permissions every time.

## Dictation

Hold **right Option**, talk, and let go: Dottie types the words wherever your cursor is, in any app. If there's nowhere to type, the text goes to your clipboard. Add names and jargon you want spelled your way in Home → Settings.

Both shortcuts can be changed in Home → Settings → Shortcuts: click one and press the new keys. A shortcut is either modifier keys held on their own (right option, fn, ctrl + option) or modifiers with a key (cmd + shift + space). With Accessibility granted, a key shortcut's key is kept from typing into the app in front.

## How it works

Hold the hotkey and Apple Speech turns your voice into words on the Mac. Everyday Mac actions ("open Notes") are done right there with no AI service. Small talk goes to Groq; anything to be done goes to Claude, which has Dottie's tools and gets a picture of the screen only when the ask is about it. Kokoro speaks the answer on the Mac.

A job on the screen starts with what Dottie already knows about that app: a saved task is done again step by step with no model call per step. Otherwise Jev picks one move at a time from what's on screen, and Claude helps when it's stuck. Before paying or deleting she asks and waits for your yes. Before sending something you asked her to send, she counts down in the notch so you can cancel. When you're away she asks your phone instead.

Longer jobs go to background Dots. Each one has its own folder (`~/Library/Application Support/Dottie/Dots/<name>/`) with an `AGENTS.md` it reads and keeps notes in, and an `output/` folder for what it makes. Each turn runs Gemini CLI there with shell, file and web tools, and Home shows what it did.

The full technical breakdown is in [AGENTS.md](AGENTS.md).

## Third-party software

Bundles [cua-driver](https://github.com/trycua/cua) by Cua, MIT licensed; its license and third-party notices are copied into the app's Resources. Bundles [Needle and Whistle](https://github.com/cactus-compute/needle) by Cactus Compute, Apache-2.0 licensed, which run on your Mac with their telemetry turned off; the license is copied into the app's Resources/Needle.
