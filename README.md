# Caronte for macOS

Caronte is a native macOS 14+ terminal. Its drawer organizes terminals and split layouts into groups. Open the same terminal from multiple groups to return to its existing pane. A local shell works without installing Virgy, Claude or Codex. Terminal Agent can use either installed CLI. The emulator is [upstream SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) 1.21.0.

## Build and run

Keep `caronte`, `nh-ui`, `terminal-kit` and `agent-providers` side by side. Use full Xcode with the Metal toolchain and Go 1.21 or newer. The checked-in project includes the helper targets from Terminal Kit. Run `xcodegen generate` after editing either XcodeGen definition. Review the pinned SwiftTerm build plugin if Xcode prompts for approval.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -scheme CaronteApp -configuration Debug -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Caronte.app
```

Use ⌘N to create a terminal and the plus button to create a group. Use the row menu to add shortcuts or link a terminal to a group. The global shortcut is initially unassigned. Use ⌘D or ⇧⌘D to split, ⌘F to search and ⌘I for Terminal Agent. Select the profile in each pane header. Open Settings to edit profiles, import iTerm colors, browse a public HTTPS Git theme repository and select provider executables. Choose a folder and save its collection for offline use. Forgetting the repository keeps installed themes. The SSH sheet requires an already trusted host and noninteractive key authentication. Connect installs or updates the remote helper under `~/.osx-assistant` on that host.

Closing the window leaves shells running. Use End Shell in the pane menu to stop work. On first launch Caronte imports an existing `workspace.json` under `~/Library/Application Support/Neural Harmonics/SwiftTerm` into `library.json`. It retains the source unchanged. Groups live in `groups.json` and private session records in `Sessions`. If loading fails, quit Caronte and back up the entire directory before restoring a known good copy of the affected file. Keep those records private. Appearance, window placement and CLI preferences use the `org.neuralharmonics.SwiftTerm` domain.

## Verify

After the Debug build, run `sh Tests/workspace.sh`. It exercises the actual app module with temporary sessions, scripted providers and the embedded MCP server. Checks include corrupt workspace preservation, live read-only previews, search, profile persistence, cross-pane approval isolation, remount and explicit shutdown.

Optional live checks require authenticated CLIs on PATH. Each asks the CLI to echo a disposable variable and read only that command’s result. They can use provider quota.

```sh
sh Tests/workspace.sh Claude
sh Tests/workspace.sh Codex
```
