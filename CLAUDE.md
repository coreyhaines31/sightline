# Say The Lines

A free, source-available (FSL-1.1-MIT) macOS teleprompter. It follows the speaker's voice, takes spoken and foot-pedal commands, and afterwards lists where the last good read of every line is.

## Build and test

```sh
cd Packages/SightlineCore && swift test   # following, cut lists, storage; no UI
brew install xcodegen swiftlint
swiftlint --strict
Scripts/run-local.sh                      # generates the project, builds, and opens the app
```

`SIGHTLINE_SUPPORT_DIR` points the `sightline` command, or the app when its binary is run directly, at another data folder. macOS asks for the microphone again after each ad-hoc build.

## Architecture

- `project.yml`: XcodeGen; the Xcode project is never committed. macOS 14, Swift 6, Sparkle, PanelKit for the Brushed look.
- `Packages/SightlineCore`:
  - `ScriptText`: words, sentences, `#` sections, and `[notes]`.
  - `ScriptFollower`: aligns what was heard with the script, and spots commands.
  - `TranscriptMemory`: drops words spoken before the last command or jump.
  - `SilenceDetector`: notices a muted or dead microphone.
  - `Session` and `CutList`: what was read when, and the parts to keep.
  - `Library`: one JSON file per script and session, shared by the app and the command.
- `Sightline/App/AppModel.swift` owns all state. `Prompter/` draws the glass and the desk, `Voice/` listens (`AnalyzerTranscriber` on macOS 26 and later, falling back to `RecognizerTranscriber`), `Library/` has storage and Cuts, `Settings/` has settings and pedal keys.
- `SightlineCLI` is the `sightline` command. It ships as `Contents/Helpers/sightline-cli`.

## Names

The product is Say The Lines. It was called Sightline first, and these keep that name on purpose: the repository, bundle IDs, update feed, `sightline` command and cask, `~/Library/Application Support/Sightline`, and the Xcode project, targets, and modules. Changing the bundle ID or the data folder would lose people's settings and scripts.

## Rules that are easy to break

- **The prompter window is plain AppKit** with a screen display link. macOS pauses SwiftUI and view display links in windows it considers covered, and it counts the prompter as covered while the main display shows the desktop.
- **`panel.canHide = false`**, so ⌘H on the app doesn't blank the glass.
- **A command counts only as the newest words heard.** The transcriber revises its text, and matching a command anywhere in it runs it twice.
- **Use `DictationTranscriber`.** `SpeechTranscriber.isAvailable` is false on some Macs.
- **The older recognizer reports itself as available when it isn't.** With Dictation off, `supportsOnDeviceRecognition` is true and every request fails with `kLSRErrorDomain` 201.
- **`onTranscript` can start a new recognition task,** so check it is still the current one afterwards.
- **Long text beside the deck's keys needs a line limit,** or the deck outgrows the window.

## Rules

- Audio never leaves the Mac and is never saved. No telemetry, no account.
- Copy: say "source available", never "open source". No em dashes anywhere user-facing. No personal information in the repo.
- Small atomic commits. Don't push, release, or open pull requests unless asked.
