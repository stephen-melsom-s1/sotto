# Sotto

A personal Mac app (macOS 26+, English only) for on-device transcription, meeting recording and dictation.

## Layout
- `Packages/SottoKit`: the headless engine. Run `swift test` here; it needs no models, network or microphone.
  - `SottoSpeech`: `AudioDecoder` (any file to 16 kHz mono, falling back to ffmpeg), `Transcriber`, `Diarizer`, and
    `SegmentBuilder`, which merges words with speaker turns.
  - `SottoCapture`: `SystemAudioRecorder` (Core Audio process tap) and `MicrophoneRecorder`, each writing a CAF file that
    stays readable if the app is killed.
  - `sotto-cli`: `transcribe <file> [--no-speakers] [--sequential] [--json]`, to try the engine without the app.
- `App`: the SwiftUI app, its own package because it needs a different SDK. Recordings go to
  `~/Library/Application Support/Sotto/Recordings`.
- `scripts/build-app.sh`: builds and signs `.build/Sotto.app`. Launch it with `open`, never by running the binary, or
  macOS asks for permissions on behalf of the terminal.
- `scripts/score_ami.py`: scores `--json` output against an AMI corpus meeting.

## Rules
- Audio never leaves the Mac. Only transcript text may, and only when the user asks.
- Tests never touch real recordings, the real database, AWS or the microphone.
- FluidAudio is pre-1.0: pin to a minor version and rerun the scorer when upgrading.

## Building without Xcode
- Only the Command Line Tools are installed. SwiftUI's `@State` and `@Entry` are macros from the macOS 27 SDK on, and their
  plugin ships only with Xcode, so the app builds against the macOS 26.5 SDK.
- The app is signed with "Sotto Local Signing", a self-signed certificate in the login keychain. Keep using it: macOS ties
  microphone and system audio permissions to it, which is why they survive rebuilds.
- `open -n .build/Sotto.app --args --self-test <report file>` records five seconds, writes a report and quits. A peak of 0
  means macOS withheld the audio.

## Measured (FluidAudio 0.18.8, M1 Max, AMI EN2002a: 36 minutes, 4 people, one mixed track)
- Transcribing and diarizing at once: 19 s, with the same output as running them in turn.
- Overall WER is 33.6%, mostly people talking over each other. Words spoken in the clear: 13.4% missed or wrong.
- 97% of matched words start within 0.5 s of the reference (typically 0.28 s late). 4 of 4 speakers found, 89% of
  matched words given to the right one.
- First use downloads about 600 MB and takes about 90 s; later loads take under 1 s.
