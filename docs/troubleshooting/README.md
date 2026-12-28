# Troubleshooting and data recovery

## A terminal has no Start action

Look at the status first. **Open** returns to an existing session, including one waiting for login. A split terminal can show a count of its live panes. **Stopping…** means a stop or delete is in progress. For **SSH unavailable**, go to **Settings → SSH Hosts → Hosts** and restore the destination.

## SSH says Running but I have no prompt

Choose **Open** to see what OpenSSH is waiting for. Check for a host-key question, passphrase or verification code. If the process exits immediately, check the alias in your Mac’s SSH configuration and try the default remote directory `~` with an empty shell and startup command. Test custom remote paths only after a normal login works.

Older helper-backed sessions cannot attach to direct SSH. Caronte leaves those sessions running. Use their original client to finish work before opening a fresh direct session.

## The pane closes as soon as it starts

Choose **Edit Terminal…** and inspect **Startup command**. The pane ends when that command exits. Clear it to get an interactive prompt, then run the command manually to see its output. Check that the directory and executable exist on the chosen host.

## Stop, Delete or End Sessions reports an unreachable pane

Check the terminal name and identifier in the message. Caronte skips shells that already exited. When the initial check cannot verify a live session, it keeps the others running. Cancel, reopen the affected terminal and try again. If stopping already began, review the remaining sessions. **Keep Running & Quit** lets you leave without retrying.

## Command blocks or notifications are missing

Check the terminal’s own tracking preference, use a supported local shell and review the active profile’s block setting. For notifications, allow Caronte in macOS and switch to another app before a command lasting more than ten seconds completes. See [Command tracking](../command-tracking/README.md).

## Terminal Agent cannot run a command

Check the selected executable in **Settings → Providers**, sign in through the CLI and connect the pane. Finish pending input or authentication yourself. For a tracked local command, wait for a ready prompt. If a shell restart is offered, save your work first. To inspect a remote error, attach only the relevant selection.

## A window is hard to find

Use the menu bar terminal icon to show the drawer. Choose **Current display** under **Application → Drawer** and double-click the drawer header to reset placement. Settings and the terminal editors keep their own saved frames.

## The library is unavailable

Caronte stores local data under `~/Library/Application Support/Neural Harmonics/SwiftTerm/`. In Finder, use **Go → Go to Folder…** to reach it.

1. Quit Caronte, preserving any running sessions you need.
2. Back up the entire directory privately before replacing any files.
3. Restore the affected file from a known good backup. Keep library and group data from the same snapshot when restoring both.
4. Reopen Caronte and check terminal names, group links and saved hosts before starting work.

| Item | Contents |
| --- | --- |
| `library.json` | Saved terminals, pane layouts, hosts, profiles and theme data |
| `groups.json` | Drawer groups, tabs and links |
| `Sessions` | Private records used to reconnect to running shells |
| `workspace.json` | Earlier workspace data retained when Caronte imports it |
| `.pre-v2` backups | Original files preserved during conversion of older split layouts |

During layout migration the first pane becomes the saved terminal. Group links and pinned tabs follow that entry. Preferences for appearance, placement and provider paths use the `org.neuralharmonics.SwiftTerm` domain.

Keep session records private. Avoid deleting them to clear a status or publishing them with a bug report. A backup of a session record cannot revive an exited shell.

[Session management](../sessions/README.md) · [SSH hosts](../ssh/README.md) · [All guides](../README.md)
