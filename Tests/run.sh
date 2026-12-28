#!/bin/sh
# Run from the Caronte checkout after building Debug into ./build.
set -eu
python3 -B Tests/direct_ssh.py
sh Tests/workspace.sh
python3 -B Tests/local_update.py --check
