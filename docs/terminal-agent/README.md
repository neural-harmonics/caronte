# Terminal Agent

Use **⌘I** in a connected pane to ask a question about that shell. The conversation, pending requests and session permissions belong to that pane. A second pane can use a different provider.

## Set up a provider

1. Install and sign in to the Claude Code or Codex command-line tool you want to use.
2. In **Settings → Providers → Terminal Agent**, check the detected executable. Use **Choose…** to select it manually or **Reset** to return to automatic discovery.
3. Open a local terminal with [command tracking](../command-tracking/README.md). Press **⌘I** and click the provider name to choose the provider, model and available thinking options before sending a request.

## Ask a focused question

Try *Which files have changed on this branch?* in a Git project. Click **Send**. To include specific context, select output and choose **Explain Selection**, choose **Explain Screen** without a selection, or use **Explain Last Command** from the pane menu. Review the attachment before sending. **Clear** removes it.

![Terminal Agent below the shell with a question about changes on the current branch ready to send](../images/agent.png)

A proposal shows the operation and its purpose. In this example the agent asks to run `git status --short --branch`. The command has yet to run. Check the pane, directory and exact input before deciding.

![A scripted example showing the proposed git status command and the three permission choices](../images/agent-approval.png)

| Decision | Scope |
| --- | --- |
| **Allow once** | Approve this proposal. A later operation can ask again. |
| **Allow for session** | Grant this category of operation for this pane’s agent session. Other commands in that category can run without another prompt. |
| **Deny** | Reject this request. |

Screen reads, command history, command execution, entering text and sending keyboard input are separate permissions. Open **Session permissions** to revoke one grant or all of them. Review output for credentials or confidential data before sharing it with a provider. Handle login prompts yourself.

## Stay in control

- Use **Agent panel position** in the conversation header to choose **Dock Left**, **Dock Right** or **Dock Bottom**. Drag the divider to resize the conversation. Each pane starts with the panel below the shell and remembers your changes. Narrow panes temporarily put the panel at the bottom.
- An amber lock marks the pane controlled by the agent, including while it waits for approval or more time. Typing, pasting and Control-C are discarded. You can still select, copy, scroll, search and work in other panes.
- **⌘I** or **Hide** hides the conversation while the lock stays active. Click the lock to **Show Agent** or **Take control**. Taking control ends the request and returns keyboard focus to the shell. A command already running can continue.
- Input unlocks when the request ends or the shell needs authentication. Enter passwords directly in the terminal.
- **Pause** unlocks the shell. Typing into it ends the paused request and sends your input. Otherwise you can **Resume** the request. **Stop** ends it immediately.
- After 24 steps, choose **Continue +24 steps**, **Unlimited for session** or **Stop**. To restore the step limit, open **Session permissions** and choose **Restore 24-step limit**.
- The separate active-time limit offers **Continue +3 minutes** or **Stop**. Waiting for approvals and passive waits for tracked commands do not consume active execution time.

If Caronte offers **Restart Shell** to enable reliable commands, finish any work first. Restarting ends work in that pane and can repeat its startup command. Direct SSH lacks local command tracking. Use selected output when you need help interpreting a remote error.

[Command tracking](../command-tracking/README.md) · [Provider troubleshooting](../troubleshooting/README.md) · [All guides](../README.md)
