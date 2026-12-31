# Profiles and themes

A **profile** combines terminal colors, font, cursor, scrollback and command-block preferences. A **color theme** supplies the terminal palette. To change the drawer and controls, use [Application appearance](../settings/README.md).

![Development profile with Midnight colors, system monospaced font, block cursor and global command-block preference](../images/profiles.png)

## Create a monitoring profile

1. Open **Settings → Terminal → Profiles**. Start with **Monitoring**, or choose **Duplicate** to experiment on a copy. **New Profile** creates a separate profile.
2. Name the profile. Select a color theme, monospaced font and point size. Choose a block, bar or underline cursor, blinking behavior and a scrollback limit.
3. Set **Command blocks** to **Global** to follow Defaults, or choose **On** or **Off**. Showing blocks still requires [command tracking](../command-tracking/README.md).
4. Select the profile from the palette menu in the terminal toolbar or a split pane’s caption. Use **Edit Current Profile…** to change it everywhere it is used. **Manage Profiles…** opens the profile list.

Caronte includes Development, Monitoring and Paper profiles. You must keep at least one profile. Before removing a profile, change any terminal or pane assigned to it.

Switch profiles in the same pane to compare the built-in palettes. The shell and its output stay in place.

| Development · Midnight | Monitoring · Evergreen | Paper · Paper |
| --- | --- | --- |
| ![Checks on charcoal](../images/midnight.png) | ![Checks on deep green](../images/evergreen.png) | ![Checks on cream](../images/paper.png) |

## Decide where a change belongs

| Scope | How it works |
| --- | --- |
| Shared profile | All terminals and panes following this profile receive its changes for inherited fields. |
| Saved terminal | **Terminal Settings…** selects a default profile and overrides individual fields for this terminal. Reset an individual field with its reset arrow, or choose **Reset All to Profile**. |
| Specific pane | An explicitly selected profile controls appearance. A terminal-level **Command blocks** setting takes precedence across all panes. Choose **Use Terminal Default** to rejoin the terminal’s settings. |
| Zoom | **⌘=** and **⌘−** adjust the pane’s text size on top of its profile. **⌘0** resets that adjustment. |

For example, choose Development for the terminal, enlarge its font and assign Monitoring explicitly to a log pane. The log pane keeps the Monitoring font. Returning it to **Use Terminal Default** picks up the larger font.

## Browse themes

Open **Settings → Terminal → Color Themes**. Use the arrow keys to preview a theme against sample output. Drag the divider to give the list or preview more room. The strip below the preview shows the 16 normal and bright ANSI colors.

![The built-in Midnight, Evergreen and Paper themes with a preview of Midnight and its ANSI colors](../images/color-themes.png)

A checkmark identifies an installed theme. A star adds a theme to **Favorites** even before you install it. Search and Favorites work together. Click **Install theme** to keep a palette on your Mac, then **Apply to profile…** to change a shared profile. Previewing a row leaves your terminals alone.

To pick a theme while editing, click **Browse…** beside **Color theme** in Profiles or the terminal editor. Choose **Use Theme** or **Install & Use**. Changes to a profile take effect immediately. In a terminal editor, save the terminal to keep the override. **Use profile theme** restores inheritance. An installed theme stays available if you cancel the editor.

## Connect a Git repository

Caronte supports one public HTTPS repository at a time. Only **Color Themes** manages the repository. Caronte and Virgy keep separate collections and favorites.

1. Click **Add repository…**. At the minimum window width, use the box icon.
2. Enter a public Git clone URL. For example, use `https://github.com/mbadolato/iTerm2-Color-Schemes`. Leave the branch and folder out of the URL.
3. Choose **Connect…**. Caronte reads the default branch and lists folders with valid `.itermcolors` files and their theme counts.
4. Select **schemes** for this example. You can also choose a nested folder or **Repository root** when available. The catalog includes files directly inside the chosen folder.
5. Click **Save**. The entire folder becomes available for offline browsing. Install individual themes as needed. **Cancel** leaves your saved collection unchanged.

![The Theme repository sheet with a Git URL field and Connect button](../images/theme-repository.png)

If you already have a file on your Mac, choose **Import…** and select an `.itermcolors` file up to 1 MB. This installs the theme locally. Use **Apply to profile…** to assign it.

## Refresh and link installed colors

Click the circular **Refresh** arrow to download the latest version of the saved folder. Caronte reports how many installed themes changed and how many files it skipped. Linked palettes update in running panes when the repository URL and file path match. Your shells, zoom and profile assignments stay in place.

Caronte preserves local imports and older themes whose source is unknown. If a file in the catalog has the same name, select the installed theme and choose **Link to repository…**. Review the file path and proposed colors, then choose **Link and update** to replace the palette everywhere it is used and follow future refreshes. **Cancel** keeps your colors. Built-in palettes are protected.

Choose **Repository…** to inspect the saved URL and folder. Connect again to change either one. **Remove…** disconnects the collection and keeps installed themes and favorites.

## If a refresh fails

- A failed or cancelled download leaves the previous catalog available offline. Check that Git is installed and that the HTTPS URL works without credentials or redirects.
- If the folder moved, reconnect and choose its new location. Missing or invalid files leave installed colors intact.
- If a name is already in use, the installed palette takes precedence. To keep a separate local version, rename its file before importing.

[Settings](../settings/README.md) · [Panes and windows](../panes-and-windows/README.md) · [All guides](../README.md)
