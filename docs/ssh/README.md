# SSH hosts and login

Caronte runs your Mac’s OpenSSH client in a local terminal. You can start a saved SSH terminal in the background and open it whenever you need to interact with the server.

![A search for ssh showing the saved localhost destination and its Start action](../images/ssh-start.png)

## Save a destination

1. Open **Settings → SSH Hosts → Hosts**.
2. Enter an OpenSSH alias or a destination such as `alex@staging.example.com`. Replace this example with a host you use. Put port, identity and jump-host options in your Mac’s OpenSSH configuration and enter the alias here.
3. Click **Add Host**. Saving a host is local. The connection starts when you launch a shell.

![SSH Hosts settings with localhost, Open SSH Shell and Forget Host controls](../images/ssh-hosts.png)

Press **⌘N** and select the SSH host to name the terminal and configure its appearance. For a normal interactive login, keep the directory at `~` and leave the shell and startup command empty.

For a quick connection, press **⇧⌘K**, enter the destination and directory and choose **Connect**. **Open SSH Shell** in Settings also creates a new terminal. To return to an existing one, choose **Open** on its drawer row.

![Open SSH Shell with fields for the SSH alias or user and host, and the remote directory](../images/ssh-connect.png)

## Start and sign in

- **Start** launches the stopped terminal while you stay in the drawer. Repeated clicks do not open more connections for that row.
- **Open** shows the same live SSH session. Use it for first-time host verification, passwords, passphrases and multifactor challenges. **Needs input** appears when Caronte recognizes an authentication prompt.
- **Running** means the process is alive. Some prompts, including host-key questions, may still be waiting. Open the terminal to see the actual login state.
- If the connection ends, check the destination and try **Open** for an interactive retry. A stopped terminal offers **Start** again.

## Remote directories and commands

For a normal login Caronte uses `/usr/bin/ssh -tt -- destination`. OpenSSH handles configuration, host keys and authentication. Caronte installs no software on the server.

Enter an absolute remote directory such as `/var/log` manually. A custom directory, shell or startup command adds a quoted remote command and requires a POSIX-compatible login shell. Direct SSH provides neither remote folder browsing nor local-style command tracking. A new split opens its own connection.

## Forget a host or recover a connection

**Forget Host…** removes the saved destination while existing connections can continue running. Affected entries show **SSH unavailable**. Use **Restore Host** in Settings to make them available again.

**SSH process** confirms only that the local client is running. **Possible sign-in** is a hint. Caronte cannot reliably see a remote privileged prompt, idle time or jobs running beyond the SSH client. Review the pane before leaving it unattended. See [Session management](../sessions/README.md) for optional reminders.

Choosing **Keep Running** on window close or **Keep Running & Quit** on quit can preserve a connected SSH process. A broken connection ends that session. If you use a remote multiplexer such as `tmux`, start your long job inside it and reattach after logging in again.

[Session management](../sessions/README.md) · [Troubleshooting](../troubleshooting/README.md) · [All guides](../README.md)
