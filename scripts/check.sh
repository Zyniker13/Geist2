#!/bin/bash
# The gate: exactly what CI runs. Must pass before every push.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> build"
swift build

echo "==> test"
swift test

echo "==> regenerate tables and check for differences"
python3 scripts/generate-collation-tables.py
git diff --exit-code -- Sources/UnicodeCollation/GeneratedDUCET.swift

echo "==> OK"