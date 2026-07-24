#!/usr/bin/env bash
set -Eeuo pipefail

# Unit-test pure validators without loading the command dispatcher.
source <(sed '/^main "\$@"$/d' ./sftpctl)
pass=0
assert_ok() { "$@" || { echo "expected success: $*" >&2; exit 1; }; pass=$((pass+1)); }
assert_bad() { "$@" && { echo "expected failure: $*" >&2; exit 1; } || true; pass=$((pass+1)); }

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
assert_ok valid_password 'long-enough'
assert_bad valid_password $'line\nbreak'
assert_bad valid_password '💥notascii'
assert_ok protected root
assert_ok protected shadownu
assert_bad protected alice
echo "ok - $pass validation assertions"
