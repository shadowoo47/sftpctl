#!/usr/bin/env bash
set -Eeuo pipefail

# Use isolated paths before loading the CLI, so these tests never touch host state.
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
export SFTPCTL_CONFIG_DIR="$TEST_ROOT/etc"
export SFTPCTL_STATE_DIR="$TEST_ROOT/state"
export SFTPCTL_LOG_DIR="$TEST_ROOT/log"
export SFTPCTL_SFTP_ROOT="$TEST_ROOT/sftp"
export SFTPCTL_SSH_DROPIN="$TEST_ROOT/ssh/99-sftpctl.conf"
export SFTPCTL_PAM_SSHD="$TEST_ROOT/pam/sshd"
export SFTPCTL_ACCESS_CONF="$TEST_ROOT/security/access.conf"
export SFTPCTL_SAMBA_CONF="$TEST_ROOT/samba/smb.conf"

# Unit-test functions without loading the command dispatcher.
source <(sed '/^main "\$@"$/d' ./sftpctl)
pass=0
assert_ok() { "$@" || { echo "expected success: $*" >&2; exit 1; }; pass=$((pass+1)); }
assert_bad() { "$@" && { echo "expected failure: $*" >&2; exit 1; } || true; pass=$((pass+1)); }
assert_eq() { [[ $1 == "$2" ]] || { echo "expected '$2', got '$1'" >&2; exit 1; }; pass=$((pass+1)); }

assert_ok valid_user alice
assert_ok valid_user a_9-name
assert_bad valid_user Alice
assert_bad valid_user .hidden
assert_bad valid_user alice.php
assert_bad valid_user alice/name
assert_bad valid_user 'alice bob'
assert_ok valid_ipv4 203.0.113.4
assert_bad valid_ipv4 999.0.0.1
assert_bad valid_ipv4 2001:db8::1
assert_bad valid_ipv4 192.168.1.0/24
assert_ok valid_port 2222
assert_bad valid_port 0
assert_bad valid_port 65536
assert_ok valid_limit 4
assert_ok valid_limit 0004
assert_bad valid_limit 0
assert_bad valid_limit -1
assert_bad valid_limit four
assert_ok valid_password 'long-enough'
assert_bad valid_password $'line\nbreak'
assert_bad valid_password '💥notascii'
assert_ok protected root
assert_ok protected shadownu
assert_bad protected alice
assert_contains() { [[ $1 == *"$2"* ]]; }
assert_ok assert_contains "$(usage)" 'Getting started:'
assert_ok assert_contains "$(usage port)" 'guest SFTP port'
assert_ok assert_contains "$(usage limits)" 'configured maximum'
assert_ok assert_contains "$(usage admin-share)" 'Samba administrator share'
mkdir -p "$USERS_DIR" "$STATE_DIR" "$(dirname "$SAMBA_CONF")"
printf 'GUEST_PORT=4444\nGUEST_PORT_ENABLED=1\nMAX_GUESTS=4\nADMIN_SHARE_ENABLED=0\nADMIN_SHARE_USER=\nINITIALIZED_AT=2026-01-01T00:00:00Z\n' >"$CONFIG_FILE"
printf 'USERNAME=nasa\nFRIEND_IP=198.51.100.24\nCREATED_AT=2026-01-01T00:00:00Z\n' >"$USERS_DIR/nasa.env"
printf '[global]\n' >"$SAMBA_CONF"

load_config
need_root() { :; }
need_linux() { :; }
audit() { :; }
assert_eq "$(guest_count)" 1
assert_ok port_enabled
cmd_limits set-max-guests 5 >/dev/null
assert_eq "$(grep '^MAX_GUESTS=' "$CONFIG_FILE" | cut -d= -f2)" 5

# Replace host-changing operations with deterministic test doubles.
FIREWALL_EVENTS=''
firewall_open() { FIREWALL_EVENTS+=" open:$1"; }
firewall_remove() { FIREWALL_EVENTS+=" remove:$1"; }
apply_config() { [[ ${APPLY_CONFIG_RESULT:-0} == 0 ]]; }
audit() { :; }

cmd_port set 5555 >/dev/null
assert_eq "$GUEST_PORT" 5555
assert_ok grep -q '^GUEST_PORT=5555$' "$CONFIG_FILE"
assert_ok grep -q 'open:5555' <<<"$FIREWALL_EVENTS"
assert_ok grep -q 'remove:4444' <<<"$FIREWALL_EVENTS"

cmd_port remove >/dev/null
assert_eq "$GUEST_PORT_ENABLED" 0
assert_ok grep -q "^GUEST_PORT_ENABLED=0$" "$CONFIG_FILE"
assert_bad port_enabled
assert_eq "$(cmd_port show)" 'Guest Port: disabled'
assert_ok grep -q 'Maximum Guests: 5' <<<"$(cmd_limits show)"
assert_eq "$(cmd_admin_share show)" 'Admin Share: disabled'

ADMIN_SHARE_ENABLED=1
ADMIN_SHARE_USER=sftpadmin
write_config
assert_ok grep -q 'Administrator: sftpadmin' <<<"$(cmd_admin_share show)"
ADMIN_SHARE_ENABLED=0
ADMIN_SHARE_USER=''
write_config

APPLY_CONFIG_RESULT=1
if (cmd_port set 6666 >/dev/null 2>&1); then
  echo 'expected port-set rollback failure' >&2
  exit 1
fi
pass=$((pass+1))
assert_ok grep -q "^GUEST_PORT_ENABLED=0$" "$CONFIG_FILE"
APPLY_CONFIG_RESULT=0

ADMIN_SHARE_ENABLED=1
ADMIN_SHARE_USER=sftpadmin
assert_ok assert_contains "$(declare -f admin_group_access)" 'setfacl -R -m g:sftpctl-admins:rwX,m::rwX'
assert_ok assert_contains "$(declare -f cmd_admin_share)" 'Admin-share permissions repaired for all guest upload folders'
GUEST_PORT_ENABLED=1
render_ssh "$TEST_ROOT/rendered-ssh-admin.conf"
assert_ok grep -q 'ForceCommand internal-sftp -u 0007 -d /upload' "$TEST_ROOT/rendered-ssh-admin.conf"
render_samba "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^\[sftpctl-admin\]$' "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^   valid users = sftpadmin$' "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^   guest ok = no$' "$TEST_ROOT/rendered-smb.conf"

GUEST_PORT_ENABLED=0
render_ssh "$TEST_ROOT/rendered-ssh.conf"
assert_bad grep -q '^Port ' "$TEST_ROOT/rendered-ssh.conf"
assert_bad grep -q '^Match User ' "$TEST_ROOT/rendered-ssh.conf"
assert_ok grep -qx 'Match all' "$TEST_ROOT/rendered-ssh.conf"

echo "ok - $pass validation assertions"