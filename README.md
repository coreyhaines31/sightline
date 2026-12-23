# Sightline

A Mac teleprompter that follows your voice. Requires macOS 26 or later.

- Paste a script and press **Start prompting** (⌘↩). The text fills the teleprompter's display, mirrored, and your main screen shows the same view for the desk.
- Say "prompter back", "prompter next" or "prompter top" to move. Rereading a line or skipping ahead a sentence or two also works.
- Text in `[brackets]` stays on screen, but you aren't expected to say it.
- Set pedal keys in Settings. They work while another app is in front, and holding Back or Skip repeats it. For a Stream Deck Pedal, first assign each pedal a hotkey such as F13 in the Stream Deck app.
- With Sightline in front: ← back, → skip, Home top, Space pause, Esc stop.

Speech is recognized on your Mac. macOS may download Apple's speech model the first time.

## Build

```sh
swift test
./scripts/build-app.sh   # creates dist/Sightline.app
```

`PrompterCore` holds the script-following logic and its tests. `Sightline` is the app.
