# the-entertaining-nios-desktop

An ASRock B550M Pro4 with a Ryzen 5 5600X, 16 GB of RAM and a Radeon RX 6600,
installed with nixos-anywhere (its old CachyOS install stays on the SATA SSD
as a fallback). It imports `profiles/gaming.nix`, as theseus does, and it
carries the full Noctalia desktop stack, on Umbriel since 2026-10-20 (niri
before).

Wired on the Nix side: real `disko.nix` (both disks), `features.nix`, a
generated `hardware-configuration.nix`, a `nixosConfigurations` entry in
`flake.nix`, a dedicated sops age key registered in `.sops.yaml`, an
encrypted `secrets/secrets.yaml` + `secrets.nix`, and the six
`modules/desktop/*` imports matching `features.umbriel = true`.

`secrets.nix` provisions two things: the login password hash, and a real
per-host SSH key decrypted to `~/.ssh/id_ed25519` and unlocked at login by
the GCR agent `modules/desktop/session.nix` runs. Its public half — add this one to GitHub —
is:

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINK969JoQS2K7NuxD5TYEP+2QXevdSdwpc6BAb/lAWRt ol@the-entertaining-nios-desktop
```

That is a different identity from the operator's bootstrap key, which exists
to reach installer ISOs. Both now appear in every host's `variables.nix`
`sshPublicKeys` list: this repo is edited here and remote rebuilds are driven
from here, so the desktop has to be able to reach the other machines as
itself.

Two disks, deliberately asymmetric:

- **1 TB Samsung 980 NVMe** — the system disk, addressed by `by-id`. Whole
  disk: 1 G ESP, 16 G swap (hibernation), btrfs root with the repo's standard
  subvolumes. It held Windows before the install.
- **2 TB drive** — bulk storage, plain ext4 at `/mnt/storage` with a
  `~/Storage` symlink, `nofail` so a missing drive can't block boot. It is
  addressed by its real `by-id` path (Seagate ST2000DM008, serial
  ZK3055P8). The install destroyed its old NTFS partition (`Extra`).

The 500 GB Samsung 860 EVO holding the old CachyOS install is deliberately
**not** declared in `disko.nix` at all, so the install leaves it alone and it
stays bootable as a fallback system.

Installed and set up: nixos-anywhere ran (wiping Windows and the 2 TB
drive's NTFS partition), `~/.dotfiles` is cloned over SSH — **not optional**
with `features.umbriel`, since Umbriel's TOML config and Noctalia's
wallpapers are live symlinks into it (`docs/live-dotfiles.md`) — and the host
is on the tailnet with its GitHub key loaded. Dated history in
`docs/decisions.md`, "Host verification log".

Pending since 2026-12-09 (theseus got these the same day, see
`docs/decisions.md`, "Luciole replaces Nautilus on the Umbriel hosts" and
"Colloid replaces Papirus"):

- [x] Update: `git pull` in `~/.dotfiles`, then `just switch`. This brings
      Luciole in place of Nautilus, Colloid icons in place of Papirus,
      orca-slicer 2.5.3 and Umbriel 1.0. Done 2026-12-18, along with
      systemd-resolved (`tailscaled` restarted after, `tailscale0` on
      `100.100.100.100`). The first attempt dropped into emergency mode
      (blank screen, then a reboot back to the old generation): the
      2026-12-06 libvirt commit mounts a `@vms` subvolume that had only been
      created by hand on theseus. Created here as in
      `docs/bootstrapping-a-host.md`, "Adding a subvolume to an installed
      host", then the switch went through.
- [x] Check live: `Mod+E` opens Luciole, folders open in it by default, the
      file picker is Luciole's, Trash works, folder colours follow the
      wallpaper, and Orca Cloud signs in. (Operator-confirmed 2026-12-18.)
- [x] Remove what Home Manager leaves behind (done 2026-12-18): `~/.local/share/icons/Papirus`,
      `Papirus-Dark` and `Papirus-Light`, and the empty `~/Public` and
      `~/Templates`.
- [x] Set up Luciole's sidebar like theseus's (copied from theseus 2026-12-18) (Nautilus-style): Home,
      Recent, Trash, a separator, then Documents, Downloads, Music,
      Pictures, Projects (icon `folder-code`), Videos; Desktop hidden. It
      lives in `~/.local/state/luciole/state.toml`, Luciole's private state,
      deliberately not declared in Nix. Arrange it in the UI, or copy the
      file from theseus with Luciole closed (the `file:///home/ol/...` paths
      are the same on both).

Backups to the NAS (to do; theseus has had them since 2026-11-21, see
`docs/decisions.md`, "Backups to the NAS"):

- [ ] On the NAS (DockerComposeFiles, MIGRATION 7.5): add a rest-server
      user and repo named `the-entertaining-nios-desktop`, as for theseus.
- [ ] Add two keys to this host's sops file (its age key is root-only):
      `sudo SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt sops hosts/the-entertaining-nios-desktop/secrets/secrets.yaml`
      - `restic-repository: rest:http://the-entertaining-nios-desktop:<login>@nas:8000/the-entertaining-nios-desktop/`
      - `restic-password:` a new random one (`openssl rand -base64 32`),
        also saved in the password manager — without it nothing restores.
- [ ] Only then wire the Nix side, in one commit. Doing it first breaks the
      next switch, since sops can't find the keys at activation:
      - `default.nix`: import `../../modules/services/backup.nix`.
      - `features.nix`: `backup = true;`.
      - `secrets.nix`: `secrets.restic-repository = { };` and
        `secrets.restic-password = { };` inside `sops`, as in theseus's.
- [ ] Switch, run `sudo systemctl start restic-backups-nas`, check
      `journalctl -u restic-backups-nas`, and test a restore. The first run
      is ~50G.
- [ ] Update `CLAUDE.md` ("The desktop isn't on it yet") and the decisions
      entry.

Not in scope: `~/Storage` is a symlink to the 2T drive, which restic stores as
a link and doesn't follow. Fine while that drive holds only `SteamLibrary`.
Maybe: `~/.android` (7.8G) and `~/.gradle` (3.1G) can be downloaded again,
but excluding them is a change to the shared module, so theseus too.

See `CLAUDE.md`'s "Hosts" section for the authoritative, kept-current status;
this list is a convenience copy for whoever is working in this directory.
