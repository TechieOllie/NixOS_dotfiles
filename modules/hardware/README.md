# modules/hardware/

**Phase:** 7 (Extra Features). New directory, introduced with
`controllers.nix` (Xbox controller drivers, removed 2026-12-24: wired pads use
the kernel's own `xpad`).

Modules for *classes* of hardware a machine may or may not have — always
gated on a feature flag, never on a hostname. Hardware that is specific to
one machine does **not** belong here: the VM's `spice-vdagentd`, the
desktop's CachyOS kernel and its `lact` GPU control all live directly in
that host's own `default.nix`, because they describe one particular machine
rather than a capability another host could opt into.

`ntsync.nix` (`config.features.gaming`) loads the in-tree `ntsync` kernel
module, which Proton uses for Windows synchronisation primitives when
`/dev/ntsync` exists. Here rather than in `modules/programs/steam.nix`
because it serves every Wine/Proton launcher, Heroic included.

`debug-probes.nix` (`config.features.embedded`): udev access to debug
probes (OpenOCD's rules, so the ST-Link and the rest) and the `dialout`
group for their serial ports. The toolchain is deliberately per project, in
each project's own flake — see `TechieOllie/project-templates`.

`audio.nix` and `graphics.nix` were once planned for this directory and are
not needed: PipeWire arrives with
`programs.noctalia.recommendedServices.enable`, and AMD graphics need
nothing declared beyond `hardware.graphics.enable32Bit` (set by
`modules/programs/steam.nix`, since it's the gaming stack that needs it).

Full rationale: [`ARCHITECTURE.md`](../../ARCHITECTURE.md).
