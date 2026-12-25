# Запас (Zapas)

[Українською, докладніше](README.uk.md)

A macOS menu bar app that shows what is left of your AI subscriptions and API credits. The interface is in Ukrainian.

The menu bar holds four numbers: the percentage left in Claude, Codex, Antigravity and Grok. A filled plate means 15 % or less, a faded number is out of date, a dash means there is no data. A click opens every limit window with its reset time, API balances, and the dates on which credits expire.

<img src="docs/panel.png" width="440" alt="The panel with made-up data">

All numbers in the picture are made up.

## Install

Needs macOS 26 and Swift 6.2 or later. There is no ready-made download: build it yourself.

```sh
git clone https://github.com/MikeKorotych/zapas.git
cd zapas
./build-app.sh --open
```

The script signs the app with the first certificate it finds (Developer ID, then Apple Development, otherwise ad hoc) and puts it into `~/Applications`. On its first launch the app adds itself to the login items; the «…» menu turns that off.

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

There is no server: requests go only to the services themselves. The app never sees subscription tokens. API keys stay in the Keychain. Website sessions are kept by WebKit, separately for each site and apart from Safari. The last numbers are in `~/Library/Application Support/Zapas/state.json`, readable only by you.

## Limits of the approach

The usage request of Claude Code is marked experimental, and the websites have no public balance API. An update on their side can break reading; the app then says why and keeps the last known number.

## Check

```sh
swift test
~/Applications/Запас.app/Contents/MacOS/Zapas --panel --demo
```

Code: [MIT](LICENSE). Service icons come from [CodexBar](https://github.com/steipete/CodexBar), also MIT: [NOTICE](NOTICE). The names and marks belong to the services. This project is not affiliated with any of them.
