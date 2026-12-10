#!/bin/bash
# Builds tools/live-prompts/mac_prompts.json: the Mac app's exact answer requests for the live model test (see live-prompts/main.swift).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/InterviewCopilot/InterviewCopilot/Models"
BUILD="$(mktemp -d /private/tmp/replysis-live-prompts.XXXXXX)"
trap 'rm -rf "$BUILD"' EXIT
# The same model files the regression build compiles (its first swiftc line).
FILES=$(grep -m1 -A1 '^xcrun swiftc' "$ROOT/tools/run-regressions.sh" | tail -1 | grep -o '"\$SRC/[A-Za-z]*\.swift"' | tr -d '"' | sed "s#\\\$SRC#$SRC#")
xcrun swiftc -module-cache-path "$BUILD/cache" $FILES "$ROOT/tools/live-prompts/main.swift" -o "$BUILD/dump"
"$BUILD/dump" "$ROOT/tools/live-prompts/mac_prompts.json"
