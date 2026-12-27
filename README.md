# Caronte for macOS

Caronte is a native macOS 14+ terminal. Its drawer organizes terminals and split layouts into groups. Open the same terminal from multiple groups to return to its existing pane. A local shell works without installing Virgy, Claude or Codex. Terminal Agent can use either installed CLI. The emulator is [upstream SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) 1.21.0.

## Build and run

Keep `caronte`, `nh-ui`, `terminal-kit` and `agent-providers` side by side. Use full Xcode with the Metal toolchain for the build. The project embeds the local Terminal Kit daemon and MCP server. Run `xcodegen generate` after editing either XcodeGen definition. Review the pinned SwiftTerm build plugin if Xcode prompts for approval.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -scheme CaronteApp -configuration Debug -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Caronte.app
```

Use ⌘N to create a terminal and the plus button to create a group. The editor remembers its size and keeps unsaved changes available when a save fails. A matching host, folder and executable offers **Use existing** or **Create another**. Choosing the existing terminal preserves its startup command. New and existing terminals link to the group where you opened the editor.

Choose **Start** to run a local shell while staying on the shelf. **Open** brings that same shell into view. **Detach** moves the whole layout into a separate window. **Dock** brings it back. Use **Rows** in the drawer header to adjust row height and live previews for all groups. Double-click the drawer header to reset its placement. Center, Compact and both side positions have separate geometry on each display.

Use the row menu to add shortcuts or link a terminal to a group. The global shortcut is initially unassigned. Use ⌘D or ⇧⌘D to split, ⌘F to search and ⌘I for Terminal Agent. Select the profile in each pane header. Open Settings to edit profiles, import iTerm colors, browse a public HTTPS Git theme repository and select provider executables. Choose a folder and save its collection for offline use. Forgetting the repository keeps installed themes.

## SSH

Save an OpenSSH alias or `user@hostname` in Settings. Choose it in New Terminal. Leave the directory at `~` and the shell and startup command empty for a normal interactive login. Caronte runs `/usr/bin/ssh -tt -- destination` in a local PTY. OpenSSH handles configuration, host keys and authentication in the terminal. Caronte installs nothing on the server.

Enter an absolute remote directory manually if needed. An explicit directory, shell or startup command adds a quoted remote command that requires a POSIX-compatible login shell. Remote folder browsing and helper-based command tracking are unavailable. Existing host entries retain their identities and destinations. Caronte refuses to attach to an old helper-backed session and leaves it running.

The local daemon can keep SSH connected across window closure or **Keep Running** on quit. A broken connection ends this session. To keep remote work across network loss, run a multiplexer such as tmux on the server and reattach after reconnecting.

## Local data


Closing the window leaves shells running. Use End Shell in the pane menu to stop work. On first launch Caronte imports an existing `workspace.json` under `~/Library/Application Support/Neural Harmonics/SwiftTerm` into `library.json`. It retains the source unchanged. Groups live in `groups.json` and private session records in `Sessions`. If loading fails, quit Caronte and back up the entire directory before restoring a known good copy of the affected file. Keep those records private. Appearance, window placement and CLI preferences use the `org.neuralharmonics.SwiftTerm` domain.

## Verify

After the Debug build, run `python3 -B Tests/direct_ssh.py` for an isolated loopback login and bundle checks. Run `sh Tests/workspace.sh` for the desktop fixture. It exercises the actual app module with temporary sessions, scripted providers and the embedded MCP server. Checks include corrupt workspace preservation, live read-only previews, search, profile persistence, shortcut conflicts, cross-pane approval isolation, pending approval and draft preservation across docking, remount and explicit shutdown.

With both Debug builds available, run `python3 -B ../virgy/Tests/terminal_approval_isolation.py` to exercise simultaneous scripted decisions. The two fixture processes exchange only proposal IDs in a temporary directory. Neither decision may grant permissions or send input to the other shell.

Optional live checks require authenticated CLIs on PATH. Each asks the CLI to echo a disposable variable and read only that command’s result. They can use provider quota.

```sh
sh Tests/workspace.sh Claude
sh Tests/workspace.sh Codex
```
