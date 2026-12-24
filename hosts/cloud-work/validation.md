# cloud-work acceptance checks

Record the public and private flake lock revisions, VPS plan and firmware,
Linux kernel, viewer/version and round-trip network latency. Save numeric
samples and elapsed times for idle, builds, five running guests, and the
combined load. Repeat with the same input revisions and display mode.

## Automated checks without a VPS

- Run `git diff --check` and `bash -n scripts/cloud-work/install.sh
  scripts/cloud-work/check-kvm.sh`.
- Evaluate `config.system.build.toplevel.drvPath` for `work` and
  `arm-builder`, and `config.system.build.sdImage.drvPath` for `rpi4`
  and `rpi-hsm`. The repository's bare `cpx62` target requires an
  additional root filesystem declaration to evaluate its toplevel.
  Compare it with the unchanged base or extend it with its existing private
  hardware module.
- From the private flake, evaluate and build the system and Disko
  derivations. Repeat for BIOS and UEFI fixtures, first without a floating
  IP and then with a secondary IP and source policy routing. Inspect the
  generated networkd configuration and SSH settings. Confirm only SSH is
  allowed through the public firewall and the VNC listener uses loopback.
  Build Disko's output without executing it on the validation machine.

## Automated checks on the VPS

Run as `alextserepov` via the verified SSH alias. Check after both an install
and a reboot, without first logging in to the local console.

```bash
systemctl --user status cloud-work-sway cloud-work-wayvnc
systemctl --user show cloud-work-sway cloud-work-wayvnc \
  -p ActiveEnterTimestamp -p MainPID -p MemoryCurrent -p NRestarts
journalctl -b --user -u cloud-work-sway -u cloud-work-wayvnc
wayvncctl --socket="$XDG_RUNTIME_DIR/cloud-work-sway/wayvncctl" output-list
ss -lntp
ip -4 address
ip -4 route
ip -4 rule
sudo -n true
bash scripts/cloud-work/check-kvm.sh
```

The VNC listener must be `127.0.0.1:5900`, and QEMU's QMP probe must return
true for both KVM present and enabled while running without sudo. A /dev/kvm
node alone is insufficient. If KVM is unavailable, check `lscpu`,
`lsmod | grep kvm`, `stat /dev/kvm`, `id`, and
`sudo journalctl -k -b | grep -i kvm`. The provider must expose AMD SVM to
the VPS. The probe requires KVM and has no TCG fallback. If configured,
verify that both Advin addresses accept SSH and check routing with
`ip -4 route get CLIENT_IP from FLOATING_IP`.

Record a 60-second baseline with the VNC client connected at 1920×1080.
Repeat while building, while all five VMs are active, then while building
with the VMs active. Start one sample per terminal if collecting
simultaneously.

```bash
free -h
df -h / /nix/store
swapon --show
vmstat 1 60
iostat -xz 1 60
sar -n DEV 1 60
cat /proc/pressure/{cpu,memory,io}
```

Track idle memory, `MemAvailable`, CPU usage and steal, disk utilization and
latency, interface throughput, swap-in/out and service restart counts.
Expect no sustained swap traffic, OOM kills or unexplained service restarts.
Start with just the configured 4 GiB zram. Some optional AgentSec workloads
document higher host admission thresholds. Record an admission failure and
use a larger test host or an explicitly sized temporary swap allocation when
the upstream test requires it.

### Build and run AgentSec

Clone the three repositories as the normal user outside the instance flake.
Use approved matching Core and Desktop commits and record the full SHAs.
Use private project credentials where needed. Keep project checkouts and
their derivations off public binary caches.

| Repository | Procedure |
| --- | --- |
| [agentsec](https://github.com/alextserepov/agentsec/blob/develop/docs/usage-nixos.md) | Run `nix build path:.#agentsec --no-update-lock-file`. Use `nix develop path:.` for the upstream Cargo toolchain and tests. The standard CLI stores state under `$AGENTCTL_STATE_DIR` or `~/.local/state/agentctl`. |
| [agentsec-desktop](https://github.com/alextserepov/agentsec-desktop) | Run `nix build . --no-update-lock-file` for the client and `nix build .#checked --no-update-lock-file` for standalone tests. Launch `./result/bin/agentsec-desktop` from the VNC desktop with the matching Core `result/bin` on PATH. The Linux client runs through XWayland. |
| [agentsec-infra](https://github.com/alextserepov/agentsec-infra) | Use its `nix develop` shell for release infrastructure development. Follow its documented local checks. Release publication and builder provisioning are separate operations. |

For a clean, credential-free Core smoke run, follow the upstream NixOS
getting-started sequence with a disposable `AGENTCTL_STATE_DIR`. Prepare a
local image, start one guest, wait for a successful `echo` through the guest
task channel, and stop and delete the test guest. The standard real-KVM
suite additionally verifies the QEMU KVM file descriptors. Run the exact
candidate using the [Core real-KVM gate](https://github.com/alextserepov/agentsec/blob/develop/docs/microvm-gate.md#run-the-standard-regression).

```bash
runner_dir=$(mktemp -d)
nix build path:.#guest --no-update-lock-file --out-link "$runner_dir/guest"
nix develop path:. -c cargo build --locked --features integration-test-provider
nix develop path:. -c python3 scripts/microvm_integration.py \
  --cli target/debug/agentctl --runner "$runner_dir/guest" \
  --diagnostics-dir "$runner_dir/diagnostics"
```

For the packaged Desktop real-KVM smoke, prepare the matching Core CLI on
PATH and build Desktop's default output to `result`, then follow its
`bash scripts/packaged_gui_kvm_demo.sh result` procedure. Record elapsed
times, real-KVM evidence, phase results and lifecycle cleanup.

In a separate disposable workspace, use the project's
[resource and IPC procedure](https://github.com/alextserepov/agentsec/blob/develop/docs/mcp-resource.md)
to prepare agent, resource and IVC images of the same revision. Configure
Alice and Bob as agents and Vault and Clock as separate resources with the
reviewed upstream service routes. Use the actual instance IDs in the
manifest. Apply it while workloads are stopped, start the resource and
agent VMs through AgentSec, and confirm the managed mediator also runs.
Check all five QEMU processes and their KVM descriptors. Verify an agent
task, a permitted resource call, and a denied call from an agent without
the grant while both resources remain active. Record readiness, guest
memory budgets and cleanup. Use only disposable test state and dummy or
non-production credentials for this acceptance run.

## Human checks on the VPS

- Open the provider console and verify local login still works. Test SSH
  plus sudo independently. Check the Advin floating address again after
  attachment or recreation.
- Reboot, record time from SSH readiness to the first interactive
  1920×1080 desktop, then check i3status, Wofi, Cosmic Terminal, Thunar,
  `bindpeek --list`, SwayOSD and an XWayland client. Verify desktop recovery after
  a service restart and confirm that the display is available before
  anyone logs in at the provider console.
- Test macOS and Linux viewers. Use `wev` in the desktop to see Super,
  Shift, Ctrl and Alt arrive. Test `Mod4+Return`, `Mod4+e`, tiling,
  layout switching with Alt+Shift, and typing Finnish and Russian in
  Cosmic Terminal. Copy a short Unicode string in both directions, including
  between the remote Wayland terminal and a remote XWayland app.
- Compare idle and combined-load interactivity using the same viewer and
  network. Open Wofi, type and scroll in a terminal, switch workspaces and
  drag a window. Record visible stalls and approximate input-to-screen delay.
  Accept the run when typing/window switching remain usable throughout the
  five-VM workload and builds, with no recurring multi-second freezes.
- Leave a terminal window open. Close the VNC client and SSH tunnel, then
  reconnect and confirm the terminal state persists. Run
  `systemctl --user restart cloud-work-wayvnc` and repeat. Reboot and
  confirm a fresh desktop starts automatically and saved project data is
  present. Record the reboot result separately from session reconnection.
