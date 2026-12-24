#!/usr/bin/env bash
set -euo pipefail

# QMP is exposed only through this pipe. The test guest starts paused and
# has no devices, network or disk images.
response=$(
  printf '%s\n' '{"execute":"qmp_capabilities"}' \
    '{"execute":"query-kvm","id":"kvm"}' '{"execute":"quit"}' |
    timeout 15s qemu-system-x86_64 -machine q35,accel=kvm -cpu host \
      -smp 1 -m 256 -nodefaults -display none -monitor none -serial none -S -qmp stdio
)
jq -es 'any(.[]; .id == "kvm" and .return.enabled == true and .return.present == true)' <<<"$response"
