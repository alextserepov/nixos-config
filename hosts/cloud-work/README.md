# cloud-work on Advin

The target is an x86-64 Advin KVM Standard 2 VPS in Nuremberg with four AMD
EPYC vCPUs, 16 GB RAM, 128 GB storage, nested KVM and no dedicated GPU. The
public flake pins NixOS and Home Manager 26.11 independently of the other hosts.
The private instance flake supplies the disk, boot mode, network, SSH public
keys and generated hardware module.

## Install from a booted NixOS 26.11 minimal ISO

1. Keep the provider's VNC console open and verify access to the already
   running ISO SSH service. From the ISO, enter a root shell and inspect the
   actual firmware, NIC and disks.

   ```bash
   sudo -i
   export NIX_CONFIG='experimental-features = nix-command flakes'
   uname -m
   if test -d /sys/firmware/efi; then echo uefi; else echo bios; fi
   ip -br link
   ip -br -4 addr
   ip -4 route
   cat /etc/resolv.conf
   lsblk -e7 -o NAME,PATH,TYPE,SIZE,FSTYPE,MODEL,SERIAL,MOUNTPOINTS
   ls -l /dev/disk/by-id
   ```

2. Take the primary address, CIDR prefix, gateway and DNS servers from the
   Advin control panel. Keep the ISO's working network if it matches these
   values. If you need to bring it up again, use the provider console so
   changing the interface cannot cut off your only access. For the initial
   instance the link is `ens18`. Replace the documentation addresses below.

   ```bash
   ip link set ens18 up
   ip -4 address replace 192.0.2.10/24 dev ens18
   ip -4 route replace default via 192.0.2.1 dev ens18 onlink src 192.0.2.10
   # With systemd-resolved running
   resolvectl dns ens18 1.1.1.1 9.9.9.9
   resolvectl domain ens18 '~.'
   # On an ISO without resolved, set the nameserver lines in /etc/resolv.conf instead.
   getent ahostsv4 github.com
   ```

   Start with the primary address. The installed host uses static networkd
   configuration and supports off-subnet gateways. Rent the floating address
   separately and attach it to the instance from the provider panel before
   setting `network.floating`. It stays a secondary address. With
   `sourceRouting = true`, replies sourced from it use table 100 and its own
   gateway. The primary gateway remains the default for ordinary outbound
   traffic. A replacement VPS needs its new primary allocation and possibly
   a different interface and floating gateway.

3. Check out the public configuration at the reviewed revision. Copy the
   example into a separate private, root-owned directory. In that copy,
   pin `inputs.workstation.url` to
   `github:alextserepov/nixos-config/FULL_REVIEWED_COMMIT_SHA`. If testing a
   committed local checkout, use `git+file:///root/nixos-config?rev=FULL_REVIEWED_COMMIT_SHA`.
   Use the same revision for the bootstrap script.

   ```bash
   git clone https://github.com/alextserepov/nixos-config.git /root/nixos-config
   cd /root/nixos-config
   git checkout --detach FULL_REVIEWED_COMMIT_SHA
   install -d -m 0700 /root/cloud-work-instance
   install -m 0600 hosts/cloud-work/instance-example/*.nix /root/cloud-work-instance/
   nixos-generate-config --show-hardware-config --no-filesystems \
     > /root/cloud-work-instance/hardware-configuration.nix
   chmod 600 /root/cloud-work-instance/hardware-configuration.nix
   ```

   Review the generated initrd drivers and `x86_64-linux` setting. Disko
   supplies the filesystems. Edit `instance.nix` with the observed boot mode,
   the whole disk path (prefer a verified `/dev/disk/by-id/…` link), the real
   network data, and the dedicated AgentSec client **public** key. Keep the
   instance directory limited to the shown Nix files and lock file. Nix can
   copy flake sources and generated configuration to the readable Nix store.
   Keep private keys, passwords, tokens and source checkouts outside that
   directory. Keep the instance files and lock in your private backups.

4. Lock the instance flake, then run the bootstrap script with the same disk
   explicitly on the command line. It checks firmware mode, disk identity
   and SSH key fingerprints and evaluates the system before prompting for an
   exact erase confirmation. Use the actual disk path in place of the example.

   ```bash
   nix flake lock path:/root/cloud-work-instance
   bash scripts/cloud-work/install.sh /root/cloud-work-instance \
     /dev/disk/by-id/REPLACE_WITH_WHOLE_DISK_ID
   ```

   For a manual installation, evaluate
   `path:/root/cloud-work-instance#nixosConfigurations.cloud-work.config.system.build.toplevel.drvPath`
   and build the `…config.system.build.diskoScript` output with
   `nix build --no-link --print-out-paths`. After explicitly confirming the
   disk and that its partitions are unmounted, run the returned Disko script.
   It erases, formats and mounts the specified disk under `/mnt`. The
   installer builds in the target Nix store, leaving the full closure off
   the ISO's RAM-backed store. If installation fails after a successful
   partition and mount, retry just the following command.

   ```bash
   nixos-install --root /mnt --flake path:/root/cloud-work-instance#cloud-work \
     --no-update-lock-file --no-root-passwd --no-channel-copy --max-jobs 2 --cores 2
   ```

   The UEFI layout has a FAT ESP and uses systemd-boot's fallback EFI path.
   BIOS installs GRUB on the chosen disk with a GPT BIOS boot partition.

5. Before rebooting, set the normal user's local console password
   interactively and preserve the private instance flake. Verify the intended
   public key against the bootstrap output and verify the installed SSH host
   key from the still-trusted ISO session or provider console.

   ```bash
   nixos-enter --root /mnt -c 'passwd alextserepov'
   install -d -m 0700 /mnt/etc/nixos/cloud-work-instance
   install -m 0600 /root/cloud-work-instance/{flake.nix,flake.lock,instance.nix,hardware-configuration.nix} \
     /mnt/etc/nixos/cloud-work-instance/
   install -d -m 0755 /mnt/etc/ssh
   ssh-keygen -A -f /mnt
   ssh-keygen -lf /mnt/etc/ssh/ssh_host_ed25519_key.pub
   cat /mnt/etc/ssh/ssh_host_ed25519_key.pub
   ```

   Save the host public key on the client through the verified ISO connection
   or provider console. The installed SSH service uses only the configured
   public keys for `alextserepov`. Wheel has passwordless sudo so the same
   authenticated user can administer the system. Keep the provider console
   available until you've tested both console login and SSH plus sudo.

6. Close any shell working under `/mnt`, flush and unmount the target
   filesystems, and detach the ISO in the provider panel. If the panel can
   only detach it with the VPS off, power off and boot the disk from the panel.

   ```bash
   cd /
   sync
   umount -R /mnt
   reboot
   ```

   After boot, use the console to confirm that `findmnt /` shows the disk's
   ext4 filesystem and `nixos-version` reports 26.11. From an independently
   verified SSH client, check `sudo -n true`, the IP routes and DNS. Keep the
   console as a recovery path. If networking is unreachable, use the console
   to fix the private instance settings or boot the ISO to repair the disk.

### Rebuild and optional Tailscale

Edit the root-owned instance configuration under
`/etc/nixos/cloud-work-instance`. For upstream changes, explicitly choose the
new public flake revision and run
`sudo nix flake update --flake path:/etc/nixos/cloud-work-instance workstation`.
Review the lock diff before deploying. For networking changes, keep the
provider console open and test from a second SSH connection.

```bash
sudo nixos-rebuild build --flake path:/etc/nixos/cloud-work-instance#cloud-work
sudo nixos-rebuild test --flake path:/etc/nixos/cloud-work-instance#cloud-work
sudo nixos-rebuild switch --flake path:/etc/nixos/cloud-work-instance#cloud-work
```

Set `cloudWork.tailscale.enable = true` only if desired. After rebuilding,
run `sudo tailscale up` and authenticate interactively under the AgentSec
tailnet identity. The same SSH tunnel can use the tailnet address. Preserve
host key verification when changing the connection address.

## Remote desktop

Create a dedicated client SSH alias. Set `HostName` to the verified primary,
floating or optional Tailscale address, and use the exact host public key
obtained from the provider console or verified installer SSH. The
`~/.ssh/known_hosts.cloud-work` line should contain
`cloud-work` followed by the installed `ssh-ed25519` public key and no comment.

```sshconfig
Host cloud-work
    HostName 192.0.2.10
    User alextserepov
    IdentityFile ~/.ssh/id_ed25519_agentsec
    IdentitiesOnly yes
    HostKeyAlias cloud-work
    UserKnownHostsFile ~/.ssh/known_hosts.cloud-work
    StrictHostKeyChecking yes
```

On recreation, retrieve the new fingerprint and public key over the provider
console or verified installer SSH before replacing the dedicated known-hosts
entry. A retained floating IP can legitimately serve a new host key. Verify
the replacement independently before trusting it. If you kept the old machine
and only changed its address, retain its verified alias and key.

On either client OS, keep this tunnel open while using the desktop.

```bash
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:5900:127.0.0.1:5900 cloud-work
```

- **macOS** Open TigerVNC Viewer and connect to `127.0.0.1::5900`. Use the
  actual-port syntax (two colons). Apple Screen Sharing can also be tried
  with `open vnc://127.0.0.1:5900`. Test clipboard and modifier forwarding
  with your client. If a viewer captures Command+Space or other host
  shortcuts, enable its keyboard grab or use a client mapping that sends
  Super for the remote `Mod4`. Avoid sharing the local forwarded port.
- **Linux** Run `vncviewer 127.0.0.1::5900` with TigerVNC. If local port 5900
  is in use, change the first port in the SSH `-L` option and use that port
  in the viewer. If your local window manager grabs shortcuts, enable the
  viewer's keyboard grab.

Sway runs as a lingering user service and owns the `HEADLESS-1` display.
The output starts powered on with a solid background. WayVNC waits for the
powered output and its Wayland socket. Its listener accepts
local connections on IPv4 loopback only. The SSH tunnel provides
authentication and encryption. Treat other software on the VPS and client
as local trusted users of the listener. Clipboard sync is standard VNC text
clipboard, including between Wayland and XWayland applications. Turn off
clipboard sharing in the viewer when handling sensitive text.

The cloud bar shows CPU, RAM, free disk space, local time and the wired
address. The laptop's Wi-Fi, Hyprlock and wlogout shortcuts are omitted
from the headless session. Close the viewer to leave the desktop running,
or administer the session over SSH. Run `bindpeek --list` in the desktop
terminal to see bindings. Its hold-to-show overlay reads physical evdev
devices, while WayVNC sends Wayland virtual keyboard events.

### Fixed and dynamic display modes

The startup mode is **1440×900**. Existing instance modules that explicitly
set another width or height keep those values. Set `cloudWork.resolution.width`
and `.height` in the instance module to choose a different startup mode.

- **Fixed (default)** Keep `cloudWork.resolution.allowClientResize = false` and
  turn off **Resize remote session to the local window** in TigerVNC
  (`RemoteResize=0`). You can enter full screen at the same remote
  resolution. Fixed mode keeps the framebuffer size predictable on larger
  monitors.
- **Dynamic** Set `cloudWork.resolution.allowClientResize = true` and enable
  **Resize remote session to the local window** (`RemoteResize=1`) in
  TigerVNC. On either operating system, move the viewer to the desired
  monitor in windowed mode, then enter full screen with **Current monitor**
  (`FullScreenMode=Current`). The VPS has one virtual output. Use one viewer
  for resize requests and confirm the remote size after moving between displays.
  [TigerVNC viewer options](https://tigervnc.org/doc/vncviewer.html)

Dynamic mode uses a NeatVNC compatibility patch for TigerVNC releases that
assign a new monitor ID when entering full screen. Some releases log a resize
warning while the request is still in progress. Check the resulting mode
before treating that warning as a failure.
[Upstream resize discussion](https://github.com/TigerVNC/tigervnc/issues/2085)

Check the current remote mode over SSH.

```bash
wayvncctl --socket="$XDG_RUNTIME_DIR/cloud-work-sway/wayvncctl" output-list
```

After rebuilding with a new display policy, restart the desktop from SSH
with `systemctl --user restart cloud-work-sway` to return to its configured
startup mode. This closes graphical applications. Closing the viewer or
restarting only `cloud-work-wayvnc` leaves the Sway applications running.

### Software rendering performance

Sway uses Pixman and WayVNC captures without GPU features. Keep the solid
background and start at fixed 1440×900, which has 37.5% fewer pixels than
1920×1080. The default `cloudWork.wayvnc.maxFps` is 30. Compare 20 FPS if
scrolling or resizing competes with builds or VMs. Apply frame-rate-only
changes by rebuilding and restarting just WayVNC. Start with TigerVNC's
automatic encoding. Measure CPU, throughput and input delay before changing
compression or color settings. Higher compression can shift load from the
network to the VPS CPU. [WayVNC options](https://manpages.ubuntu.com/manpages/tenacious/man1/wayvnc.1.html)
[TigerVNC encoding options](https://tigervnc.org/doc/vncviewer.html)

## Back up before deleting the VPS

Record the public and private flake pins and retain the instance module and
hardware configuration. Back up home data you need, including local branch
commits, untracked work, project configurations, and Desktop settings as
appropriate. Stop AgentSec workloads cleanly before backing up their state
(default `~/.local/state/agentctl`, or `$AGENTCTL_STATE_DIR`) including guest
disks, workspace data, policy, profiles and audit logs. Restore with the
matching product revision and follow its image re-preparation instructions
for store paths and GC roots. Build products and ordinary Nix store data can
be recreated. Retain the independent floating-IP allocation in the provider
panel and detach it before deleting the VPS.

Use the AgentSec credential account and dedicated client and GitHub identities.
Set Git identity per repository. Use `age`/`sops` and an encrypted private
backup for any credentials that need recovery, with decryption material kept
outside the workstation configuration. Avoid copying employer account state.
