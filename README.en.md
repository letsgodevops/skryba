<img src="Assets/Skryba.png" width="104" alt="Skryba logo">

# Skryba

[Polski](README.md) · **English**

Skryba is a macOS menu bar app for live transcription in Polish, English and German. It uses ScreenCaptureKit for audio, TinyASR for speech recognition and TinyLID for language detection. Apple Translation can translate each utterance on your Mac.

[Download the latest release](https://github.com/letsgodevops/skryba/releases/latest) · Apple Silicon · macOS 15 or later

![Live Slack transcription with English and German sentences translated into Polish](Assets/translation.png)

*Example conversation with fictional text. The interface is in Polish.*

## Install

1. Download the ZIP and `SHA256SUMS.txt` from the same release. In the download directory, run `shasum -a 256 -c SHA256SUMS.txt` and check for `OK`.
2. If upgrading, stop transcription, save any bilingual copy and quit Skryba. Unzip the app and move it to Applications.
3. Open Skryba and click the ear icon in the menu bar. Allow macOS screen and system audio recording access. Microphone and Documents access are requested when needed.

The app is ad hoc signed and has no Apple Developer ID signature or notarization. Gatekeeper may block the first launch. Follow your organization’s security policies on managed Macs.

## Transcribe a meeting

![Skryba setup with Slack, automatic language detection and Polish translation](Assets/setup.png)

Get permission from participants before capturing audio. Pick Zoom, Slack, Chrome, Safari, Zen or **Cały dźwięk Maca** (all system audio). A browser source includes all its tabs and windows, including private windows. System audio can include notifications and unrelated conversations.

Choose **Auto** or a specific language and click **Start**. Change the source or recognition language between sessions.

- **Dołącz mój mikrofon** toggles your microphone during capture. It works independently of the meeting app’s mute button. Use headphones to reduce echo.
- **Ja** labels microphone audio. **Pozostali** or **Mac** labels playback. Skryba does not identify individual speakers.
- **Auto-scroll** follows the latest text. Scroll up to pause it.
- **Stop** ends the session. Closing the window keeps transcription running.

## Translate on device

Turn on **Tłumacz na żywo** and choose a target language. Polish is the default. **Pakiety** shows which language pairs are ready and lets you request missing packages. The first download needs internet access and macOS confirmation. Check download progress in System Settings → General → Language & Region → Translation Languages.

Skryba translates after a pause and skips speech in the target language. Changing the target or turning off translation cancels pending translations. Missing language packs do not interrupt transcription or other installed pairs. After **Stop**, wait for translations to finish and click **Zapisz kopię** to save a separate bilingual copy before starting another session.

## Storage and privacy

Skryba saves Markdown transcripts in `~/Documents/skryba`. **Historia** lets you search all or selected transcripts, rename files and move them to Trash. If the destination is absent, Skryba migrates the old `~/skryba` folder when it contains only Markdown transcripts.

Transcription runs locally. Skryba does not save audio or video. If Documents syncs to iCloud, your transcripts sync too.

## Build and test

Use an Apple Silicon Mac with Xcode Command Line Tools, macOS SDK 15 or later and stable Rust with Cargo supporting edition 2024. The tests use the Zosia, Samantha and Anna system voices.

```sh
./setup.sh
./build.sh
./test.sh
open build/Skryba.app
```

Setup fetches a pinned TinyASR revision and five model files. The build works offline after setup. Tests use synthetic speech and temporary files.

[Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY.md)
