# Terminal Agent

Use **⌘I** in a connected pane to ask a question about that shell. The conversation, pending requests and session permissions belong to that pane. A second pane can use a different provider.

## Set up a provider

Open **Settings → Providers → Terminal Agent**. Caronte runs the provider on this Mac, even if the shell is connected over SSH.

- **NHAgent** comes with Caronte. Choose **Engines…** and click **Connect** beside an available local engine, or choose **Add engine… → Remote** for a server. See [NHAgent engine settings](../settings/README.md#nhagent-engines) for addresses, authentication, startup and testing.
- **Codex** and **Claude** use their own command-line tools. Install and sign in to the one you want on this Mac. If the executable shows **Unavailable**, click **Choose…** to locate it. **Reset** restores automatic discovery.

## Choose an agent and model

1. Open a connected pane and press **⌘I** or click the sparkles. Each new pane lists **NHAgent** first, followed by **Codex** and **Claude**. Nothing is selected. You can draft a question or attach output with **Explain**. **Send** stays disabled until you choose an agent.
2. Click an agent to open its settings immediately. Your first choice keeps your draft and attachment.
3. For **NHAgent**, choose a **Connection** to enable **Model**. The picker selects the connection’s preferred model if listed, otherwise the first model. Open **Model** to change it.
4. Use **Search models** to filter by name or ID. Choose **Refresh models** if the list is stale. Where offered, **Provider default** lets the provider choose.
5. If **Thinking** is available, choose a level supported by the model. Changing models resets this choice.
6. Click **Done** to return to your draft. Review it and click **Send** when ready.

![NHAgent settings showing an example local connection and model](../images/terminal-agent-settings.png)

Click the agent’s name to reopen settings. Hiding and reopening the panel keeps the choice in that pane. **Switching providers clears the pane’s conversation, attachment and session permissions** and resets its model and thinking level. To keep the conversation, choose a different provider in another pane.

If the list is empty, check that the engine is enabled and has a model available. Use **Edit → Test Connection** in [Engines](../settings/README.md#nhagent-engines). After editing a connection, refresh the list and select the current model again.

## Manage NHAgent memory

NHAgent saves context automatically so you can continue a conversation. Caronte, Virgy and the NHAgent CLI share your account’s memory on this Mac, even when the model runs on a remote server. Archiving a chat in Virgy keeps its transcript and leaves NHAgent’s memory in place. Each Terminal Agent pane manages its own conversation separately.

To forget a conversation or free up space, open **Settings → Providers → Terminal Agent** and choose **Manage memory…** beside **NHAgent**. Check the engine, model, date and size, then choose **Forget… → Forget conversation**. If a conversation is **In use**, wait for it to finish or exit the CLI chat, then click **Refresh**.

Forgetting permanently removes only the selected context. **Cancel** keeps it. Your transcripts, running terminals, shell history, engine settings and credentials stay intact.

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
