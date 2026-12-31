#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
(cd engine && cargo build --offline --release --features c-api)
app="build/Skryba.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp engine/LICENSE LICENSE-Silero.txt THIRD_PARTY.md "$res/"
for name in pl-cs-sk.tzf en-ru-uk.tzf silero_vad.onnx tinylid.bin; do
  gzip -dc "engine/models/$name.gz" > "$res/$name"
done
swiftc -swift-version 5 -target arm64-apple-macosx15.0 -O -import-objc-header Bridge.h \
  main.swift TranscriptView.swift HistoryView.swift Capture.swift Recognizer.swift Transcript.swift Source.swift Archive.swift engine/target/release/libtinyasr.a \
  -o "$app/Contents/MacOS/Skryba"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
