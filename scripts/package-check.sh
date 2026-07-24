#!/usr/bin/env bash
set -Eeuo pipefail

# Run from the repository root on Debian/Ubuntu.
make test
test -x sftpctl || chmod 0755 sftpctl
echo 'Package readiness checks passed.'
