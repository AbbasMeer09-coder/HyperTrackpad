#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT="$ROOT_DIR/.build/hypertrack-smoke-runner"

mkdir -p "$ROOT_DIR/.build"
swiftc -parse-as-library \
    "$ROOT_DIR/Sources/HyperTrackpad/Core/UserCustomization.swift" \
    "$ROOT_DIR/Sources/HyperTrackpad/Core/TrackpadCoordinateConverter.swift" \
    "$ROOT_DIR/Sources/HyperTrackpad/Core/SystemController.swift" \
    "$ROOT_DIR/Sources/HyperTrackpad/Gestures/DollarOneRecognizer.swift" \
    "$ROOT_DIR/Tests/SmokeRunner.swift" \
    -framework AppKit \
    -framework CoreGraphics \
    -framework CoreAudio \
    -framework AudioToolbox \
    -framework ApplicationServices \
    -o "$OUTPUT"

"$OUTPUT"
