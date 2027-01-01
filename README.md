# Skylight

Talk to your Mac and it does the work. Skylight lives in the notch, sees the screen, and clicks and types for you. The model runs on your Mac. Screenshots and speech never leave it.

![Skylight in the notch, moving a meeting in a calendar after being asked to read an email and make the change](docs/skylight.jpg)

**Tip:** on a newer Mac, turn on Low Power Mode to avoid the extra heat and fan noise.

## Install

1. [Download Skylight](https://github.com/kidGodzilla/skylight/releases/latest/download/Skylight.dmg), open it and drag Skylight into Applications.
2. Open it. Setup asks for three permissions, gets the model, tests your mic and opens a demo.

You need Apple silicon, macOS 26.2 or later and at least 24 GB of memory. 32 GB or more is recommended; 24 GB is untested.

| Memory | Model | Download |
|---|---|---|
| 32 GB or more | Qwen4 35B, 4 bit | 61 GB |
| 24 GB | Qwen4 35B, 2.25 bit | 54 GB |

If you use [sushi](https://github.com/beamivalice/sushi), Skylight shares its model folder and any server already running, so nothing downloads twice. The scores below are for the 4 bit model.

## Use

- Talk. Or type: on the desktop just start typing, anywhere else press Caps Lock twice or hover over the notch. The notch's menu turns desktop typing off.
- Say "stop listening" to send it to sleep and "Hey Skylight" to wake it. The mic stays on while it sleeps. ⌥S does both.
- Say "turn off the microphone" for silence. Only the notch, its menu or those keys turn it back on.
- Right-click the notch for the mic, history, demo, settings and quit.
- Switch on Claude or Codex in settings, then say “Ask Claude how …”. The answer shows in Skylight. This sends your question, and selected text if you mention it, to them through the `claude` or `codex` command you already have. Off until you switch it on.
- Move the mouse to take over. Press Esc twice to stop.
- Turn **Local AI** off in settings to free its memory. Simple commands like "open Safari" still work.

### With your eyes and head

Experimental, and all off until you switch them on under **Look** in settings. They use the camera. Pictures are read on your Mac and never saved.

- **Scroll:** look near the bottom of a page to move it down, or at the very top to move it up. The first time, it asks you to look at five spots, about 17 seconds. Moved your seat? Click **Calibrate** or say "calibrate".
- **Drift** moves slowly while you look. **Grab** holds still, then moves the page once. Each has sliders. Your trackpad always wins.
- **Eye contact** helps it tell whether you're talking to it.
- **Nods:** nod or shake your head to answer yes or no, with the camera or AirPods. Sending, paying and deleting still need you to say or type yes.

It uses your calendar, reminders, contacts, files and Shortcuts directly, and asks macOS for access the first time. Everything else it does by clicking.

It always asks before paying. It asks before sending or deleting anything you didn't ask it to.

Say "remember that…" to teach it something. What it remembers and did is kept in `~/Library/Application Support/Skylight/Memory.json` on your Mac. See or clear it under History and Memory.

Ask "where do I change this?" or "circle the total" and it draws on your screen. Esc clears it.

To run a task on a schedule, add **Ask Skylight** to an automation in Apple's Shortcuts app.

## Build

```sh
brew install beamivalice/tap/sushi
open Skylite.xcodeproj
```

Choose your own team under Signing & Capabilities, then run. Without a team, build `build/Skylight.dmg` with:

```sh
package/release.sh
```

Other Macs block that build until you allow it in System Settings, Privacy & Security. For one that opens normally, use a paid Apple developer account. If it is signed in to Xcode:

```sh
XCODE_TEAM=TEAMID package/release.sh
```

Or with your own Developer ID certificate:

```sh
SIGN="Developer ID Application: Name (TEAM)" NOTARY=profile package/release.sh
```

## Test

The agent can run on a simulated Mac, with no mic, permissions or real clicks:

```sh
Skylight.app/Contents/MacOS/Skylight --practice            # 71 tasks
Skylight.app/Contents/MacOS/Skylight --practice hard       # 18 longer tasks: whole lists, conditions, several people
Skylight.app/Contents/MacOS/Skylight --practice windows    # 19 spoken tasks on real windows, off screen. The Mac must be unlocked
Skylight.app/Contents/MacOS/Skylight --practice away       # 19 harmless tasks in your real apps, while you are away
Skylight.app/Contents/MacOS/Skylight --practice hearing    # Is this speech for me?
Skylight.app/Contents/MacOS/Skylight --practice demo       # Needs demo/serve.sh running
Skylight.app/Contents/MacOS/Skylight --practice rules      # When it must ask, wake and sleep. Needs no model
```

These need a sushi server running, or `--own-engine`. Latest, on 0.1.14: 72 of 73 typed, 73 of 73 as if spoken (`--spoken`), hard 17 of 18, long 5 of 5, plain talk (`talk`) 24 of 24, misheard words (`heard`) 17 of 18. On 0.1.13: windows 19 of 19 just before its last change. On 0.1.7: hearing 48 of 50. On 0.1.1: away 19 of 19, demo 6 of 6.

[SkyBench](https://github.com/0xtigerclaw/skybench), web forms filled in from a CV or messages: 9 of 9 on forms it had not seen, one try each, about 20 seconds a form. The version before scored 0 of 7, and its misses guided the fixes. Run in a hidden web window with `--practice bench`, not in Safari, with menus chosen by the page, so it is not an official result.

## Includes

[sushi](https://github.com/beamivalice/sushi) (MIT, Apache 2.0 and BSD, notices inside the app) and [FluidAudio](https://github.com/FluidInference/FluidAudio). Models download from Hugging Face under their own licences.

## License

[MIT](LICENSE)
