#!/bin/bash
# Make the installer on macOS. Usage: bash package.sh [FOLDER]
set -euo pipefail
umask 022
out=${1:-.}
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root=$work/root
bash build.sh "$root/Applications"
chmod 775 "$root/Applications" # as it is on every Mac
pkgbuild --analyze --root "$root" "$work/parts.plist"
# Otherwise the installer replaces a copy in another folder and leaves this one out.
plutil -replace 0.BundleIsRelocatable -bool NO "$work/parts.plist"
plutil -replace 1.BundleIsRelocatable -bool NO "$work/parts.plist"
pkgbuild --root "$root" --component-plist "$work/parts.plist" --identifier local.screenpad.workspace.pkg --version 0.1.0 --ownership recommended "$work/part.pkg"
cat > "$work/distribution.xml" <<'XML'
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>ScreenPad Workspace and Fan Control</title>
    <options customize="never" require-scripts="false" hostArchitectures="x86_64"/>
    <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <volume-check><allowed-os-versions><os-version min="12.0"/></allowed-os-versions></volume-check>
    <choices-outline><line choice="all"/></choices-outline>
    <choice id="all"><pkg-ref id="local.screenpad.workspace.pkg"/></choice>
    <pkg-ref id="local.screenpad.workspace.pkg"><must-close><app id="local.screenpad.workspace"/><app id="local.ux582.fancontrol"/></must-close>part.pkg</pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$work/distribution.xml" --package-path "$work" "$out/ScreenPadWorkspace-0.1.0.pkg"
