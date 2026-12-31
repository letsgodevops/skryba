#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
say -v Zosia -o build/proba.wav --data-format=LEI16@16000 "Dzień dobry. To jest krótki test rozpoznawania mowy w języku polskim. Dzisiaj w Warszawie świeci słońce."
say -v Samantha -o build/english.wav --data-format=LEI16@16000 "Good morning. This is a short test of speech recognition in English. Today the sun is shining in London."
say -v Anna -o build/german.wav --data-format=LEI16@16000 "Guten Morgen. Heute besprechen wir die nächsten Schritte für unser Projekt. Das nächste Treffen findet am Freitag in Berlin statt."
swiftc -swift-version 5 -import-objc-header Bridge.h Test.swift Capture.swift TranscriptView.swift Recognizer.swift Transcript.swift Source.swift Archive.swift engine/target/release/libtinyasr.a -o build/test
build/test
