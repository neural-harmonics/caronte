# Panes and windows

One saved terminal can hold several independent shells. The drawer lists the terminal once, even when it contains many panes.

![Checks docked below the drawer tabs with a log stream and file counts on the right](../images/docked.png)

The toolbar below the drawer tabs moves into the title bar when you detach a terminal. Split, Find and Terminal Agent act on the focused pane. In a split layout, the accent line marks that pane and each caption has its own profile and **…** menus.

Caronte uses Metal to draw visible terminal panes on supported Macs. If Metal is unavailable, it falls back to Core Graphics automatically.

## Build a three-pane layout

1. Press **⌘D** to split the first pane to the right.
2. In the right pane, choose the **Monitoring** profile from its header. Run a log viewer there.
3. Press **⇧⌘D** to split down. Use the bottom pane to inspect files with `ls -1`. Assign **Development** to that pane if you want to distinguish it from the log.
4. Drag the dividers to adjust proportions. Click inside a pane or use **⌥⌘** with an arrow key to focus a neighbor.

New splits use the same host, skip the saved startup command and inherit the source pane’s profile unless you choose another one. If Caronte knows the current local folder and it still exists, the new pane starts there. Otherwise it uses the configured directory.

## Work with one pane

Right-click in the pane you want to change. Choose **Maximize Pane** to give it the entire area. The other shells keep running. Right-click again and choose **Restore Pane** to bring the splits back.

![Pane context menu showing Find, Explain Screen, Split Pane, Maximize Pane, Profile and Close Pane](../images/pane-menu.png)

- **Split Pane** offers direction and profile choices.
- **Profile** changes this pane. **Terminal Settings…** edits the whole saved terminal.
- **Find…** searches the current pane. **Explain Selection** appears when text is selected. Otherwise use **Explain Screen**.
- The **…** menu also offers **Explain Last Command** when a tracked result exists. **Restart Shell** ends work in that pane and starts a new shell.

## Move the whole terminal

Click **Detach** at the right end of the toolbar below the tabs, or use the drawer row’s detach control. The whole arrangement moves to one window. **Open** from another group focuses that window. **Dock** at the top left brings it back into the drawer.

![A detached terminal with Dock in the upper left and split, search and agent controls in the title bar](../images/detached.png)

Choose **Rename Pane…** from the pane menu to give a split a recognizable name. Clear the name to return to automatic naming.

Press **⌘W** to close the current window and leave Caronte running. For a detached terminal, choose **Keep Running** if prompted to preserve its shells. Review [session preferences](../sessions/README.md) to remember this choice.

To end one shell, choose **… → Close Pane** or press **⇧⌘W** in that pane. Caronte asks for confirmation when work is active or its state is uncertain. On exit, focus moves to a surviving pane. After the last shell exits, reopening starts one fresh pane.

[Session management](../sessions/README.md) · [Keyboard shortcuts](../shortcuts/README.md) · [All guides](../README.md)
