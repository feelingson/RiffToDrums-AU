#!/bin/bash
# Installs a temporary AU only on an ephemeral GitHub-hosted runner.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${GITHUB_ACTIONS:-}" == true && "${RUNNER_ENVIRONMENT:-}" == github-hosted ]] || exit 2
root="$HOME/Library/Audio/Plug-Ins/Components"
mkdir -p "$root"
au="$root/RiffToDrums.component"
[[ ! -e "$au" ]] || exit 3
ditto -x -k dist/RiffToDrums-AU-arm64.zip "$root"
codesign --verify --strict "$au"
killall -u "$USER" AudioComponentRegistrar 2>/dev/null || true
for try in {1..12}; do
    auval -a > build/components.txt 2>&1 || true
    if grep -Eq 'aufx[[:space:]]+Rtds[[:space:]]+Rftd' build/components.txt; then break; fi
    sleep 2
done
auval -v aufx Rtds Rftd 2>&1 | tee build/auval.log
grep -q 'AU VALIDATION SUCCEEDED' build/auval.log
