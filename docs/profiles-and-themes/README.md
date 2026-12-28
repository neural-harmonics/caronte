# Profiles and themes

A **profile** combines terminal colors, font, cursor, scrollback and command-block preferences. A **color theme** supplies the terminal palette. To change the drawer and controls, use [Application appearance](../settings/README.md).

![Development profile with Midnight colors, system monospaced font, block cursor and global command-block preference](../images/profiles.png)

## Create a monitoring profile

1. Open **Settings → Terminal → Profiles**. Start with **Monitoring**, or choose **Duplicate** to experiment on a copy. **New Profile** creates a separate profile.
2. Name the profile. Select a color theme, monospaced font and point size. Choose a block, bar or underline cursor, blinking behavior and a scrollback limit.
3. Set **Command blocks** to **Global** to follow Defaults, or choose **On** or **Off**. Showing blocks still requires [command tracking](../command-tracking/README.md).
4. Select the profile from a pane header. Use **Edit Current Profile…** to change it everywhere it is used. **Manage Profiles…** opens the profile list.

Caronte includes Development, Monitoring and Paper profiles. You must keep at least one profile. Before removing a profile, change any terminal or pane assigned to it.

## Decide where a change belongs

| Scope | How it works |
| --- | --- |
| Shared profile | All terminals and panes following this profile receive its changes for inherited fields. |
| Saved terminal | **Terminal Settings…** selects a default profile and overrides individual fields for this terminal. Reset an individual field with its reset arrow, or choose **Reset All to Profile**. |
| Specific pane | An explicitly selected profile takes precedence over the terminal’s overrides. Choose **Use Terminal Default** to rejoin the terminal’s settings. |
| Zoom | **⌘=** and **⌘−** adjust the pane’s text size on top of its profile. **⌘0** resets that adjustment. |

For example, choose Development for the terminal, enlarge its font and assign Monitoring explicitly to a log pane. The log pane keeps the Monitoring font. Returning it to **Use Terminal Default** picks up the larger font.

## Import colors

For a local file, open **Settings → Terminal → Color Themes**, select the target profile and choose **Import iTerm Colors…**. Select a compatible `.itermcolors` file.

For a collection, enter the public HTTPS Git repository URL and click **Connect**. Choose the **Folder** containing the themes. Filter the names and select a theme to see a preview. Review the revision and count of skipped files.

Use **Save Collection** to keep the collection available offline, or **Discard Draft** to abandon it. Select the profile and theme and click **Use** for that pair. **Forget Repository** removes the saved repository collection and leaves installed themes available.

[Settings](../settings/README.md) · [Panes and windows](../panes-and-windows/README.md) · [All guides](../README.md)
