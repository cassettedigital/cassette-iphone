#!/bin/bash
# build.sh <repo> <derived-data> <spm> <log> : the speed check's build. Release, for the simulator,
# with the PERF_PROBE condition, which compiles in Amperfy/PerfProbe.swift and nothing else changes.
# Prints the built app's path on success.
set -u
REPO=$1; DD=$2; SPM=$3; LOG=$4
cd "$REPO" || exit 1
xcodebuild -project Amperfy.xcodeproj -scheme Amperfy -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -clonedSourcePackagesDirPath "$SPM" \
  CLANG_ENABLE_EXPLICIT_MODULES=NO SWIFT_ENABLE_EXPLICIT_MODULES=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) PERF_PROBE' \
  build > "$LOG" 2>&1
code=$?
if ! grep -q '\*\* BUILD SUCCEEDED \*\*' "$LOG"; then
  grep -E "error:" "$LOG" | sort -u | head -20 >&2
  echo "build failed (log: $LOG)" >&2
  exit 1
fi
echo "$DD/Build/Products/Release-iphonesimulator/Amperfy.app"
exit $code
