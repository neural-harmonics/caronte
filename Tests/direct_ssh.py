"""Test the Caronte login arguments against an isolated, loopback-only sshd."""
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import uuid


def check(home):
    app = Path("build/Build/Products/Debug/Caronte.app/Contents").resolve()
    resources = app / "Resources/Remote"
    assert {p.name for p in resources.iterdir()} == {"integration"}
    env = dict(os.environ, HOME=str(home), CFFIXED_USER_HOME=str(home), TERMINAL_KIT_RECORDS=str(home))
    daemon = app / "MacOS/TerminalDaemon"
    legacy = dict(id=str(uuid.uuid4()), secret=uuid.uuid4().hex, title="Test", folder=str(home),
                  provider="Shell", terminalMode=True, standaloneShell=True, executable="",
                  remote=dict(id="osa1-" + "a" * 32, destination="virgy-mock.invalid", account="fixture",
                              platform="macOS", version="1", providers=[], removing=False))
    rejected = subprocess.run([daemon], input=json.dumps(legacy).encode(), env=env, timeout=5)
    assert rejected.returncode == 1 and not (home / legacy["id"]).exists()
    print("PASS Caronte bundle omits remote payloads and rejects helper-backed daemon requests")

    for key in ["user", "host"]:
        subprocess.run(["/usr/bin/ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", home / key], check=True)
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]
    (home / "known").write_text(f"[127.0.0.1]:{port} " + (home / "host.pub").read_text())
    (home / "server").write_text(f"""ListenAddress 127.0.0.1
Port {port}
PidFile {home}/sshd.pid
HostKey {home}/host
AuthorizedKeysFile {home}/user.pub
StrictModes no
AuthenticationMethods publickey
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
DisableForwarding yes
PermitUserRC no
ForceCommand test -z "$SSH_ORIGINAL_COMMAND" && echo DIRECT_LOGIN && exit 0
""")
    (home / "client").write_text(f"""Host caronte-loopback
    HostName 127.0.0.1
    Port {port}
    IdentityFile {home}/user
    IdentityAgent none
    IdentitiesOnly yes
    BatchMode yes
    StrictHostKeyChecking yes
    UserKnownHostsFile {home}/known
    ClearAllForwardings yes
""")
    # Use the actual app module and inject only an isolated OpenSSH config file.
    source = home / "arguments.swift"
    source.write_text('''import TerminalKit
import Foundation
let ssh = DirectSSH(destination:"caronte-loopback")
FileHandle.standardOutput.write(try JSONEncoder().encode(ssh.arguments(command:nil)))
''')
    binary = home / "arguments"
    subprocess.run(["xcrun", "swiftc", "-I", str(app.parents[1]), "-Xlinker", "-rpath", "-Xlinker",
                    str(app / "MacOS"), "-Xlinker", "-rpath", "-Xlinker", str(app / "Frameworks"),
                    str(app / "MacOS/Caronte.debug.dylib"), source, "-o", binary], check=True)
    args = json.loads(subprocess.check_output([binary], env=env))
    assert args == ["/usr/bin/ssh", "-tt", "--", "caronte-loopback"]
    server = subprocess.Popen(["/usr/sbin/sshd", "-D", "-e", "-f", home / "server"])
    try:
        time.sleep(0.5)
        assert server.poll() is None
        output = subprocess.check_output([args[0], "-F", home / "client", *args[1:]], env=env,
                                         stdin=subprocess.DEVNULL, timeout=10)
        assert b"DIRECT_LOGIN" in output
        print("PASS OpenSSH login with no remote command and temporary keys")
    finally:
        server.terminate()
        server.wait(timeout=5)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="caronte-ssh-") as tmp:
        check(Path(tmp))
