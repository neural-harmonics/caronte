#!/bin/sh
# Run after building the Debug app. No user preferences or existing CLIs are needed.
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
products="$PWD/build/Build/Products/Debug"
mac="$products/Caronte.app/Contents/MacOS"
work=$(mktemp -d /private/tmp/swiftterm-check.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
for name in TerminalDaemon TerminalTools; do ln -s "$mac/$name" "$work/$name"; done
ln -s "$products/SwiftTerm_SwiftTerm.bundle" "$work/SwiftTerm_SwiftTerm.bundle"
ln -s "$products/NeuralHarmonicsUI_NHContentUI.bundle" "$work/NeuralHarmonicsUI_NHContentUI.bundle"
cmark="$PWD/build/SourcePackages/checkouts/swift-cmark"
source=Tests/workspace.swift
if [ "${1:-}" = docs ]; then
    [ "$#" -eq 1 ] || exit 64
    source=Tests/documentation.swift
    export CARONTE_DOCS="${CARONTE_DOCS:-$PWD/build/documentation}"
    shift
else
    unset CARONTE_DOCS
fi
xcrun swiftc -F "$products" -Xlinker -rpath -Xlinker "$mac/../Frameworks" -I "$products" -Xcc "-I$cmark/src/include" -Xcc "-fmodule-map-file=$cmark/src/include/module.modulemap" -Xcc "-fmodule-map-file=$cmark/extensions/include/module.modulemap" -Xlinker -rpath -Xlinker "$mac" "$mac/Caronte.debug.dylib" "$source" -o "$work/test"
case "${1:-}" in
    Claude|Codex)
        export SWIFTTERM_LIVE_PROVIDER="$1"
        SWIFTTERM_LIVE_PATH=$(command -v "$(echo "$1" | tr '[:upper:]' '[:lower:]')")
        export SWIFTTERM_LIVE_PATH ;;
    "") export HOME="$work" ;;
    *) exit 64 ;;
esac
export CFFIXED_USER_HOME="$work" ZDOTDIR="$work"
# NHUI falls back to the system scheme. Ignore any legacy "mode" stored by older test binaries.
"$work/test" "$work" -mode System
