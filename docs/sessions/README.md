# Session management

A saved terminal holds launch settings. A session is a live shell managed on your Mac. Closing a window can leave that shell running. Ending the shell discards its live state.

## Choose what to keep

| Action | Effect |
| --- | --- |
| Back, hide the drawer or close a detached window | Leave the shells running. Open the row to return. |
| **Close Pane** or type `exit` | End one shell. Keep the other panes and the saved entry. |
| **Stop Terminal…** | End every pane in the terminal. Keep the entry, group memberships and tab shortcut. |
| **Delete Terminal…** | End its panes and remove the saved entry, group links and tab shortcut. |
| Quit with **Keep Running** | Leave live sessions available for Caronte to reconnect after relaunch. |
| Quit with **End Sessions** | End all reachable sessions after checking the entire library. Keep saved terminals. |

## Return to a running layout

Reopen a terminal from any group. Caronte restores the surviving panes, their split proportions and focus. After every shell exits, the next **Open** starts one fresh pane. A saved entry cannot recreate the memory of a finished process.

![The Checks row shows three running panes after the detached window closes](../images/running.png)

The local daemon can outlive the app. A Mac restart ends local processes. An SSH connection also depends on the network and the server. For remote jobs that must survive a broken connection, see [SSH reconnects](../ssh/README.md). Finish or stop active agent work before quitting if you need the result.

## Stop or delete a terminal

Right-click its drawer row or open **…**. Choose **Stop Terminal…** or **Delete Terminal…** and review the confirmation. Both actions include hidden panes, even when one pane is maximized. To remove only a group link, choose **Remove from** that group instead.

Caronte checks every affected session first. It skips shells that already exited. If it cannot reach a potentially live session, it identifies the problem and leaves the other shells running. Reopen the affected terminal, inspect the panes and retry. If a connection fails after stopping begins, check the list of remaining sessions before trying again. Shells that already exited cannot be restored.

## Quit with work in progress

Use **⌘Q**. Choose **Keep Running**, **End Sessions** or **Cancel**. The check for **End Sessions** includes terminals you have not opened since relaunch. If a session needs attention, **Retry** checks again, **Cancel** returns to Caronte and **Keep Running & Quit** leaves the remaining shells alone.

[Troubleshoot a session](../troubleshooting/README.md) · [Manage windows](../panes-and-windows/README.md) · [All guides](../README.md)
