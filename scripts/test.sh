#!/bin/zsh
# Runs each test target separately. With only the Command Line Tools installed, the Swift
# Testing macro plugin occasionally fails to load when several targets compile in parallel
# ("plugin for module 'TestingMacros' not found"); that is retried, real failures are not.
set -uo pipefail
cd "$(dirname "$0")/.."
rc=0
for target in XM5DSPTests XM5CoreTests XM5MusicTests XM5ControlTests; do
  for attempt in 1 2 3 4 5; do
    out=$(swift test --filter "$target" 2>&1)
    if ! print -r -- "$out" | grep -q "plugin for module"; then break; fi
  done
  summary=$(print -r -- "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E "Test run with" | tail -1)
  print -r -- "$target: ${summary:-no summary (see output below)}"
  if print -r -- "$out" | grep -qE "✘|error:"; then
    print -r -- "$out" | sed 's/\x1b\[[0-9;]*m//g' | grep -E "✘|error:" | head -30
    rc=1
  fi
done
exit $rc
