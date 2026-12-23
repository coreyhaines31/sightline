# Security policy

Say The Lines listens to your microphone while you prompt, so reports about where that audio goes matter most.

## Reporting a vulnerability

Please don't open a public issue. Report it privately through GitHub instead: on the repository's **Security** tab, choose **Report a vulnerability**, or go straight to [the private report form](https://github.com/coreyhaines31/sightline/security/advisories/new).

Include what you found, how to reproduce it, and which version you tested.

## Supported versions

Fixes go into the latest release. The app updates itself, so please check you're on the [current version](https://github.com/coreyhaines31/sightline/releases/latest) before reporting.

## What Say The Lines can reach

- **Microphone:** open only while you're prompting with your voice. Audio goes to Apple's speech recognition on your Mac and is never saved. The code is in [`Sightline/Voice/`](Sightline/Voice).
- **Network:** the update check, and macOS downloading Apple's speech model the first time.
- **Keyboard:** only the pedal keys you set, only while you're prompting. It doesn't ask for Accessibility access and can't see other keys.
- **Files:** scripts and cut lists in `~/Library/Application Support/Sightline`, plus the files you import or export.
