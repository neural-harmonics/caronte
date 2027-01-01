# Session management

A saved terminal holds launch settings. A session is a live shell managed on your Mac. Closing a window can leave that shell running. Ending the shell discards its live state.

## Close a window

On the first close with live sessions, choose **Keep Running** to return later, **Stop Terminal…** to review everything that would end, or **Cancel** to leave the window open. **Remember my choice** applies to future terminal windows in Caronte. A remembered stop still requires confirmation. Change this in **Settings → Application → Sessions**.

![Close Checks with three sessions and a choice to stop, cancel or keep running](../images/session-close.png)

## Choose what to keep

| Action | Effect |
| --- | --- |
| Back, hide the drawer or choose **Keep Running** on a detached window | Leave the shells running. Open the row to return. |
| **Close Pane** or type `exit` | End one shell. Keep the other panes and the saved entry. |
| **Stop Terminal…** | End every pane in the terminal. Keep the entry, group memberships and tab shortcut. |
| **Delete Terminal…** | End its panes and remove the saved entry, group links and tab shortcut. |
| Quit with **Keep Running & Quit** | Leave live sessions available for Caronte to reconnect after relaunch. |
| Quit with **End All & Quit** | End all reachable sessions after checking the entire library. Keep saved terminals. |

## Find work that needs attention

Use **In Background**, **Running Commands** or **Needs Attention** in the drawer. Expand a split terminal’s status to see the individual panes. Choose a live pane to restore the layout with that pane focused. The menu bar count tracks live background sessions, so one window can contribute several. Choose a terminal from the menu for a shortcut to its most urgent work.

| Status | What you can tell |
| --- | --- |
| Idle, Completed or Failed | An integrated shell reached its prompt. The most recent command can include a duration and exit code. |
| Running or Background jobs | The shell reported a command or still had child processes at its prompt. Silent work can continue. |
| SSH process | The local SSH client is running. Check the terminal to verify login and remote activity. |
| Interactive or Unknown | The shell cannot confirm a normal prompt or a tracked command. Open the pane to inspect it. |
| Needs input or Possible sign-in | Review an agent decision or inspect a possible authentication prompt. The latter is an estimate. |
| Disconnected | The connection ended or cannot be verified. Check the host before retrying work. |

**Settings → Application → Sessions** also controls the menu bar, Dock attention badge and optional notifications. With notifications enabled, a possible sign-in prompt can trigger one reminder after the selected delay. Restoring the session cancels a pending reminder. The app never ends a session because it is quiet. Cancel privileged prompts or stop the session yourself before leaving the Mac unattended. Monitoring and reminders stop when Caronte quits.

## Return to a running layout

Reopen a terminal from any group. Caronte restores the surviving panes, their split proportions and focus. After every shell exits, the next **Open** starts one fresh pane. A saved entry cannot recreate the memory of a finished process.

![Checks expanded to show the running Logs pane and two completed commands](../images/session-panes.png)

The local daemon can outlive the app. A Mac restart ends local processes. An SSH connection also depends on the network and the server. For remote jobs that must survive a broken connection, see [SSH reconnects](../ssh/README.md). Finish or stop active agent work before quitting if you need the result.

## Stop or delete a terminal

Right-click its drawer row or open **…**. Choose **Stop Terminal…** or **Delete Terminal…** and review the confirmation. Both actions include hidden panes, even when one pane is maximized. To remove only a group link, choose **Remove from** that group instead.

Caronte checks every affected session first. It skips shells that already exited. If it cannot reach a potentially live session, it identifies the problem and leaves the other shells running. Reopen the affected terminal, inspect the panes and retry. If a connection fails after stopping begins, check the list of remaining sessions before trying again. Shells that already exited cannot be restored.

## Quit with work in progress

Use **⌘Q**. Choose **Keep Running & Quit**, **End All & Quit** or **Cancel**. The check for **End All & Quit** includes terminals you have not opened since relaunch. If a session needs attention, **Retry** checks again, **Cancel** returns to Caronte and **Keep Running & Quit** leaves the remaining shells alone.

[Troubleshoot a session](../troubleshooting/README.md) · [Manage windows](../panes-and-windows/README.md) · [All guides](../README.md)
