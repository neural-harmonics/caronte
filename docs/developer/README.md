# Build, test and capture screenshots

Caronte is a native SwiftUI and AppKit app for macOS 26 or later. The Xcode project embeds two local tools from Terminal Kit. **TerminalDaemon** hosts shell sessions and **TerminalTools** provides the agent’s Model Context Protocol (MCP) interface. The separate `agent-providers/NHAgent` package builds the embedded `nh-agent` executable using the checked-in Swarm resolution. Direct SSH uses the Mac’s OpenSSH client.

## Build and run

Use full Xcode with the Metal toolchain and four sibling checkouts. The shared packages are local path dependencies.

```text
workspace/
├── caronte/
├── nh-ui/
├── terminal-kit/
└── agent-providers/
```

Run the following from `caronte`. The checked-in project is ready to build. Run `xcodegen generate` there after editing `project.yml` or the included `../terminal-kit/helpers.yml`. Review the pinned SwiftTerm plugin in Xcode if prompted.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -scheme CaronteApp -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Caronte.app
```

The project uses the Swift package versions in `CaronteApp.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`. The app bundle includes local integration scripts. The direct SSH build omits remote helper payloads.

## Run the isolated checks

Build Debug first. Leave the Mac’s graphical session available for the desktop checks. Use Python 3 and the system OpenSSH tools.

```sh
sh Tests/run.sh
```

- The loopback fixture uses temporary keys and a local SSH server to check a real login with no remote command. It also checks bundle contents and rejection of legacy helper requests.
- The desktop fixture uses the Debug app module, a temporary home, the bundled daemon and scripted providers. It covers library migration and recovery, drawer previews, splits, shortcuts, profile persistence, window sizing, agent permissions, shell lifetime and shutdown. Before pushing, run the full suite on an unlocked desktop. It launches an isolated foreground app and requires the pinned drawer to transfer keyboard focus to the detached terminal. The server runs the workspace tests with a logged-in macOS session that may be locked. It checks the pinned drawer level and the terminal first responder without requiring the app to be active.
- The automated update fixture runs `python3 -B Tests/local_update.py --check` to install a signed update on loopback, verify the installed app and confirm its relaunch.
- The desktop SSH check uses a simulated password prompt in a real local pseudo-terminal. It checks **Start**, duplicate prevention, **Open** on the same session, unavailable hosts and retry after exit. This check needs no real account.

With a sibling Virgy Debug build, `python3 -B ../virgy/Tests/terminal_approval_isolation.py` exercises simultaneous decisions in two apps. The fixtures exchange proposal IDs through a temporary directory. Approving one pane must leave the other untouched.

### Test a local update

On Apple silicon, run these commands from the Caronte checkout to prepare a disposable Debug installation.

```sh
../nh-deployment/nh build caronte
python3 Tests/local_update.py ../nh-deployment/.build/caronte
```

The script starts a loopback HTTP server on a free port. It creates two ad hoc signed app copies and signs the appcast and ZIP with a temporary Sparkle key. The test copy uses a separate bundle identifier and stores its workspace beside the app.

Run the printed `open -n` command in a second terminal. In **Settings → Updates**, check the prefilled URL and click **Check for Updates…**. Choose **Install Update** and **Install and Relaunch**. Confirm that Settings shows version 1.0.2 (2). Quit the test copy before pressing Control-C in the server terminal to remove the temporary directory.

For your own feed, set `SPARKLE_PUBLIC_KEY` when building Debug and enter the HTTP URL of a signed `appcast.xml` on `127.0.0.1` or `localhost`. Sign the archive with the matching key and use the app's bundle identifier in the feed. Debug checks run on demand. Release builds use the Stable and Beta feeds.

### Optional live provider checks

Only use these with authenticated CLIs on your path. They can consume provider quota. Each asks the provider to echo a disposable variable and read the result.

```sh
sh Tests/workspace.sh Claude
sh Tests/workspace.sh Codex
```

## Reproduce the documentation screenshots

```sh
sh Tests/workspace.sh docs
```

Run this in a graphical session on macOS 26 or later. For a hub build, set `CARONTE_BUILD_DIR=../nh-deployment/.build/caronte`. The guides and website share [one capture fixture](../../Tests/documentation.swift) and [a disposable shell workspace](../../Tests/website-demo.sh). The docs run exercises the first-close sheet and selects a live pane from the expanded drawer. It captures the sheet, the expanded status and Sessions settings. It also adds the terminal editor, pane menu, host settings, light appearance, compact theme browser and repository sheet. It writes to `build/documentation/` unless you set `CARONTE_DOCS`. The default run contacts neither an SSH host nor an AI provider.

To include the Git example, run `CARONTE_THEME_EXAMPLE=1 sh Tests/workspace.sh docs`. This opt-in run connects to the public iTerm2 Color Schemes repository in the disposable workspace. It captures the folder picker in place of the empty URL form. Available folders and counts depend on the repository revision.

Review the captures at full size, especially pane boundaries, text, the popup menu and the absence of personal information. Copy the reviewed images into `docs/images/` with their existing names. The separate `CARONTE_CAPTURE_DIR` variable on the regular desktop test records diagnostic views for layout checks.

### Capture the website

Use a graphical session on macOS 26 or later. After a Debug build, run `sh Tests/workspace.sh website` from the Caronte checkout. For a hub build, use:

```sh
CARONTE_BUILD_DIR=../nh-deployment/.build/caronte sh Tests/workspace.sh website
```

The fixture creates disposable Checks, Files and Logs directories. It runs local commands in the app, verifies Metal in the visible panes and uses ScreenCaptureKit to photograph its own windows. The agent approval uses the scripted provider. The SSH screens show a saved localhost destination before login.

Each run writes native PNGs, a contact sheet, a log, the app revision and `details.json` under `build/website-captures/`. Review the full-size PNGs before copying the selected files to the website. Copy `details.json` with the images so the scroll animation can reveal the command block and approval panel using their measured positions.

## Continuous integration and tagged releases

The [Caronte workflow](../../.github/workflows/release.yml) runs on pushes to `main`, pull requests and manual branch runs. It builds Debug, runs `sh Tests/run.sh --ci` and compiles Release. Only a valid version tag push packages and uploads the app for publication.

After pushing the app and lock, preview a tag from nh-deployment with `./nh tag caronte v1.0.0-beta.1 --push --dry-run`. Remove `--dry-run` only for an authorized release. A private checkout publishes a private arm64 ZIP and SHA256SUMS with updates disabled.

For public Caronte, the tag starts the build, creates a draft in Caronte Releases and automatically dispatches the private hub for signing and notarization. The hub publishes the DMG and checksums in that same release and updates Caronte's signed Sparkle feeds. Beta tags reach users who choose Beta in Settings. Stable tags reach both channels. To promote a tested DMG, tag its original commit with `--from-beta v1.0.0-beta.1`. Clients already on the promoted build keep their installation.

## Reuse the guides on a website

Start with `docs/README.md`. Each topic lives in a directory with its own `README.md`, a single page title and relative links. Images live in `docs/images/` and have descriptive alt text. Keep this tree together when moving the content.

Use a Markdown renderer with table support. If your site maps each README to a directory URL, rewrite links to those pages during the build. Keep image paths relative to their pages. Scale images to the content width and let long code samples scroll horizontally on small screens.

[User guide index](../README.md) · [First terminal](../getting-started/README.md)
