# Command tracking

With shell integration enabled, Caronte can follow the current working directory and group recent local commands with their results. This lets you check a test run after other output has scrolled past.

![Four commands with their status, duration and start time above each result](../images/command-blocks.png)

## Try a command block

1. Open **Settings → Terminal → Defaults**. Enable command tracking and **Show command blocks**.
2. Create a new local Bash, Zsh or Fish terminal. For an existing terminal, check **Track commands and working directory** in **Edit Terminal…**. Start a fresh shell when changing shell integration, after saving any work.
3. Run `printf 'build complete\n'`. The newest result opens above the prompt. Use the chevron to close it or reopen it.
4. Run `seq 1 1500` and then `pwd`. Both results stay open above the prompt. Scroll up to read earlier lines. The command header stays at the top until the next header pushes it away. Select **↓ Latest** to follow the end again.
5. Run another long command. Results that move entirely above the pane fold into compact headers, including results you reopened. Scroll up to see them and click a header to reopen its output. Newer results below the pane stay open. Right-click any header for **Collapse All** or **Expand All**.

In **Edit Terminal…**, switch **Command blocks** on or off and choose **Save**. The change applies immediately to every tracked pane in this terminal, including panes with their own profiles. Reset the switch to follow each pane’s profile again. The preview uses sample results and runs no commands.

The pane keeps complete commands in chronological order within its profile’s scrollback limit. Folding output changes the scrollbar without freeing history. If the newest result exceeds the limit, Caronte keeps its last lines. A green check means success. A failed command shows its exit code. Interactive programs use the live terminal grid.

History stays in memory by default. **Settings → Terminal → Defaults → Cache large command outputs on disk** lets Caronte move large results into encrypted temporary files. Turning it off brings cached output back into memory. The cache ends with the session or the app. After a relaunch, the daemon can replay up to 24 recent commands with limited text.

## Use the result

Hover over a command header or right-click it for actions.

- **Explain** attaches the result to [Terminal Agent](../terminal-agent/README.md).
- **Copy** puts the command and output together on the clipboard. Select text in the result to copy a smaller excerpt.
- **Run again** immediately executes the command in the current shell. Check the current directory and any side effects first. The button requires control of the pane, a ready prompt and an idle agent.

Use **⌘F** to search terminal scrollback, including when a block is marked **Partial output**. **⌘G** and **⇧⌘G** move through matches. A restored session may have only the saved text of earlier commands.

## Get a completion notification

Enable **Notify when background commands finish** on the local terminal and allow notifications in macOS. Run `sleep 12` and switch to another app. Caronte can notify you when a tracked command finishes after more than ten seconds while Caronte is inactive.

## If blocks are missing

Tracking and notification defaults apply to newly created local terminals. Existing terminals keep their own integration settings. The global block display setting can be overridden by a profile or a terminal. Verify the active pane’s profile. Direct SSH sessions do not provide these tracked results.

[Profile inheritance](../profiles-and-themes/README.md) · [Saved terminals](../terminals/README.md) · [All guides](../README.md)
