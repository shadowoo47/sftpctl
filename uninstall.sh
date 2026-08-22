#!/usr/bin/env bash
set -Eeuo pipefail
[[ ${EUID:-$(id -u)} -eq 0 ]] || { echo 'Run with sudo.' >&2; exit 1; }
[[ -f /etc/sftpctl/config.env ]] && { echo 'Refusing to uninstall while managed configuration exists. Remove guests first, then remove /etc/sftpctl deliberately.' >&2; exit 1; }
rm -f /usr/local/sbin/sftpctl
rm -f /etc/cron.d/sftpctl-quota
echo 'Removed /usr/local/sbin/sftpctl. No users or configuration were deleted.'
