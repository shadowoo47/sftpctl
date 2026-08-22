# sftpctl

`sftpctl` is a security-first CLI for managing restricted SFTP guest accounts on Debian 13 and compatible Debian/Ubuntu systems. It creates one chrooted SFTP area per guest, with no shell, terminal, forwarding, or visibility into other guests.

> Keep an existing SSH session or physical console open while changing SSH settings. Test on a non-production host first.

## What it manages

- A separate, configurable SFTP guest listener. Your existing administrator SSH port is never edited.
- Strict guest accounts: `internal-sftp`, chroot, no TTY, no shell, no forwarding, and one allowed IPv4 address per guest.
- Private guest Samba shares when Samba is installed.
- An optional private administrator Samba share for browsing every guest upload folder in Windows File Explorer or a trusted CasaOS file manager.
- A configurable guest-account limit (default: `4`).

## New in 0.2.0

Update a guest's allowed address without changing their files or password:

```bash
sudo sftpctl update-ip nasa 198.51.100.25
```

Rotate a password, set an optional expiry, or clear it:

```bash
sudo sftpctl passwd nasa
sudo sftpctl set-expiry nasa 2026-12-31
sudo sftpctl set-expiry nasa never
```

New guests can optionally receive a soft disk quota and expiry during `sftpctl add`. Quota checks run hourly, record warnings in the audit log at 90% and 100%, and never delete files or disconnect a guest.

Create and restore a guest archive. Archives contain the upload folder and metadata only; passwords are never included and restore prompts for a new one.

```bash
sudo sftpctl backup nasa /root/backups
sudo sftpctl restore nasa /root/backups/nasa-20260822-120000.tar.gz
```

Restore accepts only the archive structure written by sftpctl and rejects unsafe paths, links, and malformed metadata.
- Transactional OpenSSH, PAM, UFW, and Samba changes with validation and rollback.

Passwords are never printed, logged, or embedded in connection URLs.

## Install

```bash
git clone --branch shadow https://github.com/shadowoo47/sftpctl.git
cd sftpctl
make test
sudo ./install.sh
sudo sftpctl doctor
sudo sftpctl init
```

The installer requires Debian-family `apt`, OpenSSH, and `passwd`. Install UFW for automatic firewall rules. Install Samba for private guest and administrator file shares.

## Placeholder convention

The examples use placeholders such as `<4444>`, `<Nasa>`, and `<4>`. Replace the whole placeholder—including `<` and `>`—with your actual value before running a command. Guest usernames themselves must be lowercase, so `<Nasa>` is a documentation label; use a valid real username such as `nasa` on the server.

## First-time initialization

```text
$ sudo sftpctl init
Guest SFTP Port: <4444>
Initialized guest SFTP on port <4444>. Existing SSH ports were not changed.
```

Confirm the host is healthy:

```bash
sudo sftpctl verify
sudo sftpctl status
```

## Guest port management

Show the current guest listener:

```bash
sudo sftpctl port show
```

Change it safely:

```bash
sudo sftpctl port set <4444>
```

`sftpctl` opens the new managed UFW rule, validates the generated SSH configuration with `sshd -t`, reloads SSH, then removes the old managed UFW rule. If the change fails, it restores the prior configuration and firewall state. It never changes your normal administrator SSH port.

Disable only the guest listener and its managed firewall rule:

```bash
sudo sftpctl port remove
```

This preserves all guest accounts and all `/sftp` files. Re-enable guest access later with `sftpctl port set <4444>`.

## Guest limit

The default maximum is `<4>` guests. View usage:

```bash
sudo sftpctl limits show
```

Set a new maximum:

```bash
sudo sftpctl limits set-max-guests <4>
```

The command rejects zero, invalid values, and values lower than the current guest count. It does not remove existing accounts.

## Add a guest

```bash
sudo sftpctl add
```

Example interaction:

```text
Username: nasa
Password:
Confirm Password:
Friend IPv4 Address: 198.51.100.24
```

The created guest has:

```text
Chroot:     /sftp/nasa
Upload:     /sftp/nasa/upload
SFTP port:  <4444>
SFTP login: sftp -P <4444> nasa@YOUR_SERVER_IP
Samba:      \\YOUR_SERVER_IP\nasa
```

Only the configured friend IPv4 address can authenticate. The guest starts in `/upload` and cannot browse outside their chroot. Give the password through a secure channel; do not place it in a URL, chat, screenshot, or command history.

### SFTP client example

```bash
sftp -P <4444> nasa@YOUR_SERVER_IP
```

At the SFTP prompt:

```text
sftp> put hello.txt
sftp> ls
sftp> get hello.txt
sftp> exit
```

### Windows File Explorer / Samba example

In File Explorer, enter:

```text
\\YOUR_SERVER_IP\nasa
```

Use the guest username and password. The guest sees only their own upload directory. If a firewall is active, Samba also needs its normal SMB access allowed; sftpctl manages only its private share definition, not unrelated host firewall policy.

## View guests and files

```bash
sudo sftpctl list
sudo sftpctl show nasa
sudo sftpctl logs nasa
sudo sftpctl status
```

On the host, root can inspect current guest files:

```bash
sudo find /sftp/nasa/upload -type f -printf '%TY-%Tm-%Td %TH:%TM  %10s bytes  %p\n' | sort
sudo find /sftp/nasa/upload -type f | wc -l
sudo du -sh /sftp/nasa/upload
sudo less /sftp/nasa/upload/hello.txt
```

The audit log records sftpctl administration actions. It does not claim to be a full per-file upload/download audit trail.

## Administrator-only file-management share

If Samba is installed, create a separate Samba-only administrator account and a private share:

```bash
sudo sftpctl admin-share enable
```

The command asks for a dedicated admin username and password. It creates the hidden `sftpctl-admin` share, limited to that account, and grants it access to guest upload folders. It does **not** use root credentials, does **not** create a public share, and does not alter existing CasaOS shares outside the marked sftpctl block.

Check it:

```bash
sudo sftpctl admin-share show
sudo sftpctl verify
```

If the admin share was enabled before this version, repair every existing guest folder after installing the `acl` package:

```bash
sudo apt install acl
sudo sftpctl admin-share repair
```

The repair command adds administrator read/write ACLs to existing files and default ACLs for future uploads. It does not change the guest file owner.

Connect from Windows File Explorer or a trusted CasaOS file manager:

```text
\\YOUR_SERVER_IP\sftpctl-admin
```

You can browse paths such as:

```text
nasa/upload/hello.txt
```

This account can copy, move, archive, and delete guest files. Guests cannot browse this share. Never add `/sftp` to a CasaOS/Samba share with `guest ok = yes`.

Disable and remove the dedicated administrator Samba account and share:

```bash
sudo sftpctl admin-share disable
```

Guest accounts and data remain intact. On success, sftpctl confirms that both the dedicated Linux account and Samba account were removed. If it reports incomplete cleanup, the share is already disabled but you should inspect the remaining account before manually removing anything:

```bash
getent passwd YOUR_ADMIN_SHARE_USER
pdbedit -L 2>/dev/null | grep '^YOUR_ADMIN_SHARE_USER:'
```

## Move or archive files before deleting a guest

To preserve a guest’s files, copy them to a root-only archive before removal:

```bash
sudo install -d -m 0700 /root/guest-backups/nasa
sudo cp -a /sftp/nasa/upload/. /root/guest-backups/nasa/
sudo find /root/guest-backups/nasa -type f | wc -l
```

To give the recovered files to a normal administrator, copy them into that administrator’s home directory and change ownership:

```bash
sudo install -d -m 0700 /home/YOUR_ADMIN_USER/nasa-files
sudo cp -a /sftp/nasa/upload/. /home/YOUR_ADMIN_USER/nasa-files/
sudo chown -R YOUR_ADMIN_USER:YOUR_ADMIN_USER /home/YOUR_ADMIN_USER/nasa-files
```

## Delete guest files only

To delete only the stored files while leaving the guest account, SFTP access, and empty upload folder in place:

```bash
sudo find /sftp/nasa/upload -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
```

Review the path carefully before running this destructive command.

## Delete a guest and all data

```bash
sudo sftpctl remove nasa
```

This permanently removes the Linux guest account, private Samba share, sftpctl metadata, `/sftp/nasa`, and every file under it. Do not use `userdel nasa` directly; that would leave managed SSH/Samba configuration behind.

To remove all managed guests one by one:

```bash
for file in /etc/sftpctl/users/*.env; do
  [ -f "$file" ] || continue
  . "$file"
  sudo sftpctl remove "$USERNAME"
done
```

The guest listener and global sftpctl configuration stay available for future guests.

## Built-in help

Use the readable command guide at any time:

```bash
sudo sftpctl help
sudo sftpctl help port
sudo sftpctl help limits
sudo sftpctl help admin-share
```

The general guide explains the normal workflow, while topic help explains safe port changes, guest limits, and the private administrator Samba share.
## Commands

| Command | Purpose |
| --- | --- |
| `sftpctl init` | Initialize the guest listener and managed configuration. |
| `sftpctl add` | Interactively add a restricted guest. |
| `sftpctl remove <user>` | Permanently remove one guest and all their files. |
| `sftpctl list` / `show <user>` | List or inspect guests. |
| `sftpctl update-ip <user> <ip>` | Safely change a guest's permitted IPv4 address. |
| `sftpctl passwd <user>` | Rotate a guest's Linux and optional Samba password. |
| `sftpctl set-expiry <user> <date\|never>` | Set or clear OS-level account expiry. |
| `sftpctl backup <user> [dir]` | Archive a guest's upload data and metadata. |
| `sftpctl restore <user> <file>` | Restore a validated archive with a new password. |
| `sftpctl port show` | Show the guest listener state. |
| `sftpctl port set <port>` | Safely change or enable the guest listener. |
| `sftpctl port remove` | Disable only the guest listener and managed UFW rule. |
| `sftpctl limits show` | Show guest usage and the configured maximum. |
| `sftpctl limits set-max-guests <number>` | Set the guest limit. |
| `sftpctl admin-share show` | Show administrator-share state. |
| `sftpctl admin-share enable` | Create a private administrator file-management share. |
| `sftpctl admin-share repair` | Repair administrator access to all guest upload folders. |
| `sftpctl admin-share disable` | Remove that private administrator share/account. |
| `sftpctl verify` | Validate SSH, folders, limits, UFW, Samba, and admin-share state. |
| `sftpctl status` | Summarize operational health. |
| `sftpctl logs [user]` | Read the administrative audit trail. |
| `sftpctl export` | Export guest metadata as JSON without passwords. |

## Troubleshooting

- Run `sudo sftpctl doctor` before initialization.
- Run `sudo sftpctl verify` after upgrades or manual SSH/Samba changes.
- Keep an SSH session or console open during port changes.
- If UFW is absent, open the guest TCP port through your own firewall policy.
- If Samba is absent, SFTP continues to work and sftpctl skips Samba integration.
- A private local IP detected by the host is not necessarily the public address a remote guest must use.

## Development

```bash
make lint
make test
```

The test suite checks portable validation logic without changing host SSH, PAM, UFW, users, or Samba.

## License

MIT. See [LICENSE](LICENSE).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
