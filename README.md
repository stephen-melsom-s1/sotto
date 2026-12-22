# Sotto

A personal Mac app that turns speech into text. Audio is transcribed on the Mac and never leaves it.

- **Files:** drop in audio or video and get a transcript with speakers. Click a word to hear it, fix the text, rename
  speakers, search everything, and export to text, Markdown or subtitles.
- **Meetings:** record your microphone and the Mac's own audio from any app, with no bot joining the call. Ask the
  other people first.
- **Dictation:** hold a key, talk, and let go to type into any app. Turn it on in Settings.
- **Summaries and chat:** through Amazon Bedrock or a local Ollama model, only when you ask.

Close the window and Sotto keeps running in the menu bar, without a Dock icon.

English only. Needs an Apple silicon Mac with macOS 26 or later.

## Install

Needs the Command Line Tools with the macOS 26.5 SDK (not Xcode), a "Sotto Local Signing" code signing certificate in
your login keychain, and `brew install ffmpeg` for formats macOS can't open, such as mkv.

    scripts/install.sh

The first transcription downloads about 600 MB of speech models.
