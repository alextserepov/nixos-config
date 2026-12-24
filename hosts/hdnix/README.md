# hdnix on CloudSat

Run the helpers at the repository root with Git, Nix and flakes on NixOS or
macOS. Use a single provisioning client. Each command accepts `-- --dry-run`
for an offline preview. No account is needed for the local VM build.

```sh
nix build --no-link .#nixosConfigurations.hdnix.config.virtualisation.vmVariant.system.build.toplevel
nix run .#hdnix-up -- --dry-run
```

The [stable release](https://nixos.org/download/) and matching Home Manager
are pinned separately to 26.11. The [provider image](https://cloudsat.io/os/nixos)
is 26.05. Preserve the installed system.stateVersion even when upgrading.
The repository deliberately lacks the real root mount and bootloader.
The VM build uses NixOS's test hardware. Never switch that variant on a server.

## Order and bootstrap

1. Register your public key in CloudSat. Check its fingerprint and numeric ID.
   Load the private key into your local SSH agent. Supply CLOUDSAT_TOKEN through
   a password manager or a silent prompt in Bash. Keep tracing off. Use write
   scope only for creation and deletion, read scope for other helpers.
2. Review [plans](https://cloudsat.io/api/v1/plans), [regions](https://cloudsat.io/api/v1/regions)
   and [images](https://cloudsat.io/api/v1/images). The default cloud-32g has
   12 vCPUs, 32 GiB and 750 GB. Set CLOUDSAT_REGION=ams1 for Amsterdam instead
   of fra1 (Frankfurt). CLOUDSAT_PLAN can select an equivalent size.
   [Nested AMD-V](https://cloudsat.io/nested-virtualization) adds 11%.
   The [API](https://cloudsat.io/docs/api) requires balance for 120 hours.
   Status estimates elapsed hours times the order rate including that surcharge.
3. Run the following only when ready to pay. Creation requires typing `create`.

```bash
read -rsp 'CloudSat token: ' CLOUDSAT_TOKEN
export CLOUDSAT_TOKEN
read -rp 'CloudSat public key ID: ' CLOUDSAT_SSH_KEY_ID
export CLOUDSAT_SSH_KEY_ID
nix run .#hdnix-up
nix run .#hdnix-status
```

State lives in `${XDG_STATE_HOME:-~/.local/state}/hdnix/server.json`.
Re-running up resumes an existing order and waits for an SSH banner. After an
ambiguous response, check the console before touching state. If charged, verify
the unique order and recover its `id` in the pending JSON. Remove a pending file
only after confirming no server exists. Never order concurrently from two clients.

### First login on the actual image

Verify the SSH host key out of band using the provider console. Connect to the
numeric IPv4 as root and pin its key in known_hosts. Helpers enforce strict
checking for that address. Optionally add an SSH alias `hdnix` with that HostName
and User alextserepov. Keep console access and the original login until a new
login and sudo both work.

* Inspect `nixos-version`, `/etc/nixos`, `findmnt`, `lsblk -f`, `ip route`,
  DNS, boot mode, initrd drivers, cloud services and current stateVersion.
  Stop if the image is newer than the pins. Back up the original configuration.
* In the **existing image configuration**, add a normal alextserepov account
  with wheel and kvm, the designated public key and hostname hdnix. Keep
  existing boot, network and SSH access. Apply with the image's rebuild
  method, set a local sudo password with `passwd alextserepov` and test a
  fresh login and `sudo -v`. The final system disables root SSH and remote
  passwords. Never put a password or hash in a Nix file.
* Create root-owned `/etc/hdnix` with readable, non-secret files. Put the exact
  CloudSat ID alone in `server-id`. Copy the actual `hardware-configuration.nix`
  there or review `nixos-generate-config --show-hardware-config` on this server.
  Create `platform.nix` from the remaining boot, network, filesystem and
  provider settings plus the actual `system.stateVersion`. The flake imports
  both files. Avoid duplicate imports and inline any necessary local modules.
  Inspect every setting for secrets. To restrict login to the designated key,
  set `users.users.alextserepov.openssh.authorizedKeys.keys = lib.mkForce [ "YOUR PUBLIC KEY" ];`
  inside that module with `lib` in its arguments. Otherwise the shared base
  public key also grants access. Review existing authorized_keys.
* Check `findmnt -T /var/lib` and free space. ext4 and XFS get a 16 GiB swapfile.
  For other filesystems configure supported disk swap in platform.nix. Avoid
  duplicate devices and check `swapon --show` after reboot.

## Deploy and connect

Commit the reviewed host changes first. From Linux or macOS run
`nix run .#hdnix-deploy`. It uploads selected sources from **HEAD** over SSH,
checks the API identity, server-id, OS, architecture and hostname, and copies
the two reviewed modules into a fresh staging directory. It builds and switches
there via interactive sudo and checks services and hardware. Keep a second
session open. A failed post-switch check does not roll back. Reboot after the
first switch for the new kernel, reconnect, then repeat `hdnix-check`.
Use the previous generation from the console if boot or networking fails.

For manual deployment use a clean **non-Git** staging tree on the build client
with both reviewed files in hosts/hdnix. Git flakes omit ignored files.
Never use a path flake over a checkout containing credentials. On the server
run the first command. From a NixOS workstation with nixos-rebuild-ng use
the second. The macOS helper runs the server's own nixos-rebuild.

```sh
sudo nixos-rebuild switch --flake .#hdnix
nixos-rebuild switch --flake .#hdnix --target-host alextserepov@hdnix \
  --build-host alextserepov@hdnix --sudo --ask-sudo-password
```

Run `nix run .#hdnix-connect` to hold the tunnel and open Screen Sharing on
macOS. Alternatively use two terminals with the SSH alias.

```sh
ssh -N -L 5901:127.0.0.1:5900 alextserepov@hdnix
open vnc://localhost:5901
```

Only SSH should be public. Local processes on this single-user host can
access the unauthenticated VNC socket. Check `ss -ltn` for 127.0.0.1:5900,
test keyboard, mouse and text clipboard in both directions and reconnect
after dropping SSH. Try a standard VNC client through the same tunnel if
Screen Sharing negotiation fails. Check `journalctl --user -u headless-sway -u wayvnc`.
Mod4+Return launches Cosmic Terminal, Mod4+Shift+Return launches Foot.
Change HEADLESS-1 mode in desktop.nix. [Sunshine](https://docs.lizardbyte.dev/projects/sunshine/latest/)
and Moonlight are a future experiment if latency warrants the CPU cost of encoding.

## Work and acceptance

Use `ssh -t hdnix tmux new -As dev`. For four independent working trees
run this once from a clean Git repository with a local branch checked out.

```bash
for i in 1 2 3 4; do
  git worktree add -b "task-$i" "../task-$i" HEAD
  tmux new-session -d -s "task-$i" -c "$PWD/../task-$i" codex
done
tmux attach -t task-1
```

Authenticate on the host as needed. Each process has its own branch and
directory. Use separate private CODEX_HOME directories for separate profiles.
Use `ssh hdnix 'cd ~/project && nix build'` on a synced checkout or
`nix build --store ssh-ng://alextserepov@hdnix nixpkgs#legacyPackages.x86_64-linux.hello` for remote
store builds. Keep signing keys on trusted machines. Use signed caches for
sharing outputs. Avoid granting broad Nix trusted-user privileges.

Monitor `htop`, `vmstat 2`, `free -h`, `df -h /nix` and `ncdu`.
Start at three parallel Nix jobs with four cores per job. During VM runs try
`nix build -j 2 --cores 3` and `CARGO_BUILD_JOBS=2` for each Cargo process.
Adjust configuration.nix for persistent changes. Weekly GC removes old
generations after 14 days. Protect important outputs with GC roots until copied.

Run `hdnix-check` as alextserepov. It requires SVM, Landlock ABI 6 or newer,
seccomp, KVM permissions and a guest executing an OUT instruction under forced
KVM. For final acceptance use a clean AgentSec checkout at the exact candidate
SHA, no production credentials, and its pinned microvm.nix runners. Follow the
[current gate](https://github.com/alextserepov/agentsec/blob/develop/docs/microvm-gate.md)
and [extended suite](https://github.com/alextserepov/agentsec/blob/develop/docs/m2-topology.md).

```bash
git rev-parse HEAD
nix build path:.#guest --no-update-lock-file --out-link /tmp/agentsec-m2-agent-runner
nix build path:.#resource-guest --no-update-lock-file --out-link /tmp/agentsec-m2-resource-runner
nix develop path:. -c cargo build --locked --features integration-test-provider
nix develop path:. -c python3 scripts/microvm_integration.py \
  --cli target/debug/agentctl --runner /tmp/agentsec-m2-agent-runner \
  --resource-runner /tmp/agentsec-m2-resource-runner \
  --diagnostics-dir /tmp/agentsec-m2-diagnostics
git rev-parse HEAD
```

Retain the SHA, logs, KVM evidence, phase results and cleanup evidence.
Skipped or emulated runs do not establish hardware acceptance.

## Before deletion

Check all worktrees with `git worktree list` and `git status -sb`. Push
branches and tags, securely copy untracked files and binary diffs, and verify
the destination. Export needed Nix outputs with `nix copy` to a persistent
cache. Copy reviewed AgentSec diagnostics and release artifacts off-host.
Selectively back up Codex sessions, desktop documents, bookmarks and settings
to encrypted storage. Exclude credentials, auth.json, cookies, keys and guest
disks. Sign out and revoke temporary credentials. Avoid credential-bearing images.

Run `nix run .#hdnix-down`, verify the address and type `delete <server-id>`.
Deletion also removes snapshots. Power-off continues billing. The helper waits
for disappearance from the account list before removing state. If interrupted,
reconcile in the console. Unset CLOUDSAT_TOKEN and remove stale SSH aliases.
