# Releasing

For maintainers. Releases are cut from a clean `main`.

```sh
git checkout main && git pull
Scripts/release.sh 0.2.0
```

`Scripts/release.sh` runs the lint and tests, then archives, signs, notarizes, builds the DMG, writes the Sparkle appcast, publishes the GitHub release, and updates the Homebrew cask. The build number is the commit count, so it always goes up.

The script is adapted from Green Room's and has not been run for Say The Lines yet.

## Before the first release

- **Repository.** Create `coreyhaines31/sightline` as a public repository. The download, the appcast, and the cask all use its public URLs.
- **Sparkle key.** `project.yml` has the public key that Green Room and Midnight Oil use, so the matching private key must be in the release Mac's login keychain. To give Say The Lines its own key, change `SUPublicEDKey` before anyone installs it. Changing it later breaks updates for everyone who has.
- **Bundle ID.** `com.sightlineformac.Sightline`. It names the preferences and the microphone permission, so changing it after a release resets both.
- **Cask.** The first release copies `Scripts/homebrew/sightline.rb` into [coreyhaines31/homebrew-tap](https://github.com/coreyhaines31/homebrew-tap).

## One-time setup

- **Xcode:** signed in to the team in Settings › Accounts, or `ASC_KEY_PATH`, `ASC_KEY_ID`, and `ASC_ISSUER_ID` for an App Store Connect API key.
- **Notarization:** the `midnightoil-notary` notarytool profile, or another one passed as `NOTARY_PROFILE`.
- **GitHub CLI:** `gh` signed in with push access to this repo and the tap.

## Updates

The app checks `https://github.com/coreyhaines31/sightline/releases/latest/download/appcast.xml` (`SUFeedURL` in `project.yml`).
