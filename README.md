# sftpctl

`sftpctl` is a security-first Linux CLI for creating and managing restricted SFTP guest accounts. It is designed for Debian 13 and should work on current Debian/Ubuntu-derived systems with systemd, OpenSSH, and the standard shadow utilities.

It deliberately treats a guest account as a narrowly scoped file-transfer identity: no shell, no terminal, no port forwarding, no X11, and a chroot that exposes only that guest's upload area.

> **Important:** Test this on a non-production host first. Changes to SSH/PAM should always be made with console access or an existing SSH session available.

## Features

- Permanent, dedicated guest SFTP port; existing administrator SSH ports are never edited.
- Interactive account creation with strict username, password, and IPv4 validation.
- Per-guest PAM source-address policy: a guest may authenticate only from its configured IPv4 address.
- Root-owned chroot directories and `internal-sftp` with no interactive shell or forwarding.
- Transactional SSH/PAM/Samba updates: validate with `sshd -t`, reload, and restore managed files when validation or reload fails.
- Optional UFW opening and optional Samba share creation; missing optional software is reported rather than treated as fatal.
- Auditing, health checks, JSON export, status, and diagnostics.

## Security model

Each guest has a system account with `/usr/sbin/nologin`. Its chroot is `/sftp/<user>`, root-owned and mode `0755`; the writable directory is `/sftp/<user>/upload`, owned by that guest. OpenSSH uses `internal-sftp` on the guest listener only. A managed `pam_access` rule allows that account only from its configured IPv4 address and rejects it from all others.

Passwords are read without echo, passed through stdin to `chpasswd`/`smbpasswd`, never logged, and never placed on a command line. Metadata is mode `0600` under `/etc/sftpctl`.

## Installation

On a fresh Debian 13 host:

```bash
git clone --branch shadow https://github.com/shadowoo47/sftpctl.git
cd sftpctl
make test
sudo ./install.sh
sudo sftpctl doctor
sudo sftpctl init
```

The installer installs `openssh-server` and `passwd`. Install `ufw` if you want automatic firewall management. Install Samba if you want per-user private shares. The installer does not install or enable Samba.

## Quick start

```text
$ sudo sftpctl init
Guest SFTP Port: 2222
Initialized guest SFTP on port 2222. Existing SSH ports were not changed.

$ sudo sftpctl add
Username: alice
Password:
Confirm Password:
Friend IPv4 Address: 198.51.100.24
Guest created
Connection: sftp -P 2222 alice@203.0.113.10
```

If the detected address is private, use the server's public address in the connection command.

## Commands

| Command | Purpose |
| --- | --- |
| `sudo sftpctl init` | Configure a one-time guest listener and firewall rule. |
| `sudo sftpctl add` | Interactively add a restricted guest. |
| `sudo sftpctl remove alice` | Remove a managed guest, share, metadata, and directory. |
| `sudo sftpctl list` | List all managed guests. |
| `sudo sftpctl show alice` | Show a guest's recorded details. |
| `sudo sftpctl verify` | Validate SSH, chroots, UFW, and Samba. |
| `sudo sftpctl status` | Summarize service health. |
| `sudo sftpctl logs [alice]` | Read the audit trail. |
| `sudo sftpctl doctor` | Check required and optional host dependencies. |
| `sudo sftpctl export` | Emit guest metadata as JSON. |

The guest directory name is always the username. Usernames must begin with lowercase ASCII and otherwise contain only lowercase letters, digits, `_`, and `-`; file-like, hidden, existing, reserved, or protected names are rejected.

## Samba / CasaOS

If both Samba configuration and its validation tool are present, sftpctl appends a marked managed section to `smb.conf`. Each private, non-browseable share points to the guest's `upload` directory and is restricted to the matching system user. CasaOS installations using Samba remain intact because sftpctl only changes its own marked section. If Samba is absent, SFTP setup continues normally.

## Troubleshooting

- Run `sudo sftpctl doctor` before initialization.
- Run `sudo sftpctl verify` after upgrades or manual SSH changes.
- Keep an existing SSH connection or console session while making any SSH changes.
- If UFW is not installed, open the chosen TCP port with your firewall tooling.
- `sftpctl` does not discover a public address through an external web service; use your known public address when the local routing address is private.

## FAQ

**Does it change my normal SSH port?** No. It adds a separate `Port` line in a dedicated OpenSSH drop-in.

**Can guests get a shell?** No. The account shell is `nologin`, and the guest listener forces `internal-sftp` with no TTY or forwarding.

**Can I change the guest port later?** Not through the CLI. The port is deliberately permanent after `init`; a documented migration should be done during a maintenance window.

## Development

Run `make lint` for shell syntax checks and `make test` for validator tests. The tests do not invoke privileged host-changing commands.

## License

MIT. See [LICENSE](LICENSE).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
