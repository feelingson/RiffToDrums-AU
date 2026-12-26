#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    echo "Use a native Apple Silicon macOS shell or GitHub Actions (macos-15)." >&2; exit 1
fi
cmake -S . -B build -G "Unix Makefiles" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 "$@"
cmake --build build --config Release --target RiffToDrums_AU --parallel "${JOBS:-2}"
au="build/RiffToDrums_artefacts/Release/AU/RiffToDrums.component"
exe="$au/Contents/MacOS/RiffToDrums"
test -x "$exe"
lipo "$BINARY" -verify_arch arm64
plutil -lint "$au/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$au"
codesign --verify --strict --verbose=2 "$au"
mkdir -p dist
ditto -c -k --keepParent "$au" dist/RiffToDrums-AU-arm64.zip
(cd dist && shasum -a 256 RiffToDrums-AU-arm64.zip > SHA256SUMS.txt)
