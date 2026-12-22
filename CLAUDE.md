# Sotto

A personal Mac app (macOS 26+, English only) for on-device transcription, meeting recording and dictation.

## Layout
- `Packages/SottoKit`: the headless engine. Run `swift test` here; it needs no models, network or microphone.
  - `SottoTranscript`: plain types and logic. `SegmentBuilder` merges words with speaker turns, `MeetingMerger` combines a
    meeting's two tracks and removes echo, `Retiming` keeps word times through edits, `FillerWords` drops "um".
  - `SottoSpeech`: `TranscriptionEngine` (files and meetings), `Transcriber` and `Diarizer` (FluidAudio), `AudioDecoder`
    (any file to 16 kHz mono, falling back to ffmpeg), `SpeechBuffer` (live microphone audio, for dictation).
  - `SottoCapture`: `MeetingRecorder` writes the microphone and system audio as two CAF files. `TrackWriter` places audio
    by host time, so they stay aligned through device changes, and the files stay readable if the app is killed.
  - `SottoStore`: the SQLite library (GRDB, FTS5 search). `$SOTTO_DB` or `~/Library/Application Support/Sotto/sotto.db`.
    Never edit a migration that has shipped; add a new one.
  - `SottoExport`: txt, md, srt, vtt, and the text given to AI models.
  - `sotto-cli`: `transcribe <file> [--no-speakers] [--sequential] [--json]`, to try the engine without the app.
- `Packages/SottoAI`: summaries and chat through Bedrock or Ollama. Its own package because aws-sdk-swift is slow to build.
- `App`: the SwiftUI app, its own package because it needs a different SDK. `AppModel` owns the library and the
  transcription queue, `RecorderModel` meetings, `Dictation` the hold-to-talk key, `Assistant` AI requests.
- `scripts/build-app.sh` builds and signs `.build/Sotto.app`; `scripts/install.sh` also installs it. Launch the app with
  `open`, never by running the binary, or macOS asks for permissions on behalf of the terminal.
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
- `App/Sources/SelfTest.swift` lets scripts drive the real app on a temporary library, for example
  `open -n --env SOTTO_DB=/tmp/t/s.db --env SOTTO_SELF_TEST=/tmp/t/report.txt .build/Sotto.app`.

## Measured (FluidAudio 0.18.8, M1 Max, AMI EN2002a: 36 minutes, 4 people, one mixed track)
- Transcribing and diarizing at once: 19 s, with the same output as running them in turn.
- Overall WER is 33.6%, mostly people talking over each other. Words spoken in the clear: 13.4% missed or wrong.
- 98.5% of matched words start within 0.5 s of the reference (typically 0.04 s late). 4 of 4 speakers found, 89% of
  matched words given to the right one.
- A 71-minute file takes 52 s and 1.3 GB of memory.
- First use downloads about 600 MB and takes about 90 s; later loads take under 1 s.
