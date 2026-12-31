#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
(cd engine && cargo build --offline --release --features c-api)
app="build/Skryba.app"
res="$app/Contents/Resources"
mkdir -p "$res" "$app/Contents/MacOS"
icons="build/Skryba.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
  sips -Z "$size" Assets/Skryba.png --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -Z "$((size * 2))" Assets/Skryba.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$res/Skryba.icns"
cp Info.plist "$app/Contents/"
cp engine/LICENSE "$res/LICENSE-TinyASR.txt"
cp LICENSE LICENSE-Silero.txt THIRD_PARTY.md "$res/"
for name in pl-cs-sk.tzf en-ru-uk.tzf fr-de.tzf silero_vad.onnx tinylid.bin; do
  gzip -dc "engine/models/$name.gz" > "$res/$name"
done
swiftc -swift-version 5 -target arm64-apple-macosx15.0 -O -import-objc-header Bridge.h \
  main.swift TranscriptView.swift HistoryView.swift Capture.swift Recognizer.swift Transcript.swift Source.swift Archive.swift engine/target/release/libtinyasr.a \
  -o "$app/Contents/MacOS/Skryba"
# Remove linker debug records containing absolute paths to the build machine.
strip -S "$app/Contents/MacOS/Skryba"
if LC_ALL=C grep -aFq '/Users/' "$app/Contents/MacOS/Skryba"; then
  echo "Build contains a local user path" >&2
  exit 1
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
