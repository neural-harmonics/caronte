#!/bin/sh
# Run from the Caronte checkout after building Debug into ./build.
set -eu
case "$#:${1:-}" in
    0:) set -- --foreground ;;
    1:--ci) set -- ;;
    *) echo 'usage: sh Tests/run.sh [--ci]' >&2; exit 64 ;;
esac
python3 -B Tests/direct_ssh.py
sh Tests/workspace.sh "$@"
python3 -B Tests/local_update.py --check
