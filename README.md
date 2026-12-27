# SwiftTerm for macOS

SwiftTerm is a native macOS 14+ terminal. Its single workspace remembers the split tree, focused pane, shell IDs and profiles. A local shell works without installing Virgy, Claude or Codex. Terminal Agent can use either installed CLI. The emulator is [upstream SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) 1.21.0.

## Build and run

Keep `SwiftTerm`, `terminal-kit` and `agent-providers` side by side. Use full Xcode with the Metal toolchain and Go 1.21 or newer. The checked-in project includes the helper targets from Terminal Kit. Run `xcodegen generate` after editing either XcodeGen definition. Review the pinned SwiftTerm build plugin if Xcode prompts for approval.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -scheme SwiftTermApp -configuration Debug -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/SwiftTerm.app
```

Use ⌘D or ⇧⌘D to split, ⌘F to search and ⌘I for Terminal Agent. Select the profile in each pane header. Open Settings to edit profiles, import iTerm colors and select provider executables. The SSH sheet requires an already trusted host and noninteractive key authentication. Connect installs or updates the remote helper under `~/.osx-assistant` on that host.

Closing the window leaves shells running. Use End Shell in the pane menu to stop work. The application stores its layout in `~/Library/Application Support/Neural Harmonics/SwiftTerm/workspace.json` and private session records under the adjacent `Sessions` directory. Keep those records private. Appearance, window placement and CLI preferences use the `org.neuralharmonics.SwiftTerm` domain.

## Verify

After the Debug build, run `sh Tests/workspace.sh`. It exercises the actual app module with temporary sessions, scripted providers and the embedded MCP server. Checks include corrupt workspace preservation, live read-only previews, search, profile persistence, cross-pane approval isolation, remount and explicit shutdown.

Optional live checks require authenticated CLIs on PATH. Each asks the CLI to echo a disposable variable and read only that command’s result. They can use provider quota.

```sh
sh Tests/workspace.sh Claude
sh Tests/workspace.sh Codex
```
