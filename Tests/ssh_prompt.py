#!/usr/bin/python3
"""Check the launch contract, then simulate an SSH prompt inside the real PTY.
The independent direct_ssh.py fixture exercises OpenSSH with a loopback server.
"""
import json
import os
from pathlib import Path
import sys

home = Path(os.environ["CFFIXED_USER_HOME"])
record = json.load(sys.stdin)
assert home.resolve() in Path(os.environ["TERMINAL_KIT_RECORDS"]).resolve().parents
destination = record.pop("directSSH")
assert destination == {"destination": "demo.invalid", "directory": "~", "shell": ""}
assert record["executable"] == "/usr/bin/ssh" and not record["shellIntegration"]
assert not record.get("remote") and not record.get("startupCommand")
record.update(executable="/bin/bash", startupCommand="printf 'Password: '; read -r; exit 255")
# Pass only this test record through stdin. Never log the session secret.
read_fd, write_fd = os.pipe()
os.write(write_fd, json.dumps(record).encode())
os.close(write_fd)
os.dup2(read_fd, 0)
os.execv(home / "TerminalDaemon", ["TerminalDaemon"])
