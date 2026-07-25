#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
command -v apt-get >/dev/null || { echo 'This installer supports Debian-family hosts.' >&2; exit 1; }
apt-get update
apt-get install -y openssh-server passwd acl
install -D -m 0755 sftpctl /usr/local/sbin/sftpctl
install -d -m 0700 /etc/sftpctl/users /var/lib/sftpctl /var/log/sftpctl
echo 'Installed sftpctl. Run: sudo sftpctl doctor && sudo sftpctl init'
