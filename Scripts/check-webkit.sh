#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
python3 Scripts/assemble.py build/Studio.html
xcrun clang++ -std=c++20 -fobjc-arc -mmacosx-version-min=15.0 \
  Source/MacView.mm Tests/WebKit.mm -framework AppKit -framework WebKit \
  -framework UniformTypeIdentifiers -framework QuartzCore -o build/test-webkit
build/test-webkit build/Studio.html
