# Caronte

![The Crossing — A gold terminal prompt above the Caronte wordmark. Charon steers a ferry toward a golden gateway, leaving a glowing teal wake.](docs/images/caronte-banner.webp)

**A native macOS terminal for local shells and SSH sessions.** Run checks, follow a log and inspect files side by side. Caronte uses Metal for GPU-accelerated rendering on supported Macs. Close the window and reopen it from the drawer to return to the same running shells.

[Caronte website](https://caronte.neural-harmonics.com/) · [Get started](docs/getting-started/README.md) · [User guides](docs/README.md) · [Shortcuts](docs/shortcuts/README.md) · [Build from source](docs/developer/README.md)

![Checks in a detached window with Git and three passing checks on the left, a green log pane above a file listing on the right](docs/images/workspace.png)

## Your first terminal

Caronte runs on macOS 26 or later. Local shells work without an AI provider or a separate Virgy installation.

1. Press **⌘N**, choose **This Mac**, select a folder and click **Create and open**.
2. Press **⌘D** to split right. Press **⇧⌘D** to split the focused pane down.
3. Choose **Detach** to move the whole terminal into its own window. Close the window and choose **Open** in the drawer to return to the same running panes.

**⌘W closes the window and leaves Caronte running.** Choose **Keep Running** if prompted. Use **⇧⌘W** to end the focused pane or **⌘Q** to quit Caronte.

## Start work from the drawer

![Local and Remote tabs above previews of Checks, Files and Logs and a Start action for SSH](docs/images/drawer.png)

Group related terminals, search by name or location, and put frequent destinations on the tab bar. A terminal linked to several groups still has one window. Use **Rows** to adjust preview size and **Workspace layout** to place the drawer at the side of your screen. Assign a global shortcut to bring it over another app.

**Start** launches a stopped local or SSH terminal in the background. **Open** brings the session into view, including any login prompt. For SSH, Caronte uses the Mac’s OpenSSH client and installs nothing on the server.

[Organize the drawer](docs/drawer/README.md) · [Configure SSH](docs/ssh/README.md) · [Save a startup command](docs/terminals/README.md)

## Keep context across windows

- **Arrange panes.** Drag dividers, focus a neighbor from the keyboard, or maximize a pane and restore the split. Each pane has its own shell, zoom and optional profile. [Panes and windows](docs/panes-and-windows/README.md)
- **Follow a command.** Search scrollback, expand tracked output, check elapsed time and exit status, or get a notification when a long local command finishes. [Command tracking](docs/command-tracking/README.md)
- **Control the lifetime of a session.** Keep shells running through an app relaunch, stop all panes of a terminal, or delete the saved entry. Caronte checks the affected sessions before stopping them. [Session management](docs/sessions/README.md)

![Four expanded command blocks show Git changes, file line counts and three passing checks](docs/images/command-blocks.png)

## Ask about the shell in front of you

Press **⌘I** to open Terminal Agent in the current pane. Ask NHAgent, Claude or Codex to explain selected text, inspect a failure or propose a command. Review the operation, allow it once, grant that capability for the pane’s agent session or deny it. Review and revoke grants in **Session permissions**.

![A scripted Terminal Agent request to run git status in the Checks pane](docs/images/agent-approval.png)

[Set up Terminal Agent](docs/terminal-agent/README.md) · [Review provider settings](docs/settings/README.md)

## Make different environments easy to recognize

Give monitoring panes a distinct color theme, set a larger font for a presentation, or change one terminal without changing the shared profile. Import an iTerm color file or connect a public Git repository. Choose a folder, preview its themes offline and install just the ones you like. Star favorites and use **Refresh** to update linked colors in running panes. The drawer has its own themes, materials, light and dark modes, row sizes and per-display layouts.

![Midnight, Evergreen and Paper in the theme browser, with a Midnight preview and ANSI palette](docs/images/color-themes.png)

[Profiles and themes](docs/profiles-and-themes/README.md) · [Settings](docs/settings/README.md) · [Troubleshooting and recovery](docs/troubleshooting/README.md)

## Build and run

Keep `caronte`, `nh-ui`, `terminal-kit` and `agent-providers` in the same parent directory. From `caronte`, use full Xcode with the Metal toolchain. Review the SwiftTerm build plugin in Xcode if prompted.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -scheme CaronteApp -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath build build
open build/Build/Products/Debug/Caronte.app
```

The [developer guide](docs/developer/README.md) covers package setup, verification and reproducing the screenshots.

## External software

- **Apple tools** — [Xcode](https://developer.apple.com/xcode/) with Swift and Metal builds the macOS 26+ app. The project uses the selected toolchain. [XcodeGen](https://github.com/yonaskolb/XcodeGen) is only needed to regenerate project definitions.
- **Local packages** — the sibling checkouts provide shared UI (`nh-ui`), shell sessions and the embedded tools server (`terminal-kit`), and provider integrations (`agent-providers`). Development builds use the local files. For a reproducible build, check out each revision from [Dependencies.lock](Dependencies.lock).
- **Terminal and rendering** — [SwiftTerm 1.21.0](https://github.com/migueldeicaza/SwiftTerm) emulates the terminal. [MarkdownUI 2.4.1](https://github.com/gonzalezreal/swift-markdown-ui) renders formatted content with [swift-cmark 0.9.0](https://github.com/swiftlang/swift-cmark) and [NetworkImage 6.0.1](https://github.com/gonzalezreal/NetworkImage). [ArgumentParser 1.8.2](https://github.com/apple/swift-argument-parser) supports command-line tooling. See the [Swift package lockfile](CaronteApp.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved).
- **Updates** — [Sparkle 2.11.1](https://github.com/sparkle-project/Sparkle) checks signed release feeds in configured builds.
- **Optional features** — macOS [OpenSSH](https://www.openssh.com/) handles SSH. [Git](https://git-scm.com/) fetches theme repositories. Terminal Agent includes NHAgent and also supports an installed, authenticated [Claude Code](https://code.claude.com/) or [Codex](https://github.com/openai/codex) CLI. These use installed versions.
- **Tests** — [Python 3](https://www.python.org/) runs fixtures. The loopback test also uses the system OpenSSH tools. See the [test instructions](docs/developer/README.md).

## License

Caronte is licensed under the [Apache License, Version 2.0](LICENSE) (`Apache-2.0`). Third-party software listed under [External software](#external-software) retains its own licenses.
