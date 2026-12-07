# If the build goes red: what to send me (all from your phone)

1. GitHub app or browser → your repo → **Actions** → tap the red run.
2. Tap the failed step (red cross). It opens a log. Scroll to the first line that says `Error` or `error:` and copy about 20 lines around it.
3. Or download the `build-logs` artifact and open `analyze.log`, `test.log`, `build.log`.
4. Paste the lines to me, plus which step failed (Analyze, Unit tests, Build debug APK).

Quick guide to the steps:
- **Analyze** fails: a Dart code error or warning. I fix the file.
- **Unit tests** fail: either a test or a real logic bug. I fix whichever it is.
- **Build debug APK** fails: usually an Android or Gradle problem. This one blocks the APK, so send it first.
- "Process completed with exit code 1" alone isn't enough; I need the lines above it.
