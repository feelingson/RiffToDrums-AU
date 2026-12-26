#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
python3 Scripts/assemble.py build/Studio.html
node Tests/smoke.cjs build/Studio.html
"${CXX:-c++}" -std=c++20 Tests/session.cpp -o build/test-state
build/test-state
echo "PASS: processor state generation guard"
