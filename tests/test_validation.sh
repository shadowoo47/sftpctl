#!/usr/bin/env bash
set -Eeuo pipefail

# Use isolated paths before loading the CLI, so these tests never touch host state.
TEST_ROOT=$(mktemp -d)
trap 'rm -rf -- "$TEST_ROOT"' EXIT
export SFTPCTL_CONFIG_DIR="$TEST_ROOT/etc"
export SFTPCTL_STATE_DIR="$TEST_ROOT/state"
export SFTPCTL_LOG_DIR="$TEST_ROOT/log"
export SFTPCTL_SFTP_ROOT="$TEST_ROOT/sftp"
export SFTPCTL_SSHD_CONFIG="$TEST_ROOT/ssh/sshd_config"
export SFTPCTL_SSH_DROPIN="$TEST_ROOT/ssh/sshd_config.d/99-sftpctl.conf"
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
mkdir -p "$USERS_DIR" "$STATE_DIR" "$(dirname "$SAMBA_CONF")" "$(dirname "$SSHD_CONFIG")" "$(dirname "$SSH_DROPIN")"
printf '# Port 22 is implied by OpenSSH.\n' >"$SSHD_CONFIG"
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
GUEST_PORT=4444
GUEST_PORT_ENABLED=1
render_ssh "$TEST_ROOT/rendered-ssh-admin.conf"
assert_ok grep -q 'ForceCommand internal-sftp -u 0007 -d /upload' "$TEST_ROOT/rendered-ssh-admin.conf"
assert_ok grep -qx 'Port 22' "$TEST_ROOT/rendered-ssh-admin.conf"
assert_ok grep -qx 'Port 4444' "$TEST_ROOT/rendered-ssh-admin.conf"
render_samba "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^\[sftpctl-admin\]$' "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^   valid users = sftpadmin$' "$TEST_ROOT/rendered-smb.conf"
assert_ok grep -q '^   guest ok = no$' "$TEST_ROOT/rendered-smb.conf"

printf 'Port 22\nPort 2222\n' >"$SSHD_CONFIG"
printf 'Port 2200\nPort 4444\n' >"$(dirname "$SSH_DROPIN")/10-admin.conf"
render_ssh "$TEST_ROOT/rendered-ssh-multiple-admin.conf"
assert_ok grep -qx 'Port 22' "$TEST_ROOT/rendered-ssh-multiple-admin.conf"
assert_ok grep -qx 'Port 2222' "$TEST_ROOT/rendered-ssh-multiple-admin.conf"
assert_ok grep -qx 'Port 2200' "$TEST_ROOT/rendered-ssh-multiple-admin.conf"
assert_ok grep -qx 'Port 4444' "$TEST_ROOT/rendered-ssh-multiple-admin.conf"
assert_eq "$(grep -cx 'Port 4444' "$TEST_ROOT/rendered-ssh-multiple-admin.conf")" 1

GUEST_PORT_ENABLED=0
render_ssh "$TEST_ROOT/rendered-ssh.conf"
assert_ok grep -qx 'Port 22' "$TEST_ROOT/rendered-ssh.conf"
assert_ok grep -qx 'Port 2222' "$TEST_ROOT/rendered-ssh.conf"
assert_ok grep -qx 'Port 2200' "$TEST_ROOT/rendered-ssh.conf"
assert_bad grep -qx 'Port 4444' "$TEST_ROOT/rendered-ssh.conf"
assert_bad grep -q '^Match User ' "$TEST_ROOT/rendered-ssh.conf"
assert_ok grep -qx 'Match all' "$TEST_ROOT/rendered-ssh.conf"

# Verification detects a missing rendered admin listener, including 22 inferred on fresh hosts.
printf '# Port 22 is implied by OpenSSH.\n' >"$SSHD_CONFIG"
rm -f "$(dirname "$SSH_DROPIN")/10-admin.conf"
GUEST_PORT=4444
GUEST_PORT_ENABLED=1
ADMIN_SHARE_ENABLED=0
ADMIN_SHARE_USER=''
write_config
mkdir -p "$SFTP_ROOT/nasa/upload"
render_ssh "$SSH_DROPIN"
sshd() { :; }
has() { [[ $1 == sshd ]]; }
stat() { printf 'root:755'; }
assert_ok cmd_verify
awk '$0 != "Port 22"' "$SSH_DROPIN" >"$TEST_ROOT/ssh-without-admin-port.conf"
mv "$TEST_ROOT/ssh-without-admin-port.conf" "$SSH_DROPIN"
if VERIFY_OUTPUT=$(cmd_verify); then
  echo 'expected verification to fail when the admin port is missing' >&2
  exit 1
fi
assert_ok grep -q 'FAIL admin port 22 missing from SSH drop-in' <<<"$VERIFY_OUTPUT"
unset -f sshd stat
has() { command -v "$1" >/dev/null 2>&1; }
DOCTOR_OUTPUT=$(cmd_doctor 2>&1)
assert_ok grep -q "sftpctl is inferring port 22; add 'Port 22' to $SSHD_CONFIG for clarity" <<<"$DOCTOR_OUTPUT"

# v0.2.0 metadata remains optional for v0.1.0 guests.
assert_eq "$(_days_until 2099-01-01 | tr -d '\n')" "$(_days_until 2099-01-01)"
assert_bad valid_expiry_date 2026-02-30
assert_ok valid_expiry_date 2028-02-29
assert_bad valid_quota 0
assert_ok valid_quota 001
assert_ok grep -q '^DISK_QUOTA_MB=$' <(write_guest_metadata /dev/stdout nasa 198.51.100.24 2026-01-01T00:00:00Z '' '')

GUEST_PORT_ENABLED=1
APPLY_CONFIG_RESULT=0
cmd_update_ip nasa 198.51.100.25 >/dev/null
assert_ok grep -q '^FRIEND_IP=198.51.100.25$' "$USERS_DIR/nasa.env"
assert_ok assert_contains "$(cmd_show nasa)" 'Disk Quota: unlimited'
assert_ok assert_contains "$(cmd_show nasa)" 'Expires: never'
assert_ok assert_contains "$(cmd_export)" '"username":"nasa"'
assert_bad valid_ipv4 999.1.1.1

# Quota checker audits threshold crossings and ignores guests without a quota.
printf 'USERNAME=quota\nFRIEND_IP=198.51.100.26\nCREATED_AT=2026-01-01T00:00:00Z\nDISK_QUOTA_MB=100\nEXPIRES_AT=\n' >"$USERS_DIR/quota.env"
mkdir -p "$SFTP_ROOT/quota/upload"
QUOTA_AUDIT=''
audit() { QUOTA_AUDIT+="$1:$2:$3:$4 "; }
du() { printf '95\t%s\n' "$2"; }
cmd_quota_check >/dev/null 2>&1
assert_ok assert_contains "$QUOTA_AUDIT" 'quota-warn:quota:warn:used=95MB limit=100MB'
unset -f du

# Archive metadata is parsed as data, never sourced as shell code.
META_FILE="$TEST_ROOT/meta.env"
write_guest_metadata "$META_FILE" luna 198.51.100.27 2026-01-01T00:00:00Z 100 2028-01-01
assert_ok read_backup_metadata "$META_FILE"
assert_eq "$USERNAME" luna
printf 'USERNAME=luna\nUSERNAME=duplicate\n' >"$META_FILE"
assert_bad read_backup_metadata "$META_FILE"

# Backup creates the documented members and rejects a missing destination.
mkdir -p "$SFTP_ROOT/nasa/upload" "$TEST_ROOT/backups"
printf 'hello\n' >"$SFTP_ROOT/nasa/upload/hello.txt"
audit() { :; }
cmd_backup nasa "$TEST_ROOT/backups" >/dev/null
BACKUP_FILE=$(find "$TEST_ROOT/backups" -name 'nasa-*.tar.gz' -print -quit)
assert_ok test -n "$BACKUP_FILE"
tar -tzf "$BACKUP_FILE" >/dev/null
pass=$((pass+1))
if (cmd_backup nasa "$TEST_ROOT/no-such-dir" >/dev/null 2>&1); then
  echo 'expected backup to reject missing destination' >&2
  exit 1
fi
pass=$((pass+1))

# Restore a trusted-format archive in the isolated filesystem using host-operation doubles.
RESTORE_SRC="$TEST_ROOT/restore-src"
mkdir -p "$RESTORE_SRC/upload"
write_guest_metadata "$RESTORE_SRC/meta.env" luna 198.51.100.27 2026-01-01T00:00:00Z '' ''
printf 'restored\n' >"$RESTORE_SRC/upload/file.txt"
tar -czf "$TEST_ROOT/luna.tar.gz" -C "$RESTORE_SRC" meta.env upload
getent() { return 1; }
useradd() { :; }
userdel() { :; }
mkdir() { command mkdir -p "${!#}"; }
chown() { :; }
chmod() { :; }
chpasswd() { cat >/dev/null; }
has() { return 1; }
apply_config() { return 0; }
server_ip() { printf '127.0.0.1'; }
read() {
  [[ $* == *-s* ]] || { builtin read "$@"; return; }
  local name=${!#}
  printf -v "$name" '%s' 'long-enough'
}
cmd_restore luna "$TEST_ROOT/luna.tar.gz" >/dev/null
assert_ok test -f "$SFTP_ROOT/luna/upload/file.txt"
assert_ok grep -q '^USERNAME=luna$' "$USERS_DIR/luna.env"
if (cmd_restore luna "$TEST_ROOT/luna.tar.gz" >/dev/null 2>&1); then
  echo 'expected restore to reject an existing user' >&2
  exit 1
fi
pass=$((pass+1))

# Password rotation and expiry use the same isolated host-operation doubles.
getent() { return 0; }
cmd_passwd luna >/dev/null
assert_ok grep -q '^USERNAME=luna$' "$USERS_DIR/luna.env"
has() { [[ $1 == chage ]]; }
chage() { :; }
cmd_set_expiry luna 2028-01-01 >/dev/null
assert_ok grep -q '^EXPIRES_AT=2028-01-01$' "$USERS_DIR/luna.env"
cmd_set_expiry luna never >/dev/null
assert_ok grep -q '^EXPIRES_AT=$' "$USERS_DIR/luna.env"
if (cmd_set_expiry luna 2026-02-30 >/dev/null 2>&1); then
  echo 'expected invalid expiry date to be rejected' >&2
  exit 1
fi
pass=$((pass+1))

echo "ok - $pass validation assertions"
