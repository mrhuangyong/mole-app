#!/bin/bash
# Capture real `mo` outputs into Tests/MoleKitTests/Fixtures for parser tests.
set -euo pipefail
cd "$(dirname "$0")/.."
FIX=Tests/MoleKitTests/Fixtures
mkdir -p "$FIX"

MO="$(command -v mo || true)"
if [ -z "$MO" ]; then echo "mo not found; skipping capture"; exit 0; fi

mo status --json > "$FIX/status.json" 2>/dev/null || true
mo status --watch --interval 1s 2>/dev/null | head -2 > "$FIX/status.ndjson" || true
mo uninstall --list > "$FIX/apps.json" 2>/dev/null || true
mo history --json > "$FIX/history.json" 2>/dev/null || true
mo clean --dry-run > "$FIX/clean-dry.txt" 2>/dev/null || true
cp "$HOME/.config/mole/clean-list.txt" "$FIX/clean-list.txt" 2>/dev/null || true

# A tiny analyze fixture so tests don't depend on the user's disk.
mkdir -p /tmp/mole-fixture-dir
dd if=/dev/zero of=/tmp/mole-fixture-dir/big.bin bs=1m count=5 2>/dev/null
echo hello > /tmp/mole-fixture-dir/small.txt
mo analyze --json /tmp/mole-fixture-dir > "$FIX/analyze.json" 2>/dev/null || true
rm -rf /tmp/mole-fixture-dir

echo "fixtures captured in $FIX"
ls -la "$FIX"