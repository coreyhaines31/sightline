# Contributing

Bug reports, ideas, and pull requests are welcome. Open an issue first for anything bigger than a small fix, so we can agree on the approach before you spend time on it.

## Reporting a bug

[Open an issue](https://github.com/coreyhaines31/sightline/issues/new/choose) with your Say The Lines version (Settings › Updates), your macOS version, and what happened. If Say The Lines lost your place, include the lines of the script around it and what you said.

## Setting up

You need Xcode 26 or later. No Apple Developer account required.

```sh
brew install xcodegen swiftlint
Scripts/run-local.sh        # builds, signs to run locally, and opens the app
```

`Sightline.xcodeproj` is generated from `project.yml` and isn't checked in. Add new files on disk and run `xcodegen generate` again.

Following, cut lists, and storage live in `Packages/SightlineCore`, which has no UI:

```sh
cd Packages/SightlineCore && swift test
```

## Ground rules

- **Audio stays on the Mac.** Never send it to a server, and never save it.
- **No telemetry and no account.** The only network requests are the update check and Apple's speech model download.
- **The glass comes first.** Nothing may blank, freeze, or cover the teleprompter while someone is reading.

## Before you open a pull request

- Run the tests and `swiftlint --strict`.
- Keep each pull request to one change, in small commits.
- For a change you can see, add a before-and-after screenshot.
- For a change to following or commands, say what you read out loud to test it.

## Contributor terms

Say The Lines is licensed under FSL-1.1-MIT, and some future features may be sold under a commercial license. To keep that possible, every contribution comes with these terms. By opening a pull request, you agree that:

1. You wrote the contribution, or otherwise have the right to submit it.
2. You grant Corey Haines a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to use, modify, and distribute your contribution, and to sublicense and relicense it under any terms, including commercial ones.
3. You keep the copyright in your contribution, and you can use it however you like.

If you can't agree to these terms, please open an issue describing the change instead.
