#!/bin/sh
# End-to-end test: imports real Kitchen files into this project with the add-on and checks the result.
# Copy tests/samples.example.json to tests/samples.json and fill in the paths first.
# Programs set in "programs" are used instead of the installed ones (for testing a Kitchen Suite checkout).
# Needs Godot 4.2+ ("godot" on PATH, or GODOT=/path/to/godot) and FFmpeg. On a server without a screen, run it with xvfb-run.
set -e
cd "$(dirname "$0")/.."
rm -rf kitchen tests/result.txt
KEI_TEST=res://tests/run_tests.gd "${GODOT:-godot}" --headless --editor --path . || true
cat tests/result.txt 2>/dev/null || { echo "The test did not finish."; exit 1; }
grep -q PASSED tests/result.txt
