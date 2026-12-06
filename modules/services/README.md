# modules/services/

**Phase:** 7 (Extra Features), except `snapper.nix`, which landed early —
pulled forward once the desktop and laptop hosts were scaffolded with btrfs
and needed snapshot support alongside them.

Optional background services, each gated behind its own `config.features.x`
flag (see `modules/options.nix`):

- `snapper.nix` (`features.snapshots`) — file-level recovery via the
  `snapper` CLI, deliberately not wired into the bootloader.
- `backup.nix` (`features.backup`) — restic, daily, from the operator's
  home to the NAS's rest-server, then forget + prune (7 daily, 4 weekly,
  12 monthly). The repository URL (it holds the rest-server login) and the
  password come from the host's sops file.
- `docker.nix` (`features.docker`) — Docker Engine plus the Compose CLI
  plugin, socket-activated rather than started at boot. Note that the
  `docker` group it puts the operator in is root-equivalent by design; that
  is why this is a flag rather than something `base.nix` turns on.
- `libvirt.nix` (`features.virtualisation`) — libvirt/QEMU/KVM with
  virt-manager, swtpm and SPICE USB redirection, for trying distros and
  Linux From Scratch. Guest disks live in the `@vms` subvolume mounted at
  `/var/lib/libvirt/images`, so root's snapshots never pin them. The
  `libvirtd` group is root-equivalent, like `docker`.
- `tailscale.nix` (`features.tailscale`) — the daemon only. Joining a
  tailnet is an interactive step per machine and its state lives outside
  this repo, so a rebuilt host is *ready* to join, not joined.
- `printing.nix` (`features.printing`) — CUPS with driverless IPP plus
  Avahi/mDNS discovery. Vendor driver packages are deliberately not
  guessed at in advance.
- `moonshine.nix` (`features.moonshine`) — a headless Moonlight-compatible
  streaming server. Desktop only: it needs the GPU and the game library.
  Streams a full niri desktop, Steam Big Picture, Heroic in console mode and
  a remote poweroff, each inside its own isolated compositor. The two
  launchers are gated on `features.gaming` as well, since that flag is what
  installs them. Reachable over the tailnet only — the GameStream ports are
  deliberately not opened to the LAN.

The first four are enabled on the desktop and theseus, and so are
`kdeconnect.nix` and `libvirt.nix`; `moonshine.nix` is on the desktop alone, and the VM
deliberately runs none of them.

Full rationale: [`ARCHITECTURE.md`](../../ARCHITECTURE.md).
