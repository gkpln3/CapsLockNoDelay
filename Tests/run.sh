#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/caps-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
sources=(CapsLockNoDelay/{AppDelegate,CapsLockManager,InputSourceManager,KeyboardMonitor,KeyboardPolicy}.swift)
xcrun swiftc -swift-version 5 -warnings-as-errors "${sources[@]}" Tests/main.swift -o "$work/tests"
"$work/tests"

mkdir -p "$work/home/Applications" "$work/other"
app="$work/home/Applications/CapsLockNoDelay.app"
refuses() {
    if HOME="$work/home" ./install.sh "$@" >"$work/log" 2>&1 || ! grep -q 'Refusing' "$work/log"; then
        cat "$work/log" >&2
        exit 1
    fi
}
refuses --unexpected
ln -s "$work/other" "$app"
refuses
[[ -L "$app" && -z "$(ls -A "$work/other")" ]]
unlink "$app"
mkdir "$app"
touch "$app/preserve"
refuses
[[ -f "$app/preserve" ]]
mv "$work/home/Applications" "$work/previous"
touch "$work/home/Applications"
refuses
unlink "$work/home/Applications"
ln -s "$work/other" "$work/home/Applications"
refuses
[[ -z "$(ls -A "$work/other")" ]]
TMPDIR=relative refuses --check
echo "Installer refusal checks passed"
