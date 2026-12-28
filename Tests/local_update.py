"""Serve a signed Debug update on loopback using disposable Caronte copies."""
import argparse
from functools import partial
from http.server import HTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
import plistlib
import subprocess
import shutil
import tempfile
import threading
import uuid


def test_keys():
    swift = """
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString(), key.publicKey.rawRepresentation.base64EncodedString())
"""
    return subprocess.check_output(["xcrun", "swift", "-e", swift], text=True).split()


def copy_app(source, destination, identifier, public_key, url, build, probe=None):
    subprocess.run(["ditto", source, destination], check=True)
    if probe:
        shutil.copy2(probe, destination / "Contents/MacOS/Caronte")
    plist = destination / "Contents/Info.plist"
    info = plistlib.loads(plist.read_bytes())
    info.update(CFBundleIdentifier=identifier, CFBundleVersion=str(build),
                CFBundleShortVersionString=f"1.0.{build}", SUPublicEDKey=public_key,
                SUFeedURL=url, SUEnableAutomaticChecks=False, SUAllowsAutomaticUpdates=False,
                NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
    plist.write_bytes(plistlib.dumps(info))
    subprocess.run(["codesign", "--force", "--sign", "-", destination], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", destination], check=True)


def prepare(derived, root, url, probe=None):
    source = derived / "Build/Products/Debug/Caronte.app"
    signer = derived / "SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update"
    if not (source / "Contents/MacOS/Caronte.debug.dylib").is_file() or not signer.is_file():
        raise SystemExit("Build Caronte in Debug first and pass its DerivedData directory.")
    private_key, public_key = test_keys()
    identifier = "org.neuralharmonics.Caronte.UpdateTest." + uuid.uuid4().hex
    app = root / "Caronte.app"
    update = root / "next/Caronte.app"
    copy_app(source, app, identifier, public_key, url, 1, probe)
    copy_app(source, update, identifier, public_key, url, 2)

    def sign(path):
        return subprocess.check_output([signer, "--ed-key-file", "-", "-p", path],
                                       input=private_key + "\n", text=True).strip()

    archive = root / "feed/Caronte.zip"
    subprocess.run(["ditto", "-c", "-k", "--keepParent", update, archive], check=True)
    feed = archive.with_name("appcast.xml")
    feed.write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Caronte Debug</title>
    <sparkle:bundleIdentifier>{identifier}</sparkle:bundleIdentifier>
    <item>
      <title>Caronte Debug 1.0.2</title>
      <sparkle:version>2</sparkle:version>
      <sparkle:shortVersionString>1.0.2</sparkle:shortVersionString>
      <enclosure url="{url.rsplit('/', 1)[0]}/Caronte.zip" length="{archive.stat().st_size}"
                 type="application/octet-stream" sparkle:edSignature="{sign(archive)}"/>
    </item>
  </channel>
</rss>
""", encoding="utf-8")
    sign(feed)
    return app, identifier


def check(derived, root, server, url):
    tests = Path(__file__).resolve().parent
    probe = root / "probe"
    subprocess.run(["sh", tests / "compile.sh", derived, tests / "local_update.swift", probe], check=True)
    app, identifier = prepare(derived, root, url, probe)
    thread = threading.Thread(target=server.serve_forever)
    thread.start()
    try:
        subprocess.run([app / "Contents/MacOS/Caronte"], check=True, timeout=90)
        subprocess.run([probe, identifier, app], check=True, timeout=40)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        if info["CFBundleVersion"] != "2" or info["CFBundleIdentifier"] != identifier:
            raise SystemExit("Sparkle did not install the expected build")
        for path in ("Contents/MacOS/Caronte", "Contents/MacOS/Caronte.debug.dylib"):
            if (app / path).read_bytes() != (root / "next/Caronte.app" / path).read_bytes():
                raise SystemExit(f"Installed file differs from the signed update: {path}")
        print("PASS signed Sparkle update over loopback, build 1 to 2, installation and relaunch")
    finally:
        server.shutdown()
        thread.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("derived", type=Path, nargs="?", default=Path("build"))
    parser.add_argument("--check", action="store_true", help="Install and verify the update unattended")
    args = parser.parse_args()
    derived = args.derived.resolve()
    with tempfile.TemporaryDirectory(prefix="caronte-update-") as directory:
        root = Path(directory)
        pages = root / "feed"
        pages.mkdir()
        handler = partial(SimpleHTTPRequestHandler, directory=str(pages))
        with HTTPServer(("127.0.0.1", 0), handler) as server:
            url = f"http://127.0.0.1:{server.server_port}/appcast.xml"
            if args.check:
                check(derived, root, server, url)
                return
            app, _ = prepare(derived, root, url)
            print(f"Feed {url}\nOpen the test copy with open -n '{app}'", flush=True)
            print("Use Settings → Updates → Check for Updates. Quit the test copy before stopping the server.")
            try:
                server.serve_forever()
            except KeyboardInterrupt:
                pass


if __name__ == "__main__":
    main()
