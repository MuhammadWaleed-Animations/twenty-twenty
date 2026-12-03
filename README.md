<p align="center"><img src="assets/icon.png" width="160" alt="TwentyTwenty icon"></p>

<h1 align="center">TwentyTwenty</h1>

<p align="center">A tiny macOS menu bar app that enforces the <b>20-20-20 rule</b> for eye strain:<br>
every 20 minutes, look at something 20 feet away for 20 seconds.</p>

<p align="center">
  <a href="https://github.com/MuhammadWaleed-Animations/twenty-twenty/releases/latest"><img src="https://img.shields.io/github/v/release/MuhammadWaleed-Animations/twenty-twenty" alt="Latest release"></a>
  <a href="https://github.com/MuhammadWaleed-Animations/twenty-twenty/actions/workflows/test.yml"><img src="https://github.com/MuhammadWaleed-Animations/twenty-twenty/actions/workflows/test.yml/badge.svg" alt="Tests"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13+">
  <img src="https://img.shields.io/github/license/MuhammadWaleed-Animations/twenty-twenty" alt="MIT license">
</p>

## Features

- **Full-screen break overlay** on every display and every desktop, including other apps in full screen; follows monitors being plugged in or out
- **Snooze 5 min** and **timed pause** (30 min, 1 hour, or until resumed) for calls and presentations
- **Strict mode** (optional): breaks can't be skipped or snoozed, app switching and Force Quit are blocked during breaks, and Pause and Quit are hidden
- **Smart timer**: locking the screen or sleeping for a break's length counts as a break, and so does 5+ minutes away from the keyboard; reading or watching without touching anything does not reset it
- **Fail-safe**: the break screen always closes on time, even if something goes wrong
- **Menu bar countdown** so you always know when the next break is
- **Heads-up notification** 10 seconds before a break
- **Settings window** for work interval, break length, sound and launch at login; opens on your current desktop
- No dependencies, no admin rights needed

## Install

**One-line install** (downloads the latest release into `/Applications`):

```sh
curl -fsSL https://raw.githubusercontent.com/MuhammadWaleed-Animations/twenty-twenty/main/install.sh | bash
```

**Homebrew:**

```sh
brew install --cask muhammadwaleed-animations/apps/twentytwenty
```

**Or download manually:** grab `TwentyTwenty.zip` from the [latest release](https://github.com/MuhammadWaleed-Animations/twenty-twenty/releases/latest), unzip it and move `TwentyTwenty.app` to `/Applications`.

> The app is not notarized by Apple. The install script and Homebrew handle this for you. If you download manually and macOS blocks it, open **System Settings → Privacy & Security** and click **Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/TwentyTwenty.app`).

Works on macOS 13 Ventura or later, on Apple Silicon and Intel.

## Build from source

Needs Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/MuhammadWaleed-Animations/twenty-twenty.git
cd twenty-twenty
./build.sh install
```

| Command | Result |
| --- | --- |
| `./build.sh` | Builds a universal `build/TwentyTwenty.app` |
| `./build.sh install` | Builds, copies to `/Applications` and launches |
| `./build.sh release` | Builds and zips to `build/TwentyTwenty.zip` |
| `./test.sh` | Runs the test suite |

## Tests

The timer logic lives in `Sources/TwentyCore` with no UI code, so it is tested with a fake clock: countdown, warnings, breaks, idle detection, sleep and screen lock, pause, snooze, and the fail-safe that always ends a break. Tests run on every push via GitHub Actions.

```sh
./test.sh
```


## Usage

- Look for the eye icon with a countdown in the menu bar.
- Click it for **Pause / Resume**, **Take a break now**, **Settings** and **Quit**.
- Opening the app again (Spotlight, Finder) brings back the settings window.

- If the menu bar icon is hidden (for example behind the notch), open the app again from Spotlight to bring up Settings.

### Quitting in strict mode

Strict mode hides Quit on purpose. Turn strict mode off in Settings first, or run:

```sh
pkill TwentyTwenty
```

`brew uninstall --cask twentytwenty` and shutting down or restarting always work.

## How it works

| Part | Approach |
| --- | --- |
| Overlay | Non-activating `NSPanel` per screen at `.screenSaver` level, joined to all Spaces including full-screen ones |
| Strict mode | `NSApp.presentationOptions` kiosk flags (`disableForceQuit`, `disableProcessSwitching`, ...) |
| Idle detection | `CGEventSource.secondsSinceLastEventType` |
| Launch at login | `SMAppService.mainApp` |
| Icon | Drawn in code by `Tools/make_icon.swift`, packed with `iconutil` |

## Project layout

```
Sources/TwentyCore/       timer logic (no UI, fully tested)
Sources/TwentyTwenty/     the app: menu bar, settings window, break overlay
Tests/TwentyCoreTests/    Swift Testing suite for the timer
Tools/make_icon.swift     renders the app icon
build.sh                  builds, signs (ad-hoc), installs or zips the .app
test.sh                   runs the tests
install.sh                one-line installer that fetches the latest release
```

## License

[MIT](LICENSE)
