<h1 align="center">Say The Lines</h1>

<p align="center">A teleprompter that follows your voice, then shows you where your good takes are. Free and source available, for macOS.</p>

<p align="center">
  <a href="https://github.com/coreyhaines31/sightline/releases/latest">Download</a> ·
  <a href="https://github.com/coreyhaines31/sightline/issues">Report a bug</a>
</p>

---

![Say The Lines while prompting: a preview of the glass, the script's sections, and the controls](docs/prompting.png)

Most teleprompters scroll at a fixed speed, so you read at the machine's pace. Say The Lines listens and keeps the line you're saying next to your lens. Stop to think and it waits. Flub a line, say "prompter back", and read it again.

When you're done, it lists where the last good read of every line is in your footage, so you can cut past the flubs.

## Install

Requires macOS 14 Sonoma or later.

**Download:** get the DMG from [Releases](https://github.com/coreyhaines31/sightline/releases/latest), open it, and drag **Say The Lines** to Applications. It's signed and notarized by Apple, and it updates itself.

**Or with Homebrew:**

```sh
brew install --cask coreyhaines31/tap/sightline
```

**Or ask your coding agent.** Paste this into Claude Code, Codex, or another coding agent:

```text
Install the macOS app "Say The Lines" for me.
If Homebrew is installed (check with `command -v brew`), run:
  brew install --cask coreyhaines31/tap/sightline
Otherwise, download and install the signed DMG:
  curl -fL -o /tmp/SayTheLines.dmg https://github.com/coreyhaines31/sightline/releases/latest/download/SayTheLines.dmg
  hdiutil attach -nobrowse -quiet -mountpoint /tmp/sightline-dmg /tmp/SayTheLines.dmg
  ditto "/tmp/sightline-dmg/Say The Lines.app" "/Applications/Say The Lines.app"
  hdiutil detach -quiet /tmp/sightline-dmg
Then open it with: open -a "Say The Lines"
Tell me that macOS will ask for microphone access the first time I press Start.
Finally, run `sightline list` (Homebrew puts it on the PATH; otherwise it's
"/Applications/Say The Lines.app/Contents/Helpers/sightline-cli") and tell me what it says.
Last, ask me whether future agent sessions should know about Say The Lines. Only if I
say yes, append this to your own global instructions file (~/.claude/CLAUDE.md for Claude Code, ~/.codex/AGENTS.md for Codex), unless it's already there, and tell me which file you changed:
  When I ask you to write or change a video script, put it in my teleprompter with `sightline add FILE` or `sightline update TITLE FILE`. Start each section with a "# Name" line and put notes to me in [brackets].
```

## Using it

1. **Connect your teleprompter's screen** as a second display. Say The Lines uses it on its own, or you can pick one in Settings.
2. **Paste a script**, or drop in a text, Markdown, Word, or rich text file. A line starting with `#` begins a section. `[Notes in brackets]` stay on screen, but you don't say them.
3. **Press Start** (⌘↩) and read. The first time, macOS asks for the microphone, and may download Apple's speech model. On macOS 14 and 15 it also asks for speech recognition, and **Dictation** has to be on in System Settings › Keyboard.
4. **Press Stop** (Esc), then open **Cuts**.

If the text looks backwards in the glass, turn off **Mirror text** in Settings. Settings also has the text size, the text width, and the height of the reading line, so you can line it up with your lens.

## When you flub a line

| Say | Press | What happens |
| --- | --- | --- |
| "Prompter back" | ← | Goes back a sentence |
| "Prompter next" | → | Skips a sentence |
| "Prompter top" | Home | Starts over |
| "Prompter rolling" | R | Marks when your camera started |
| "Prompter pause" | | Holds your place, and keeps listening for "prompter resume" |
| "Prompter resume" | Space | Carries on from there |
| | Space | Pauses with the microphone off, or resumes |

You can pause for up to about three seconds between "prompter" and the rest. Time spent in a voice pause is left out of Cuts.

You can also just start the line again, click any word in the preview, or click a section.

If your microphone goes silent for a few seconds, such as when it's muted, a warning appears on the glass and on your desk.

## Foot pedal

Set a key for each action in **Settings › Foot pedal**. While you're prompting, the pedal works even when your recording app is in front, and holding Back or Skip repeats it. It doesn't need Accessibility access.

For a Stream Deck Pedal, first give each pedal a hotkey such as F13 in the Stream Deck app.

## Cuts

![The cut list: the time and take number of the last good read of every line, and the lines that weren't read](docs/cuts.png)

Each clip is the last time you read those lines, with the takes before it left out. Lines you never read are marked, so you find out before you've put the lights away.

- **Export CSV** saves the in and out points.
- **Copy Chapters** makes YouTube chapters from your sections, timed for after the cuts.

Say The Lines doesn't record you, so it needs to know when your camera started. Press **Rolling** as you start recording, or say "prompter rolling" just after. You can correct the time at the bottom of the list. Treat the cut times as a rough cut: they're based on when Say The Lines heard each word, so check each edge.

## Steady scroll

Choose **Scroll steadily** for a fixed speed, from 80 to 240 words a minute, with a three-second countdown. It doesn't use the microphone.

## Command line

The `sightline` command adds scripts and reads cut lists, so a script you wrote with an AI agent goes straight to the glass.

```sh
sightline add video.md --title "Pricing mistakes"
sightline list
sightline show "Pricing"
sightline update "Pricing" video.md
sightline cuts "Pricing"               # the last good read of every line
sightline cuts "Pricing" --csv
sightline cuts "Pricing" --chapters
```

Changes show up in the app right away. Add `--json` to `add`, `list`, `show`, or `cuts`. Homebrew links the command for you; from the DMG, link it once:

```sh
sudo mkdir -p /usr/local/bin
sudo ln -sf "/Applications/Say The Lines.app/Contents/Helpers/sightline-cli" /usr/local/bin/sightline
```

## Privacy

- **Your voice stays on your Mac.** Speech is recognized on the Mac, and audio is never saved. If macOS asks for speech recognition, its message says audio may be sent to Apple; Say The Lines only allows recognition on the Mac.
- **No analytics and no account.** Say The Lines connects to the internet only to check for updates. macOS downloads Apple's speech model if it isn't already there.
- **Scripts and cut lists** are plain files in `~/Library/Application Support/Sightline/`.

## Build it yourself

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen). No Apple Developer account required.

```sh
git clone https://github.com/coreyhaines31/sightline.git
cd sightline
brew install xcodegen
Scripts/run-local.sh        # builds, signs to run locally, and opens the app
```

## License

Say The Lines is source available under the [Functional Source License, Version 1.1, MIT Future License](LICENSE) (FSL-1.1-MIT): use it, change it, and run it for anything except a competing product. Each version becomes MIT two years after it's released. The name and icon are covered by the [trademark policy](TRADEMARK.md).
