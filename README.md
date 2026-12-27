<img src="docs/icon.png" width="128" alt="Zapas icon">

# Запас (Zapas)

[![Tests](https://github.com/MikeKorotych/zapas/actions/workflows/tests.yml/badge.svg)](https://github.com/MikeKorotych/zapas/actions/workflows/tests.yml) [![Release](https://img.shields.io/github/v/release/MikeKorotych/zapas)](https://github.com/MikeKorotych/zapas/releases/latest)

[Українською, докладніше](README.uk.md)

A macOS menu bar app that shows what is left of your AI subscriptions and API credits. The interface is in English and Ukrainian: it follows the language of the Mac, and the settings can change it.

By default the menu bar shows the percentage left of the weekly limits of Claude, Codex, Antigravity and Grok, though you can choose which services, limits, and look stand there. A dim number has not been updated for long, and a dash means there is no data. A click opens every limit window with its reset time, API balances, and the dates on which credits expire.

<img src="docs/en/panel.png" width="440" alt="The panel with made-up data">

All numbers in the pictures are made up.

## Install

1. Download `Zapas-….dmg` from the [latest release](https://github.com/MikeKorotych/zapas/releases/latest).
2. Open it and drag Zapas to Applications.
3. Start Zapas. It has no window: look for its icon in the menu bar.

Needs macOS 26 or later. The app is signed and checked by Apple (notarized). It does not update itself: new versions come out on the same page.

On its first start the app adds itself to the login items; the General tab in settings turns that off.

### Build it yourself

Needs Swift 6.2 or later.

```sh
git clone https://github.com/MikeKorotych/zapas.git
cd zapas
./build-app.sh --open
```

The script builds `build/Zapas.app`, signs it with the first certificate it finds (Developer ID, then Apple Development, otherwise without one) and puts it into `~/Applications`.

## Settings

The GitHub button on the panel leads here, to the repository. The gear button opens Settings and Quit. Settings have four tabs: Panel, Menu bar, Services and General. On the Panel tab you can hide, reorder and switch the look of the four blocks, or right-click a block on the panel itself. Hiding a block only stops drawing it, so its services still update, warn and stay in the menu bar; switching a service off on the Services tab removes it everywhere while keeping its key or sign-in.

<img src="docs/en/settings.png" width="700" alt="The settings window with made-up data">

The menu bar icon comes in four looks: one row (the default), two rows for a bar that is short of space (macOS hides wide icons; ⌘-drag moves one closer to the clock), only the tightest number, or level bars without numbers. You choose which subscriptions stand there and in what order, and for each one whether to show the weekly limit (the default), the tightest one or specific windows, plus time until reset and credits.

The General tab controls the language, launching at login, the background refresh rate (usual, 3× slower, or only when the panel is open, since each check runs the CLI tools), and macOS notifications. Notifications are off at first and ask for permission when you turn the first one on: expiring money, credits or saved up limit resets (1, 2, 3 or 7 days ahead), a limit almost used up (5, 10, 15 or 25 %), a weekly or monthly limit full again, or a five-hour limit full again when 15 % or less had been left. Each event is reported once, and a click on the notification opens the panel in a window.

## Where the numbers come from

| Service | What is read | How |
|---|---|---|
| Claude, Codex, Antigravity, Grok | limits, resets, Codex credits, xAI prepaid | the service's own command-line tool, already signed in |
| Higgsfield | credits | `higgsfield` command-line tool |
| OpenRouter, ElevenLabs | balance, monthly credits | API key |
| Claude API, OpenAI API, Google Cloud, MiniMax Design | balances and expiry dates | the service's website, signed in inside the app |
| Anything else | an amount and a date | typed in by hand |

Asking for limits sends no prompt, so it spends nothing.

## Privacy

There is no server: requests go only to the services themselves. The app never sees subscription tokens. API keys stay in the Keychain. Website sign-ins are kept by WebKit in the app's own place, apart from Safari and other browsers. That is why you sign in once more there; a Google account used for one service then works for the others. Disconnect erases the sign-in. The last numbers are in `~/Library/Application Support/Zapas/state.json`, readable only by you.

## Limits of the approach

The usage request of Claude Code is marked experimental, and the websites have no public balance API. An update on their side can break reading; the app then says why and keeps the last known number.

## Check

```sh
swift test
~/Applications/Zapas.app/Contents/MacOS/Zapas --panel --demo
```

`./release.sh` makes the disk image for a release: for both kinds of Mac, signed and notarized. The Intel build has not been tried on a real Intel Mac.

Code: [MIT](LICENSE). Service icons come from [CodexBar](https://github.com/steipete/CodexBar), and the GitHub mark from [Octicons](https://github.com/primer/octicons), also MIT: [NOTICE](NOTICE). The names and marks belong to the services. This project is not affiliated with any of them.
