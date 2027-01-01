# Your first terminal

Start with a local shell on macOS 26 or later. If you have the source checkout, follow [Build and run](../developer/README.md) first. You can complete this walkthrough without configuring SSH or an AI provider.

## Create a workspace

1. Open Caronte and press **⌘N**. The menu bar terminal icon also offers **New Terminal**.
2. Enter a name such as *Checks*. Choose **This Mac** and use **Browse…** to select a folder that exists on your Mac.
3. Keep the suggested shell and leave **Startup command** empty for an interactive prompt. Choose **Create and open**.

![New Terminal with the Checks folder, zsh, color controls, shell integration and a live preview](../images/new-terminal.png)

## See what survives a window close

In the first pane, run these two commands.

```sh
pwd
echo $$
```

The first prints your directory. The second prints the shell’s process ID. Keep that number in view.

1. Press **⌘D** to open a second pane on the right. Run `echo $$` there. Each pane has a different shell.
2. Click **Detach** at the right of the terminal toolbar. Both panes move into one window.
3. Close the **window** using its top bar. Avoid **⌘W** in this exercise because it closes a pane.
4. Choose **Open** on the saved row. Run `echo $$` again in the first pane. The original number should match while that shell is alive.

To finish, type `exit` in each pane. The saved row remains. **Start** runs it in the background and **Open** shows it. After the last shell exits, the terminal starts with one pane.

## Where to go next

[Organize a project](../drawer/README.md) · [Connect to SSH](../ssh/README.md) · [All guides](../README.md)
