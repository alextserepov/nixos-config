#!/usr/bin/env bash
set -euo pipefail

uname -srmo
free -h
df -h / /nix /var
[[ $(uname -m) == x86_64 && $EUID != 0 ]] || {
  echo "Run as an ordinary x86_64 Linux user" >&2
  exit 1
}
python3 - <<'PY'
import ctypes
import os

# x86_64 landlock_create_ruleset(NULL, 0, LANDLOCK_CREATE_RULESET_VERSION)
libc = ctypes.CDLL(None, use_errno=True)
abi = libc.syscall(444, None, 0, 1)
if abi < 0:
    raise SystemExit(os.strerror(ctypes.get_errno()))
print("Landlock ABI", abi)
if abi < 6:
    raise SystemExit("Landlock ABI 6 required")
PY
test -r /proc/sys/kernel/seccomp/actions_avail
cat /proc/sys/kernel/seccomp/actions_avail
grep -qw svm /proc/cpuinfo || { echo "Missing AMD-V (svm)" >&2; exit 1; }
[[ -c /dev/kvm && -r /dev/kvm && -w /dev/kvm ]] || {
  echo "Missing KVM device or permissions" >&2
  exit 1
}

# A 64 KiB BIOS whose reset vector sends 42 to isa-debug-exit.
# QEMU returns (42 << 1) | 1 only after the vCPU executes the OUT.
bios=$(mktemp)
trap 'rm -f "$bios"' EXIT
truncate -s 65536 "$bios"
printf '\xb0\x2a\xe6\xf4\xf4' | dd of="$bios" bs=1 seek=65520 conv=notrunc status=none
rc=0
timeout -k 2 15 qemu-system-x86_64 -accel kvm -cpu host -m 64M \
  -nodefaults -display none -no-reboot -bios "$bios" \
  -device isa-debug-exit,iobase=0xf4,iosize=1 || rc=$?
[[ $rc == 85 ]] || { echo "KVM guest failed (exit $rc)" >&2; exit 1; }
echo "AMD-V and KVM guest execution OK"
