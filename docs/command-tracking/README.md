# Command tracking

With shell integration enabled, Caronte can follow the current working directory and group recent local commands with their results. This lets you check a test run after other output has scrolled past.

![An expanded command block showing three passing checks, exit code zero and actions to explain, copy or rerun the command](../images/command-blocks.png)

## Try a command block

1. Open **Settings → Terminal → Defaults**. Enable command tracking and **Show command blocks**.
2. Create a new local Bash, Zsh or Fish terminal. For an existing terminal, check **Track commands and working directory** in **Edit Terminal…**. Start a fresh shell when changing shell integration, after saving any work.
3. Run `printf 'build complete\n'`. When the prompt returns, expand the result below the terminal.
4. Read the command, captured output, elapsed time and exit code. An exit code of zero usually means the command succeeded.

## Use the result

- **Explain** attaches the result to [Terminal Agent](../terminal-agent/README.md).
- **Copy** puts the command and output together on the clipboard. Select text in the result to copy a smaller excerpt.
- **Run again** immediately executes the command in the current shell. Check the current directory and any side effects first. The button requires control of the pane, a ready prompt and an idle agent.

Use **⌘F** to search terminal scrollback independently of command blocks. **⌘G** and **⇧⌘G** move through matches.

## Get a completion notification

Enable **Notify when background commands finish** on the local terminal and allow notifications in macOS. Run `sleep 12` and switch to another app. Caronte can notify you when a tracked command finishes after more than ten seconds while Caronte is inactive.

## If blocks are missing

Tracking and notification defaults apply to newly created local terminals. Existing terminals keep their own integration settings. The global block display setting can be overridden by a profile or a terminal. Verify the active pane’s profile. Direct SSH sessions do not provide these tracked results.

[Profile inheritance](../profiles-and-themes/README.md) · [Saved terminals](../terminals/README.md) · [All guides](../README.md)
