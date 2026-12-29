#!/bin/sh
# The 16 knobs of the E16 without the app, the E16 or Resolve: the table and the step counting (Swift), the script (Python).
set -e
cd "$(dirname "$0")/.."
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
cp tests/e16_knobs_test.swift "$T/main.swift"
mkdir "$T/f"; cp tests/e16_faders_test.swift "$T/f/main.swift"
swiftc -swift-version 5 -o "$T/knobs" app/E16Knobs.swift app/E16Screen.swift app/E16Remote.swift "$T/main.swift" & A=$!
swiftc -swift-version 5 -o "$T/faders" app/E16Knobs.swift app/E16Faders.swift app/E16Screen.swift app/E16Remote.swift "$T/f/main.swift" & B=$!
wait $A; wait $B
"$T/knobs"
"$T/faders"
# knob 16 sends J K L only: no space bar and no scroll left on its way to Resolve
if grep -nE '"space"|SetCurrentTimecode|e16Frames|transport\.take' app/E16Clip.swift app/E16Knobs.swift scripts/e16_clip.py; then echo "FAIL  knob 16 still has the old way"; exit 1; fi
grep -q 'JKLModule.shared.send(' app/E16Clip.swift || { echo "FAIL  knob 16 does not use the J K L sender"; exit 1; }
python3 tests/test_e16_clip_script.py
