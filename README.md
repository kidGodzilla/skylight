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
| 24 GB | Qwen4 35B, 3 bit | 57 GB |

If you use [sushi](https://github.com/beamivalice/sushi), Skylight shares its model folder and any server already running, so nothing downloads twice. The scores below are for the 4 bit model.

## Use

- Talk. Or hover over the notch and type.
- Right-click the notch for the mic, demo, settings and quit.
- Move the mouse to take over. Press Esc twice to stop.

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
Skylight.app/Contents/MacOS/Skylight --practice            # 27 tasks
Skylight.app/Contents/MacOS/Skylight --practice hearing    # Is this speech for me?
Skylight.app/Contents/MacOS/Skylight --practice demo       # Needs demo/serve.sh running
```

These need a sushi server running, or `--own-engine`. Latest: 26 of 27, 48 of 50, 6 of 6.

## Includes

[sushi](https://github.com/beamivalice/sushi) (MIT, Apache 2.0 and BSD, notices inside the app) and [FluidAudio](https://github.com/FluidInference/FluidAudio). Models download from Hugging Face under their own licences.

## License

[MIT](LICENSE)
