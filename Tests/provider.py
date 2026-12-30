#!/usr/bin/python3
"""Scripted Claude and Codex clients exercising the bundled MCP server."""
import json
import os
import subprocess
import sys

args = sys.argv[1:]
if "--mcp-config" in args:
    servers = json.loads(args[args.index("--mcp-config") + 1])["mcpServers"]
    assert list(servers) == ["terminal"] and args[args.index("--tools") + 1] == ""
    helper = servers["terminal"]["command"]
else:
    helper = json.loads(next(a.split("=", 1)[1] for a in args if a.startswith("mcp_servers.terminal.command=")))
    assert "shell_tool" in args and "--ignore-user-config" in args
assert os.environ["VIRGY_TERMINAL_CAPABILITY"] not in " ".join(args)
assert not {"OSA_CHAT_SOCKET", "VIRGY_DESIGN_SESSION", "OSA_MAIL_GRANT"}.intersection(os.environ)
with subprocess.Popen([helper], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as child:
    def call(method, **params):
        print(json.dumps(dict(jsonrpc="2.0", id=1, method=method, params=params)), file=child.stdin, flush=True)
        return json.loads(child.stdout.readline())["result"]

    call("initialize")
    assert len(call("tools/list")["tools"]) == 8
    assert call("tools/call", name="terminal_status", arguments=dict(pane="other"))["isError"]
    if os.environ.get("CARONTE_DOCS") or os.environ.get("CARONTE_CAPTURES"):
        call("tools/call", name="terminal_run", arguments=dict(
            command="git status --short --branch", purpose="Check the current branch and list uncommitted changes."))
        sys.exit(0)
    receipt = call("tools/call", name="terminal_run", arguments=dict(command="echo isolated", purpose="Check selected pane"))
    assert not receipt["isError"], receipt
    identifier = json.loads(receipt["content"][0]["text"])["command_id"]
    result = call("tools/call", name="terminal_read_result", arguments=dict(command_id=identifier, purpose="Verify output"))
    assert not result["isError"] and "isolated" in result["content"][0]["text"]
    print("Verified pane")
