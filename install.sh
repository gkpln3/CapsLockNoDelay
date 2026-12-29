#!/bin/bash
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
umask 077
cd "$(dirname "$0")"

refuse() { echo "Refusing: $*" >&2; exit 1; }
[[ $# == 0 || ( $# == 1 && $1 == --check ) ]] || refuse "usage: ./install.sh [--check]"
[[ $EUID != 0 && $(uname -s) == Darwin ]] || refuse "run on macOS as your normal user"
[[ ${TMPDIR:-/tmp} == /* ]] || refuse "use an absolute temporary directory"
name=CapsLockNoDelay
identifier=gkpln3.CapsLockNoDelay
apps="$HOME/Applications"
dest="$apps/$name.app"
if [[ $# == 0 ]]; then
    [[ $HOME == /* && $HOME != / && -d $HOME && -O $HOME && ! -L $HOME ]] || refuse "invalid home"
    [[ ! -L $apps ]] || refuse "Applications is a symlink"
    [[ -e $apps ]] || mkdir "$apps"
    [[ -d $apps && -O $apps && -w $apps ]] || refuse "Applications must be a writable directory owned by you"
    directory=$(stat -f '%d:%i' "$apps")
    [[ ! -e $dest && ! -L $dest ]] || refuse "move the existing $dest aside first"
    if [[ -e /Applications/$name.app ]]; then
        echo "Leaving the system copy untouched. Quit it before opening the user copy."
    fi
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/caps-release.XXXXXXXX")
stage=
cleanup() {
    rm -rf "$work"
    if [[ -n $stage ]]; then rm -rf "$stage"; fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
project="$name.xcodeproj/project.pbxproj"
setting() {
    awk -v key="$1" '$1 == key && $2 == "=" {sub(/;$/, "", $3); print $3}' "$project" | sort -u
}
version=$(setting MARKETING_VERSION)
build=$(setting CURRENT_PROJECT_VERSION)
minimum=$(setting MACOSX_DEPLOYMENT_TARGET)
[[ $(setting PRODUCT_BUNDLE_IDENTIFIER) == "$identifier" && $version =~ ^[0-9]+(\.[0-9]+)+$ &&
   $build =~ ^[0-9]+$ && $minimum =~ ^[0-9]+\.[0-9]+$ ]] || refuse "unexpected project metadata"
arch=$(uname -m)
[[ $arch == arm64 || $arch == x86_64 ]] || refuse "unsupported architecture"
bundle="$work/$name.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" "$work/AppIcon.iconset"
echo "Building Release $version ($build) for $arch"
xcrun swiftc -swift-version 5 -O -whole-module-optimization \
    -target "$arch-apple-macos$minimum" -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    -module-cache-path "$work/modules" "$name"/*.swift -o "$contents/MacOS/$name"

info="$contents/Info.plist"
cp "$name/Info.plist" "$info"
set_info() { plutil -replace "$1" -string "$2" "$info"; }
set_info CFBundleDevelopmentRegion en
set_info CFBundleExecutable "$name"
set_info CFBundleName "$name"
set_info CFBundleIdentifier "$identifier"
set_info CFBundleIconFile AppIcon.icns
set_info CFBundlePackageType APPL
set_info CFBundleShortVersionString "$version"
set_info CFBundleVersion "$build"
set_info LSMinimumSystemVersion "$minimum"
icons="$name/Assets.xcassets/AppIcon.appiconset"
for index in {0..9}; do
    field() { plutil -extract "images.$index.$1" raw -o - "$icons/Contents.json"; }
    file=$(field filename)
    size=$(field size)
    scale=$(field scale)
    [[ $file != */* && $file == *.png && $size =~ ^[0-9]+x[0-9]+$ &&
       ( $scale == 1x || $scale == 2x ) ]] || refuse "invalid icon"
    suffix=
    if [[ $scale == 2x ]]; then suffix=@2x; fi
    cp "$icons/$file" "$work/AppIcon.iconset/icon_$size$suffix.png"
done
iconutil -c icns "$work/AppIcon.iconset" -o "$contents/Resources/AppIcon.icns"
codesign --sign - --entitlements "$name/$name.entitlements" "$bundle"

verify() {
    local plist="$1/Contents/Info.plist" binary="$1/Contents/MacOS/$name"
    plutil -lint "$plist"
    [[ -x $binary && ! -L $binary && -s $1/Contents/Resources/AppIcon.icns &&
       $(plutil -extract CFBundleIdentifier raw -o - "$plist") == "$identifier" &&
       $(plutil -extract CFBundleExecutable raw -o - "$plist") == "$name" &&
       $(plutil -extract CFBundleShortVersionString raw -o - "$plist") == "$version" &&
       $(plutil -extract CFBundleVersion raw -o - "$plist") == "$build" ]] || refuse "invalid bundle"
    codesign --verify --strict --verbose=2 "$1"
    cmp "$contents/MacOS/$name" "$binary"
}
verify "$bundle"
shasum -a 256 "$contents/MacOS/$name"
if [[ $# == 1 ]]; then exit 0; fi

cd -P "$apps"
[[ ! -L $apps && -O . && $(stat -f '%d:%i' .) == "$directory" ]] || refuse "Applications changed during build"
stage=$(mktemp -d ./.caps-install.XXXXXXXX)
ditto "$bundle" "$stage/$name.app"
verify "$stage/$name.app"
diff -qr "$bundle" "$stage/$name.app"
xcrun swift - "$stage/$name.app" "./$name.app" <<'SWIFT'
import Darwin
let args = CommandLine.arguments
guard renamex_np(args[1], args[2], UInt32(RENAME_EXCL)) == 0 else {
    perror("Exclusive install failed")
    exit(1)
}
SWIFT
verify "./$name.app"
echo "Installed $dest (ad hoc, not launched). To undo, move this copy to the Trash."
