#!/usr/bin/env bash
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }

[[ $# == 2 ]] || fail "Usage: $0 INSTANCE_FLAKE_DIRECTORY WHOLE_DISK_DEVICE"
[[ $EUID == 0 ]] || fail "Run as root on the NixOS minimal installer."
[[ -d /iso || -d /run/initramfs/iso ]] ||
  fail "Boot the NixOS installer ISO before running this script."
[[ -f $1/flake.nix && -f $1/flake.lock ]] || fail "Lock the private instance flake first."
[[ -t 0 ]] || fail "Run interactively over the provider console or SSH with a TTY."

instance="path:$(realpath -- "$1")"
flake="$instance#nixosConfigurations.cloud-work.config"
disk=$(realpath -e -- "$2")
[[ -b $disk && $(lsblk -dnro TYPE "$disk") == disk ]] || fail "Select a whole block disk."

layout=$(nix eval --json --no-update-lock-file "$flake.disko.devices.disk" --apply 'builtins.attrNames')
[[ $layout == '["system"]' ]] || fail "Expected a single Disko disk named system."
configured=$(nix eval --raw --no-update-lock-file "$flake.disko.devices.disk.system.device")
[[ $(realpath -e -- "$configured") == "$disk" ]] ||
  fail "Selected disk does not match the Disko disk in the private instance flake."

boot_mode=bios
[[ ! -d /sys/firmware/efi ]] || boot_mode=uefi
[[ $(nix eval --raw --no-update-lock-file "$flake.cloudWork.storage.bootMode") == "$boot_mode" ]] ||
  fail "Private instance bootMode does not match the ISO firmware mode."

keys=$(nix eval --raw --no-update-lock-file "$flake.cloudWork.sshPublicKeys" --apply 'builtins.concatStringsSep "\n"')
[[ -n $keys ]] || fail "No SSH public keys configured."
while IFS= read -r key; do
  ssh-keygen -lf /dev/stdin <<<"$key"
done <<<"$keys"
printf 'Confirm one of these public-key fingerprints matches your client key.\n'

# Check the pinned system before touching the disk. nixos-install builds it
# in the mounted target store, keeping the large closure off the ISO tmpfs.
nix eval --raw --no-update-lock-file "$flake.system.build.toplevel.drvPath" >/dev/null
disko=$(nix build --no-link --print-out-paths --no-update-lock-file "$flake.system.build.diskoScript")
[[ -b $disk && $(realpath -e -- "$configured") == "$disk" ]] ||
  fail "The selected disk changed while the system was building."
[[ -z $(lsblk -nrpo MOUNTPOINTS "$disk" | tr -d '[:space:]') ]] ||
  fail "The selected disk has mounted filesystems or active swap."
if findmnt -rn -o TARGET | grep -E '^/mnt(/|$)' >/dev/null; then
  fail "Unmount existing install filesystems under /mnt first."
fi

lsblk -o NAME,PATH,TYPE,SIZE,FSTYPE,MODEL,SERIAL,MOUNTPOINTS "$disk"
printf 'This erases all data on %s and installs cloud-work.\n' "$disk"
read -r -p "Type ERASE $disk to continue: " confirmation
[[ $confirmation == "ERASE $disk" ]] || fail "Cancelled without changing the disk."

"$disko"
nixos-install --root /mnt --flake "$instance#cloud-work" \
  --no-update-lock-file --no-root-passwd --no-channel-copy --max-jobs 2 --cores 2
printf 'Set a console password for alextserepov with nixos-enter before rebooting.\n'
