#!/bin/sh
# Run after building the Debug app. No user preferences or existing CLIs are needed.
set -eu
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
build=$(cd "${CARONTE_BUILD_DIR:-$PWD/build}" && pwd -P)
products="$build/Build/Products/Debug"
mac="$products/Caronte.app/Contents/MacOS"
work=$(mktemp -d /private/tmp/swiftterm-check.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
for name in TerminalDaemon TerminalTools; do ln -s "$mac/$name" "$work/$name"; done
ln -s "$products/SwiftTerm_SwiftTerm.bundle" "$work/SwiftTerm_SwiftTerm.bundle"
ln -s "$products/NeuralHarmonicsUI_NHContentUI.bundle" "$work/NeuralHarmonicsUI_NHContentUI.bundle"
source=Tests/workspace.swift
if [ "${1:-}" = website ] || [ "${1:-}" = docs ]; then
    [ "$#" -eq 1 ] || exit 64
    source=Tests/documentation.swift
    export BASH_SILENCE_DEPRECATION_WARNING=1
    if [ "$1" = docs ]; then
        export CARONTE_DOCS="${CARONTE_DOCS:-$PWD/build/documentation}"
        CARONTE_CAPTURES="$CARONTE_DOCS"
        mkdir -p "$CARONTE_CAPTURES"
    else
        unset CARONTE_DOCS
        mkdir -p "$PWD/build/website-captures"
        CARONTE_CAPTURES=$(mktemp -d "$PWD/build/website-captures/run.XXXXXXXX")
    fi
    export CARONTE_CAPTURES
    printf 'Captures: %s\n' "$CARONTE_CAPTURES"
    git rev-parse HEAD > "$CARONTE_CAPTURES/revision.txt"
    sh Tests/website-demo.sh "$work"
    shift
else
    unset CARONTE_DOCS
fi
sh Tests/compile.sh "$build" "$source" "$work/test"
if [ "${1:-}" = --foreground ] && [ "$source" = Tests/workspace.swift ]; then
    [ "$#" -eq 1 ] || exit 64
    shift
    # LaunchServices gives the UI fixture a foreground application identity.
    bundle="$work/WorkspaceTests.app"
    bin="$bundle/Contents/MacOS"
    mkdir -p "$bin" "$work/focus"
    cp "$work/test" "$bin/test"
    for name in TerminalDaemon TerminalTools SwiftTerm_SwiftTerm.bundle NeuralHarmonicsUI_NHContentUI.bundle; do
        ln -s "$work/$name" "$bin/$name"
    done
    cat > "$bundle/Contents/Info.plist" <<EOF
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>org.neuralharmonics.Caronte.WorkspaceTests.$(uuidgen)</string>
    <key>CFBundleExecutable</key><string>test</string>
    <key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
EOF
    open -nW --stdout "$work/stdout" --stderr "$work/stderr" \
        --env "HOME=$work/focus" \
        --env "CFFIXED_USER_HOME=$work/focus" --env "ZDOTDIR=$work/focus" \
        "$bundle" --args "$work/focus" -mode System --focus-only
    cat "$work/stdout"
    cat "$work/stderr" >&2
    # open -W reports the launch status, so require the fixture's completion marker.
    grep -Fxq 'PASS pinned foreground and keyboard focus' "$work/stdout"
    grep -Fxq 'PASS foreground fixture complete' "$work/stdout"
fi
case "${1:-}" in
    Claude|Codex)
        export SWIFTTERM_LIVE_PROVIDER="$1"
        SWIFTTERM_LIVE_PATH=$(command -v "$(echo "$1" | tr '[:upper:]' '[:lower:]')")
        export SWIFTTERM_LIVE_PATH ;;
    "") export HOME="$work" ;;
    *) exit 64 ;;
esac
export CFFIXED_USER_HOME="$work" ZDOTDIR="$work"
if [ "$source" = Tests/workspace.swift ] && [ -z "${1:-}" ]; then
    # Limit only the quit regression to one cooperative worker, in its own test home.
    mkdir "$work/quit-preview"
    LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 HOME="$work/quit-preview" \
        CFFIXED_USER_HOME="$work/quit-preview" ZDOTDIR="$work/quit-preview" \
        "$work/test" "$work/quit-preview" -mode System --quit-preview
fi
# NHUI falls back to the system scheme. Ignore any legacy "mode" stored by older test binaries.
"$work/test" "$work" -mode System
