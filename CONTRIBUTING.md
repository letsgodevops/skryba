# Contributing to Skryba

Issues and pull requests are welcome in Polish or English.

## Report a problem

Include the Skryba version from **O Skrybie**, macOS version, audio source, recognition language, translation target, steps to reproduce and expected behavior. Use fictional examples. Remove names, meeting text, account details and local paths from screenshots and logs.

For security issues, follow [SECURITY.md](SECURITY.md).

## Submit a change

1. Fork the repository and create a branch from `main`. See the [build requirements](README.en.md#build-and-test).
2. Keep the change focused. Add a regression check to `Test.swift` when behavior changes.
3. Run `./setup.sh` on first checkout, then `./build.sh` and `./test.sh`. For capture changes, test Start and Stop using non-sensitive audio. For UI changes, check light and dark appearances.
4. Describe what changed and which checks you ran. Mention hardware or language packages you could not test.

Keep transcripts, recordings, local builds, model binaries and credentials out of commits. Check the email in your Git configuration before publishing.
