<p align="center">
  <img src="assets/logo.svg" width="128" alt="OpenVoice logo">
</p>

<h1 align="center">OpenVoice</h1>

<p align="center">
  Press a shortcut, talk, and your words appear in whatever text box you're in.<br>
  A tiny native macOS menu bar app, built with Swift and SwiftUI.
</p>

---

## What it does

- **Dictate anywhere.** Press <kbd>⌥ Space</kbd> in any app, speak, press it again. The transcript is pasted at your cursor.
- **Live transcript.** A floating indicator shows what it hears while you talk.
- **History.** Every dictation is saved on your Mac. Search it, copy it, delete it, export it as Markdown.
- **Your shortcuts.** Record your own key combinations in Settings.
- **Clipboard-friendly.** Whatever was on your clipboard is restored after pasting.

## Install

You need a Mac (macOS 13+) with the Xcode command line tools (`xcode-select --install`) and a [Claude Code](https://claude.com/claude-code) login (`claude auth login`).

```bash
gh repo clone sk1122/openvoice && cd openvoice && ./install.sh
```

That compiles the app, installs it to `~/Applications/OpenVoice.app`, signs it, and launches it. Run it again any time to update.

Without `gh`: `git clone git@github.com:sk1122/openvoice.git && cd openvoice && ./install.sh`

**First launch**

1. Allow **Microphone** when macOS asks.
2. Open **System Settings → Privacy & Security → Accessibility** and switch **OpenVoice** on. This is what lets it press ⌘V for you. Until then, text is only copied to the clipboard.

To remove it: `./install.sh --uninstall` (your saved transcripts are kept).

### Why the installer creates a certificate

macOS ties the Accessibility permission to an app's code signature. An ad-hoc signature changes on every build, so you'd have to re-grant the permission after every update. The first time you run `install.sh`, it creates a local self-signed certificate called **OpenVoice Local Signing** in your login keychain and uses it for every build. The signature stays the same, so the permission sticks. macOS may ask once whether `codesign` may use the key. Choose **Always Allow**.

## Usage

| Shortcut | Action |
| --- | --- |
| <kbd>⌥ Space</kbd> | Start / stop dictation (works in any app) |
| <kbd>⌥ ⇧ O</kbd> | Open the OpenVoice window |

Both are configurable in **Settings → Shortcuts**.

The menu bar icon also offers *Start/Stop Dictation*, *Open OpenVoice* and *Copy Last Transcript*. You can drive the app from scripts with a URL scheme:

```bash
open -g "openvoice://start"   # start dictating
open -g "openvoice://stop"    # stop
open -g "openvoice://open"    # show the window
```

The **Dictate here** button inside the window saves and copies the transcript but does not paste it into another app.

## Where things live

| What | Where |
| --- | --- |
| Transcripts | `~/Library/Application Support/OpenVoice/transcripts.json` |
| Settings | `defaults read com.cosmix.openvoice` |
| Debug log | `log stream --predicate 'process == "OpenVoice"'` |

## Privacy

- Audio is streamed to Anthropic's speech-to-text service while you are dictating, and only then.
- OpenVoice signs in with your existing Claude Code credentials, read from the macOS Keychain item `Claude Code-credentials`. It refreshes the token when it expires. It stores no credentials of its own.
- Transcripts never leave your Mac. They live in the JSON file above.
- The service OpenVoice talks to is the one Claude Code uses for voice input. It isn't a documented public API and may change or stop working.

## Troubleshooting

**Text is copied but not pasted.** Accessibility isn't granted. Check **Settings → Permissions** in the app. If it shows the permission as on but pasting still fails, the entry is stale. Reset it and grant it again:

```bash
tccutil reset Accessibility com.cosmix.openvoice
```

**"No Claude Code login found."** Run `claude auth login`, then try again.

**The shortcut does nothing.** Another app may own that key combination. Pick a different one in **Settings → Shortcuts**.

## Development

```
Models.swift   transcript store, settings, shortcut model
Views.swift    SwiftUI window: history, settings, sidebar
main.swift     dictation engine (audio, websocket, paste), hotkeys, menus
Info.plist     bundle metadata and permission strings
install.sh     build + sign + install
scripts/make-icon.swift   regenerates assets/logo.png and assets/AppIcon.icns
```

`./install.sh` is also the dev loop: it rebuilds, re-signs with the same certificate, and relaunches. To regenerate the icon: `swift scripts/make-icon.swift`.
