# Operations guide

## Files managed by sftpctl

| Location | Purpose |
| --- | --- |
| `/etc/sftpctl/config.env` | Guest port and initialization metadata (mode `0600`). |
| `/etc/sftpctl/users/*.env` | Guest metadata (mode `0600`), never passwords. |
| `/etc/ssh/sshd_config.d/99-sftpctl.conf` | Dedicated guest listener and chroot rules. |
| `/etc/security/access.conf` | A clearly marked PAM source-IP block. |
| `/etc/samba/smb.conf` | A clearly marked Samba share block, only when Samba is installed. |
| `/var/log/sftpctl/audit.log` | Tab-separated administrator audit log. |
| `/etc/cron.d/sftpctl-quota` | Hourly soft quota checker installed during initialization. |

## Safe-change behavior

`init`, `add`, and `remove` back up every managed configuration file before writing. They run `sshd -t` (and `testparm -s` when Samba is present), then reload SSH. A validation or reload failure restores the backups and attempts to restore the previous services.

The one exception is a firewall helper: UFW is optional and an unsuccessful UFW command does not undo an already valid SSH configuration. The command clearly warns in this case so the administrator can apply their normal firewall policy.

## Recovery

Keep a console or existing SSH session open while operating on SSH. If a host-specific PAM configuration is unusual, use the console to remove the `# BEGIN SFTPCTL ACCESS` through `# END SFTPCTL ACCESS` block and the one `pam_access.so` line added by sftpctl, validate SSH with `sshd -t`, then reload SSH.

Do not manually remove a managed guest's system account. Use `sudo sftpctl remove <name>` so that its access controls and share are removed in the same operation.

## Quotas, expiry, and backups

Disk quotas are soft limits: the hourly checker logs audit warnings at 90% and 100% use but does not block sessions or alter files. An optional expiry date is also applied with `chage`, so the Linux account expires even when sftpctl is not running.

`sftpctl backup` archives only a guest's upload data and five metadata fields; no password or password hash is stored. `sftpctl restore` validates the archive structure and metadata before extracting it, then always requires a new password.
