# The drawer

Use the drawer to find a terminal, check progress or start a shell while you stay on the list. Select **Terminals** for the full library or a group tab to narrow the list.

![Terminals with Local and Remote group tabs, three running shells and a stopped SSH entry](../images/drawer.png)

Filter the list by background activity, running commands or attention. Search also matches pane names, reported working directories and recognized tools. Click the status on a split terminal and choose a pane to return directly to it. See [Session management](../sessions/README.md) for status meanings.

## Set up a project group

1. Click **+** in the tab bar and name the group.
2. Choose **New Terminal** in that group or use **Add existing** to link a saved terminal. You can also drag a row onto a group or choose **Add to** from its menu.
3. Right-click the group tab to rename it, assign a color, pin or unpin it, or delete the group. Drag tabs to reorder them.
4. Choose **Add to tab bar** from a terminal’s row menu to give that terminal a direct shortcut. Use **Remove from tab bar** to remove the shortcut.

To change a group’s color, right-click its tab and select a swatch. Choose **Custom Color…** to use the macOS picker or enter a hex color such as `#805AD5`, then click **Apply**. **Use automatic color** follows the tab order. **Use theme color** follows the app accent.

Removing a terminal from a group or deleting the group leaves the saved terminal in **Terminals**. Undo applies to the most recent supported tab or group edit. It cannot restore a deleted terminal or an ended shell.

## Find and open a shell

Search across all groups by terminal name, host, folder or group name. **⇧⌘[** and **⇧⌘]** move between tabs. Use **Back** to return from a docked terminal to the list.

- **Start** runs a stopped shell in the background. For SSH, use **Open** to answer login prompts.
- **Open** shows a terminal in the drawer or raises its existing detached window.
- **Detach** moves the terminal and all its panes into a separate window. **Dock** returns it to the drawer.
- The **…** menu includes editing, group links and [Stop Terminal or Delete Terminal](../sessions/README.md).

## Fit the drawer to your screen

In the top-right corner, click the list icon (**Rows**) to adjust row height and live previews across groups. Hover over a preview to inspect output without taking control. Turn previews off when sharing a display that may contain private output.

Click the three-column icon (**Workspace layout**) beside **Rows** and choose **Center**, **Compact**, **Left Side** or **Right Side**. Drag the header to reposition the drawer. Double-click it to reset placement. Caronte remembers layouts separately on each display.

In **Compact**, terminals appear side by side in the library and in each group. Widen the drawer to fit more cards across or narrow it to return to one column. The other layouts keep one terminal per row.

The pushpin keeps the drawer above other apps. The header’s **×** hides it. Use the menu bar icon or [assign a global shortcut](../shortcuts/README.md) to bring it back.

[Panes and windows](../panes-and-windows/README.md) · [Settings](../settings/README.md) · [All guides](../README.md)
