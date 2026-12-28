# Saved terminals

A saved terminal defines how a shell starts. Use one entry per working environment, then link it to as many groups as you need. The panes inside a running terminal share that entry.

## Choose the launch settings

Open **New Terminal** with **⌘N** or choose **Edit Terminal…** from a row’s **…** menu. Right-click inside a pane and choose **Terminal Settings…** to edit the same saved terminal.

![Terminal editor showing shell session options, appearance controls and tracking preferences](../images/new-terminal.png)

| Field | What to choose |
| --- | --- |
| Name and color | Give the row a recognizable label and accent. Use **Custom…** for a specific color. |
| Host | Select **This Mac** or a saved [SSH host](../ssh/README.md) when creating the terminal. Create another terminal to change hosts. |
| Directory | Browse locally. For SSH, use `~` or type an absolute path on the server. |
| Shell | Choose a local executable. Leave the remote shell empty for the account’s normal login. |
| Startup command | Leave empty for an interactive shell, or supply one task that should run on every fresh start. |
| Default profile | Inherit the terminal default or select a [profile](../profiles-and-themes/README.md). Check the live preview before saving. |
| Shell integration | Enable command and directory tracking for a supported local shell. Optionally enable long-command notifications. |

## Use a startup command deliberately

For a project that writes a local access log, set the working directory to the project and enter `tail -f logs/access.log`. Verify that the file exists first. The pane closes when the command exits, including when it fails immediately.

Each fresh start runs the command again. **Open** reuses an active shell. Additional splits skip the startup command, so you can inspect the log from another shell without starting a second watcher.

## Handle matching terminals

If Caronte finds a matching host, folder and executable, **Use existing** keeps the original startup command and links that terminal to the group where you began. Choose **Create another** for an independent entry, such as a separate test runner in the same folder.

If saving fails, correct the error in the open editor. Your unsaved fields stay available. The new-terminal editor and each saved terminal’s editor remember their own size and position, with a minimum of 560 × 420 points.

[Manage sessions](../sessions/README.md) · [Configure command tracking](../command-tracking/README.md) · [All guides](../README.md)
