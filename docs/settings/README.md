# Settings

Press **⌘,** or choose **Settings…** from the menu bar icon. Select a tab across the top and a section in the sidebar. Use the title bar to minimize, expand or restore the window. Click **×** or press **Escape** to close Settings.

![Settings in light mode with Application selected and Appearance, Drawer, Shortcuts and Updates in the sidebar](../images/appearance-light.png)

## Application

- **Appearance** changes the interface. Choose Graphite, Tide, Ember or Charcoal, set the material to Dark or Glass and select a Standard or Mini drag bar. Color mode can follow the system or stay Light or Dark.
- **Drawer** controls presentation and display. Choose the current display or a particular monitor. Set the row height from 32 to 92 points in four-point increments and toggle live previews. The drawer’s **Rows** menu shares these preferences.
- **Shortcuts** lets you [record a global key combination](../shortcuts/README.md) for **Show/Hide Drawer**. It starts unassigned.
- **Sessions** sets the default window close action, menu bar visibility and session count. Enable the Dock attention badge or notifications here. Choose a sign-in reminder from one minute to one hour, or **Never**. [Review session behavior](../sessions/README.md).
- **Updates** lets you choose Stable or Beta in signed Apple silicon releases.

![Sessions settings for window close, background visibility and sign-in reminders](../images/sessions.png)

## Providers

Open **Terminal Agent** to check the executable for each provider. **Choose…** sets a path and **Reset** restores automatic discovery. Sign in to Claude Code or Codex through its CLI. [Choose the agent and model](../terminal-agent/README.md#choose-an-agent-and-model) separately in each terminal pane.

### NHAgent engines

Click **Engines…** beside NHAgent. Under **Available on this Mac**, click **Connect** to use a detected engine. Apple Foundation Models uses the system model on supported Macs. For Ollama or LM Studio, make sure the service has a model available.

To add a connection manually, click **Add engine…**, choose **Local** or **Remote**, then select the engine. Enter the **Server address** when prompted. A remote server must be reachable from this Mac. For an OpenAI-compatible server, use its API base address, such as `https://server.example.com/v1`.

Open **Advanced** to change the settings supported by that engine.

| Setting | What to choose |
| --- | --- |
| **Name** | Give the connection a recognizable name for the agent picker. Leave it blank to use the suggested name. |
| **Authentication** | Choose **None**, **Keychain** or **Environment reference**. Enter the item or variable name in **Credential reference**. For Keychain, leave the secret field blank to reuse an item. Save a new item before testing. |
| **Preferred model** | Enter a model ID or use **Test Connection** to populate **Models**, then select one. |
| **Automatically discover models** | Turn this off to list only the preferred model. Set its ID first. |
| **Connection timeout** | Choose how long to wait for the server, from 1 to 300 seconds. |
| **Start engine when needed** | For managed local engines, choose whether to start on demand. Use **Keep running** or select an idle interval before stopping. |

**Test Connection** requests the model list. **Test Inference** sends a short test prompt to the preferred model. Click **Connect** for a new engine or **Save** for an edit. **Cancel** discards the draft.

In **Connected engines**, use **Refresh** to check status or **Edit** to change a connection. The **…** menu lets you duplicate, disable, enable or remove it. Managed engines can also offer **Start**, **Stop**, **Restart** and **Unload preferred model**. Use **Save as copy…** under **Advanced** to keep both configurations.

To review or forget saved context, use [**Manage memory…**](../terminal-agent/README.md#manage-nhagent-memory) beside **Engines…**.

## Terminal

- **Defaults** controls tracking and long-command notifications for new local terminals. **Show command blocks** sets the global display preference.
- **Profiles** manages terminal fonts, colors, cursor, scrollback and command blocks. Start with a built-in profile or duplicate one before experimenting.
- **Color Themes** manages the Git repository, folder and refresh. Search, star and install schemes here or use **Browse…** in a profile or terminal editor. [Learn how themes and overrides interact](../profiles-and-themes/README.md).

To change only one saved terminal, use **Edit Terminal…** on its row or **Terminal Settings…** inside a pane. To change only one pane, use its **Profile** menu.

At the minimum Settings width, the theme toolbar switches to icons. From left to right, they open Favorites, Import, Repository and Refresh.

![Compact Color Themes settings in light mode with the four toolbar icons beside Search](../images/themes-compact.png)

## SSH Hosts

Use **Hosts** to add a destination, open a new SSH shell, forget a host or restore an unavailable one. See [SSH hosts and login](../ssh/README.md) for background starts and authentication.

## Window size and position

Settings first opens centered at its 660 × 470 point minimum. Resize it from a corner or move it by the header. Caronte remembers its display, position, width and height across launches. The drawer, New Terminal window and each saved terminal’s editor have independent placement.

[Drawer layouts](../drawer/README.md) · [Saved terminals](../terminals/README.md) · [All guides](../README.md)
