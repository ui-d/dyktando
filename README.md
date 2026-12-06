<p align="center">
  <img src="docs/images/hero.svg" alt="Dyktando: push-to-talk dictation for macOS" width="900">
</p>

# Dyktando

Push-to-talk dictation for macOS. Hold a key, speak, release, and the text is pasted into whatever app has focus.

Speech recognition runs on your Mac with [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift). Your audio never leaves the machine. Optionally, the transcript text (never audio) is sent to Claude Haiku to fix punctuation and remove "um" and "yyy".

It was built for dictating in Polish, English, and Polish with English technical terms mixed in, but Whisper handles many other languages too.

> **Status:** a personal project that one person uses daily on one machine (MacBook Pro M1 Pro, macOS 27). There is no prebuilt download; you build it yourself. The cleanup step is covered by unit tests but has not yet been exercised against the live API.

## How it works

<p align="center">
  <img src="docs/images/how-it-works.svg" alt="Hold Fn, speak, release, text appears" width="900">
</p>

1. **Hold the dictation key** (Fn by default). The microphone opens, a short sound plays, and a small pill appears at the bottom of the screen showing your input level.
2. **Speak.**
3. **Release.** Whisper transcribes the recording locally.
4. **The text is pasted** where your cursor is. Your previous clipboard contents are put back afterwards.

Press **Escape** while holding the key to cancel. Holds shorter than 0.3 s are ignored, so brushing the key does nothing.

The menu bar icon shows what the app is doing:

<p align="center">
  <img src="docs/images/menu-bar-icon.svg" alt="Menu bar icon: idle, recording, working" width="900">
</p>

## History

Open **History…** from the menu bar icon to search everything you have dictated. Type words to match the text or the window title, pick an app, or limit the list to today, the last 7 days, or the last 30 days. Each entry has a Copy button and a delete button; **Delete All…** empties the archive.

Three ways to keep something out of the archive:

- **Excluded apps.** Dictations pasted into the apps listed in Settings are never saved. Password managers are on the list by default.
- **Off the Record.** Tick it in the menu to dictate without saving. It turns off again when Dyktando restarts.
- **The History switch** in Settings turns saving off entirely.

In all three cases dictation itself works as usual.

### Export and daily notes

- **Export…** in the History window saves the dictations currently listed as one Markdown file, grouped by day. Filter first to export a single app or period.
- **Daily notes.** In Settings, choose a folder and turn on "Also add each dictation to a daily note". Each dictation is then appended to that day's file (`2026-12-06.md`) under a "Dictations" heading. Point it at your Obsidian daily notes folder to have dictations land in your vault. An existing note is only ever added to, at the end of the file.

Exported files and daily notes are plain text, not encrypted. Excluded apps and Off the Record apply to daily notes too.

Two limits to know about. Apps are excluded by their identity, so a password manager used inside a browser is not covered; use Off the Record there. And entries saved by versions before 0.6 were plaintext: they are encrypted on first launch, but older backups of the file (for example in Time Machine) still hold the plaintext.

The window title is read through the Accessibility permission the app already has. Dyktando does not read the window's contents or the page address.

## AI agents

Dyktando can let an AI agent, such as Claude Code, search what you dictated: "what did I tell the team about the release yesterday?", or "find the prompt I dictated for the login bug". It is off by default.

1. In Settings → AI agents, turn on **Let AI agents search History**.
2. Press **Copy Command for Claude Code** and run the copied command in a terminal. It registers the `dyktando-history` tool, which ships inside the app, as an MCP server.
3. Run the check below once. macOS asks whether `dyktando-history` may use the history key in your Keychain; choose **Always Allow**, so the agent is not left waiting on that prompt later.

```bash
/Applications/Dyktando.app/Contents/MacOS/dyktando-history check
```

The agent gets two read-only tools: `search_dictations` (by text, app and date) and `list_apps`. It cannot change or delete anything.

The same tool works in a terminal:

```bash
/Applications/Dyktando.app/Contents/MacOS/dyktando-history search release notes --app Slack --from 2026-12-01
```

What to know before turning it on:

- **What an agent reads leaves your Mac.** The tool runs locally, but the dictations it returns become part of the agent's conversation and are sent to that agent's provider.
- **Every search is logged** in `agent-access.log` (what was asked and how many results came back, not the text). Open it from Settings.
- **The switch is a convenience, the Keychain is the lock.** Any program running as you could flip the switch or edit the log, but only programs you approved in the Keychain prompt can decrypt the history.
- **An agent can read everything, a page at a time.** Each search returns at most 200 dictations, but nothing stops an agent from searching again.
- Dictations made off the record or in excluded apps were never saved, so no agent can find them.

## Privacy

<p align="center">
  <img src="docs/images/privacy.svg" alt="Audio and transcription stay on your Mac" width="900">
</p>

- **Audio** is held in memory only, transcribed on your Mac, and discarded. It is never written to disk or sent anywhere.
- **Cleanup is optional.** When it is on, the transcript text is sent to the Anthropic API. When it is off, or you have not entered an API key, nothing leaves your Mac.
- **The API key** is stored in the macOS Keychain and entered only in the Settings window.
- **History** holds every dictation with the time, the app, and the window title it was pasted into. The file is encrypted with a key kept in your Keychain and is readable only by your user account. You can turn it off, exclude apps, go off the record, and delete entries.
- There is no account, no telemetry, and no sync.

## Features

- Hold-to-talk with a configurable key: Fn (Globe), Right Option, Right Command, Right Control, or Right Shift
- Local transcription with Whisper large-v3 turbo; language is auto-detected or fixed to Polish or English
- Guards against Whisper's invented phrases:
  - silent recordings are never transcribed
  - low-confidence segments are dropped
  - an editable blocklist removes known offenders such as "Thanks for watching"
- Optional cleanup with Claude Haiku, with a 3-second limit; if it is slow or fails, the raw transcript is pasted instead
- A personal dictionary of names and terms that should be spelled exactly
- Microphone picker, so Bluetooth headphones can stay in high-quality music mode while the Mac's own microphone records
- A searchable archive of what you dictated: filter by text, app, and date in the History window
- "Copy Last Dictation" in the menu, launch at login, and per-stage timing logs

## Requirements

- An Apple silicon Mac running macOS 14 or later
- Xcode 16 or later
- An Apple Development signing certificate (a free Apple ID is enough)
- About 650 MB of disk space for the speech model, downloaded on first launch
- Optional: an [Anthropic API key](https://console.anthropic.com/) for cleanup

## Build and install

```bash
git clone https://github.com/ui-d/dyktando.git
```

```bash
cd dyktando
```

```bash
scripts/build-app.sh
```

The script builds a release binary, assembles `Dyktando.app`, signs it, and installs it to `/Applications`. Then start it:

```bash
open /Applications/Dyktando.app
```

### Why signing matters

macOS ties the Accessibility permission to the app's code signature. An unsigned or ad-hoc signed app loses that permission on every rebuild, so the build script refuses to continue without a real signing identity.

Check whether you have one:

```bash
security find-identity -v -p codesigning
```

If the list is empty:

1. Open Xcode → Settings → Accounts, and sign in with your Apple ID.
2. Select your team → Manage Certificates → **+** → Apple Development.
3. Run the command above again.

If the certificate exists but is reported as invalid, the Apple intermediate certificate is probably missing. Download "Worldwide Developer Relations - G3" from [Apple's certificate authority page](https://www.apple.com/certificateauthority/) and open it to add it to your keychain.

To sign with a different identity, set `DYKTANDO_SIGN_IDENTITY` to its name before running the script.

## First run

1. **Grant two permissions** when the onboarding window asks:
   - **Microphone**, to record you
   - **Accessibility**, to detect the dictation key and paste the text
2. **Wait for the model.** The first launch downloads about 626 MB; the menu shows progress.
3. **If you use the Fn key:** open System Settings → Keyboard and set "Press 🌐 key to" to **Do Nothing**, otherwise macOS also opens the emoji picker.
4. **Optional:** open Settings from the menu bar icon and paste your Anthropic API key to enable cleanup.

## Settings

| Setting | What it does |
|---|---|
| Dictation key | The key you hold to record |
| Language | Auto-detect, Polish, or English |
| Microphone | System default, or a specific device |
| Start sound | A short sound when the microphone is ready |
| Model | Large v3 turbo 626 MB (default, faster) or the full-size turbo |
| Whisper hint | Passes your dictionary to Whisper; about 1 s slower |
| Cleanup | Sends the transcript to Claude Haiku for punctuation and filler removal |
| Launch at login | Starts Dyktando when you log in |
| History | Saves every dictation, with its app and window title, in an encrypted local file |
| Never save dictations in | Apps whose dictations are kept out of the archive |
| Let AI agents search History | Allows the bundled `dyktando-history` tool to read the archive |
| Daily note | Also appends each dictation to a plain Markdown note for the day, in a folder you choose |

## Your files

Everything lives in `~/Library/Application Support/Dyktando/`:

| File | Purpose |
|---|---|
| `dictionary.txt` | Terms to spell exactly, one per line. Open it from Settings. |
| `blocklist.txt` | Phrases Whisper tends to invent, one per line. |
| `agent-access.log` | One line per search made by an agent or the command-line tool. |
| `history.jsonl` | Every dictation with its time, app, window title, raw and cleaned text, and timings. One encrypted entry per line; read it in the History window. |
| `models/` | The downloaded speech model. |

The dictionary ships with the author's own terms. Replace them with yours; changes apply to the next dictation.

## Speed

Measured on a MacBook Pro M1 Pro with the default model, from key release to pasted text, cleanup off:

- dictation of up to 30 seconds: 1.2 to 1.7 s, almost all of it transcription
- a 46-second dictation: 4.1 s
- microphone start after pressing the key: about 0.1 s

Whisper processes audio in fixed 30-second windows, so a 3-second and a 20-second recording take about the same time, and each further 30 seconds adds another pass. Newer chips are faster.

`scripts/latency-bench.swift` is a stopwatch that measures the same thing from outside, for any dictation app whose key is a modifier; run it with `swift scripts/latency-bench.swift Dyktando`.

To watch the timings live:

```bash
/usr/bin/log stream --predicate 'subsystem == "work.letdawid.dyktando"' --style compact
```

## Troubleshooting

| Problem | Fix |
|---|---|
| Nothing happens when I hold the key | Open Permissions… from the menu and check that Accessibility is granted. After changing the signing identity you have to grant it again. |
| The emoji picker opens | Set "Press 🌐 key to" to Do Nothing in System Settings → Keyboard. |
| Music in Bluetooth headphones stops or sounds worse while recording | Choose the Mac's built-in microphone in Settings. Recording through the headphones' microphone switches them into call mode. |
| The text is pasted without punctuation fixes | Cleanup is off or no API key is saved; the log line says `Cleanup skipped`. |
| The build script stops at signing | See "Why signing matters" above. If it hangs, look for a Keychain prompt hidden behind other windows. |

## Development

The project is a Swift package with no Xcode project file.

```bash
swift build
```

```bash
swift test
```

| Target | Contents |
|---|---|
| `DyktandoCore` | Recording, transcription, filters, cleanup client, pasteboard, history. Unit-tested. |
| `Dyktando` | The menu bar app: hotkey monitor, status item, recording pill, settings, onboarding. |
| `dyktando-history` | The command-line tool and MCP server that reads the archive. Bundled into the app. |
| `dyktando-spike` | A command-line tool that records a few seconds and prints the transcript and latency. |

The only dependency is [argmax-oss-swift](https://github.com/argmaxinc/argmax-oss-swift) (WhisperKit). Ideas that are not built yet are in [LATER.md](LATER.md).

## Build your own version

This app was written by Claude from a single specification. If you want your own variant, with different languages, a different key, or a different cleanup style, start from [docs/BUILD_PROMPT.md](docs/BUILD_PROMPT.md): a prompt for Claude Code (Fable 5.2) that includes what was learned while building this one.

## Acknowledgements

- [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) by Argmax, and OpenAI's Whisper models
- Inspired by Wispr Flow. Dyktando is an independent project and is not affiliated with Wispr, Argmax, OpenAI, or Anthropic.

## License

[MIT](LICENSE)
