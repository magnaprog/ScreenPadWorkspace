#!/bin/bash
# Build both apps on the laptop. Usage: bash build.sh [FOLDER]. The default is ~/Applications. Earlier builds there are replaced.
# For UX481, use bash build.sh --ux481 [NEW-FOLDER]. This does not install either app.
set -euo pipefail
if [[ ${1:-} == --ux481 ]]; then
    shift
    export SCREENPAD_UX481=1
    out=${1:-"$PWD/UX481-build"}
    mkdir -- "$out"
else
    export SCREENPAD_UX481=0
    out=${1:-$HOME/Applications}
    mkdir -p "$out"
fi
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
options=(--build-system native -c release --triple x86_64-apple-macosx12.0 --scratch-path "$work/build")
xcrun swiftc -swift-version 5 -parse-as-library Icon.swift -o "$work/DrawIcon"

bundle() { # name of the app, program, Info.plist, icon
    local contents="$work/$1.app/Contents"
    xcrun swift build "${options[@]}" --product "$2"
    mkdir -p "$contents/MacOS" "$contents/Resources" "$work/$4.iconset"
    cp "$(xcrun swift build "${options[@]}" --show-bin-path)/$2" "$contents/MacOS/"
    cp "$3" "$contents/Info.plist"
    cp LICENSE "$contents/Resources/"
    if [[ $SCREENPAD_UX481 == 1 ]]; then
        plutil -replace CFBundleIdentifier -string local.ux481.screenpad.workspace "$contents/Info.plist"
        plutil -replace CFBundleDisplayName -string 'ScreenPad Workspace (UX481)' "$contents/Info.plist"
    fi
    "$work/DrawIcon" "$work/$4.iconset"
    iconutil -c icns -o "$contents/Resources/$4.icns" "$work/$4.iconset"
    codesign --force --sign - "$work/$1.app"
    if [[ $SCREENPAD_UX481 == 0 ]]; then rm -rf "${out:?}/$1.app"; fi
    mv "$work/$1.app" "$out/"
    echo "Built $out/$1.app"
}
if [[ $SCREENPAD_UX481 == 1 ]]; then
    bundle ScreenPadWorkspace-UX481 ScreenPadWorkspace Packaging/Info.plist Workspace
    xcrun swift build "${options[@]}" --product NotebookStatus
    cp "$(xcrun swift build "${options[@]}" --show-bin-path)/NotebookStatus" "$out/NotebookStatus"
    codesign --force --sign - "$out/NotebookStatus"
else
    bundle ScreenPadWorkspace ScreenPadWorkspace Packaging/Info.plist Workspace
    bundle 'Fan Control' FanControl Packaging/FanControl.plist FanControl
fi
