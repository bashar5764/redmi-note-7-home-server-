#!/usr/bin/env bash
set -euo pipefail

# Ensure binfmt_misc has qemu-aarch64 registered for cross-chroot execution inside privileged containers
if [[ -d /proc/sys/fs/binfmt_misc ]]; then
  if ! mountpoint -q /proc/sys/fs/binfmt_misc 2>/dev/null; then
    mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
  fi
  if [[ ! -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] && [[ -x /usr/sbin/update-binfmts ]]; then
    update-binfmts --enable qemu-aarch64 2>/dev/null || true
  fi
fi

# Refresh CA certificates if host bundle was mounted
if [[ -r /etc/ssl/certs/ca-certificates.crt ]]; then
  export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
  export GIT_SSL_CAINFO=/etc/ssl/certs/ca-certificates.crt
  export CURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt
  export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt
fi

git config --global --add safe.directory '*' 2>/dev/null || true

exec "$@"
