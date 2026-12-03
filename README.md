<p align="center"><img src="assets/icon.png" width="160" alt="TwentyTwenty icon"></p>

<h1 align="center">TwentyTwenty</h1>

<p align="center">A tiny macOS menu bar app that enforces the <b>20-20-20 rule</b> for eye strain:<br>
every 20 minutes, look at something 20 feet away for 20 seconds.</p>

## Features

- **Full-screen break overlay** on every display, including over full-screen apps
- **Strict mode** (on by default): during a break the Dock and menu bar are hidden and Cmd-Tab, Force Quit and Cmd-Q are blocked; you can't skip, pause or quit
- **Smart timer**: sleep, a locked screen, or being away from the keyboard counts as a break
- **Menu bar countdown** so you always know when the next break is
- **Heads-up notification** 10 seconds before a break
- **Settings window** for work interval, break length, sound and launch at login
- Single Swift file, no dependencies, no admin rights needed

## Requirements

- macOS 13 Ventura or later (Apple Silicon)
- Xcode Command Line Tools (`xcode-select --install`)

## Install

```sh
git clone https://github.com/MuhammadWaleed-Animations/twenty-twenty.git
cd twenty-twenty
./build.sh install
```

This builds `TwentyTwenty.app`, copies it to `/Applications` and launches it. Run `./build.sh` without arguments to only build into `build/`.

## Usage

- Look for the eye icon with a countdown in the menu bar.
- Click it for **Pause / Resume**, **Take a break now**, **Settings** and **Quit**.
- Opening the app again (Spotlight, Finder) brings back the settings window.

### Quitting in strict mode

Strict mode hides Quit on purpose. Turn strict mode off in Settings first, or run:

```sh
pkill TwentyTwenty
```

## How it works

| Part | Approach |
| --- | --- |
| Overlay | Borderless `NSWindow` per screen at `.screenSaver` level, joined to all Spaces |
| Strict mode | `NSApp.presentationOptions` kiosk flags (`disableForceQuit`, `disableProcessSwitching`, ...) |
| Idle detection | `CGEventSource.secondsSinceLastEventType` |
| Launch at login | `SMAppService.mainApp` |
| Icon | Drawn in code by `Tools/make_icon.swift`, packed with `iconutil` |

## Project layout

```
Sources/main.swift      the whole app (AppKit + SwiftUI)
Tools/make_icon.swift   renders the app icon
build.sh                builds, signs (ad-hoc) and optionally installs the .app
```

## License

[MIT](LICENSE)
