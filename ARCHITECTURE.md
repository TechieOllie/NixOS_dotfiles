# Architecture

## Purpose

This repository contains a complete, declarative NixOS configuration designed to be understandable, modular, reproducible, and suitable as a long-term personal configuration — one that can grow from a single machine into a small personal infrastructure.

Primary goals:

- A single Git repository containing the entire configuration.
- Flakes as the entry point.
- Home Manager integrated into NixOS.
- Clear separation of responsibilities.
- Modular organization.
- Easy expansion to multiple machines.
- Reproducible installations.
- Thorough documentation, kept as a single source of truth.

When making changes or suggesting improvements, prefer solutions that preserve these goals over short-term convenience or premature abstraction.

---

# Part 1 — Design Philosophy

## Core Design Principles

The architecture separates responsibilities along one simple line:

```
Configuration lives in modules.
Wiring lives in flake.nix.
Machine identity lives in variables.nix.
Machine capability lives in features.nix.
```

Each part of the repository has exactly one job:

- **flake.nix** decides how everything connects together.
- **Hosts** describe which physical machine is being built.
- **Profiles** describe what role that machine has, and select a default set of modules and features.
- **Modules** contain the actual system configuration.
- **Home Manager** manages the user's personal environment.
- **Variables** store identity data that differs per machine (hostname, timezone, user).
- **Features** store capability toggles that differ per machine (Niri on/off, btrfs snapshots on/off).

Keeping variables and features as two distinct files (rather than one growing `variables.nix`) matters as the repo scales: identity data changes rarely and only makes sense once per machine, while feature flags change often and are meant to be overridden per-host, per-profile, or both. Mixing them turns one file into a second `configuration.nix`.

## The Overall Architecture

```
                 flake.nix
                     │
                     ▼
                    Host
                     │
                     ▼
                  Profile
                     │
                     ▼
                 Modules
                     │
                     ▼
                  Options
                     │
                     ▼
              Generated System
```

Higher layers decide **what should be built**. Lower layers decide **how that works**. Each layer should only need to understand the layer directly below it:

- A host knows which profile(s) it uses.
- A profile knows which modules it imports and which features it defaults to on.
- A module knows how to configure one feature.
- A module does not need to know which machine or profile uses it.

## Why We Avoid Over-Engineering

A common mistake in Nix configurations is building abstractions before understanding the problem they solve — a repository arriving on day one with `mkHost`, `mkSystem`, `mkDesktop`, `mkProfile`, `mkFeature`, etc., before a single machine has been built with plain modules.

This project follows the opposite order:

1. Learn how the system works with plain modules.
2. Identify patterns that are genuinely repeated across two or more real hosts.
3. Introduce a helper abstraction only once a pattern is proven to repeat.

Every abstraction in `lib/` should be traceable to a specific, already-repeated need — not a hypothetical future one.

---

# Part 2 — Repository Structure

## flake.nix

`flake.nix` is the composition root and entry point. It is the **project coordinator**: it does not contain system configuration, it answers "which inputs, which hosts, which modules, which package set, which Home Manager wiring."

Responsibilities:

- Declare flake inputs (nixpkgs, home-manager, and any others).
- Define flake outputs (`nixosConfigurations`, and any `packages`).
- Define the list of available hosts.
- Wire Home Manager into each host's NixOS configuration.
- Pass shared data (variables, `lib` helpers, flake inputs) into modules.

In practice most of that wiring lives one level down, in `lib/mkHost.nix` —
`flake.nix` itself is now little more than inputs plus one `mkHost { … }` call
per host (`CLAUDE.md`'s "Hosts" table is the current list) and the
`installer-iso` package. Note there is no per-host
`pkgs` construction and no overlay: `pkgs` comes from `nixosSystem` itself and
is shared with Home Manager via `home-manager.useGlobalPkgs = true`.
`home-manager.useUserPackages = true` goes with it, so `home.packages` are
installed into `/etc/profiles/per-user/<name>` — part of the system
generation, swapped atomically with it — rather than into the user's own
`~/.nix-profile` by an activation side-effect. That is what makes "one
`nixos-rebuild switch`, one rollback" true of user packages too, and it is
what gives a system unit a stable path to a Home Manager package.

**Two different mechanisms for two different kinds of data — chosen deliberately, not interchangeably:**

- **`vars` (identity data)** is plain, non-optional data with no notion of "default vs. override" — a hostname either is or isn't "laptop." It's passed as `specialArgs`, a plain function argument available to every module:

  ```nix
  # lib/mkHost.nix (abridged) — flake.nix just calls this per host
  lib.nixosSystem {
    specialArgs = { inherit vars noctalia-greeter noctalia; };
    modules = [
      ../modules/options.nix
      hostPath
      home-manager.nixosModules.home-manager
      { home-manager.extraSpecialArgs = { inherit vars noctalia zen-browser; }; }
    ];
  };
  ```

  Any module can declare `{ vars, ... }:` to read it. The flake inputs
  threaded alongside `vars` are passed, never imported here — `mkHost` stays
  feature-agnostic, and the modules that actually want them
  (`modules/desktop/{greetd,noctalia}.nix`, `home/{noctalia,zen-browser}.nix`)
  import them themselves, so a host that doesn't use them doesn't carry them.

- **`features` (capability toggles)** deliberately is *not* passed via `specialArgs`. Toggles need real "profile sets a default, host overrides it" semantics, and `specialArgs` values are just function arguments — the module system's priority mechanism (`lib.mkDefault`, `lib.mkForce`, `lib.mkOverride`) only resolves *declared options*, not plain data handed in this way. So `features` is declared once as a real NixOS option (see **Declaring the `features` Option** below) and every host/profile sets it through normal module config (`features.niri = true;` or `features.niri = lib.mkDefault true;`), which the module system merges by priority as usual. Modules read it as `config.features.x`, not as a function argument.

  Home Manager modules don't get `config` for the *NixOS* configuration directly — they read it via the `osConfig` special arg that Home Manager automatically provides when integrated into a NixOS module: `{ osConfig, ... }: osConfig.features.x`.

This is the one and only path each kind of data takes into modules — avoid a second mechanism (e.g. `import` statements reaching into `hosts/`, or passing `features` through `specialArgs` as well "just to be safe") appearing later, since two paths for the same data is how configs drift and silently stop merging the way the diagrams below claim.

`flake.nix` should stay a few hundred lines of *relationships*, never system settings.

## Declaring the `features` Option

Before any host or profile can set `features.niri = true;` or `lib.mkDefault`, `features` must exist as a declared option — otherwise there's nothing for the module system to merge by priority. This is declared once, in a small module every host imports:

```nix
# modules/options.nix
{ lib, ... }:
{
  options.features = lib.mkOption {
    type = lib.types.submodule {
      options = {
        snapshots = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable automatic btrfs snapshots (snapper) of / and /home.";
        };
        niri = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Niri Wayland compositor (system package + session entry only; user config lives in home/niri.nix).";
        };
      };
    };
    default = { };
    description = "Feature flags controlling optional functionality. Every toggle a host or profile can set must be declared here.";
  };
}
```

**Why a submodule instead of `attrsOf bool`:** `attrsOf bool` accepts any key, which means a typo like `features.nrii = true;` merges into a new, unused attribute — nothing errors, the feature just silently never turns on. Declaring each toggle as its own option costs one extra block here per feature, but turns that typo into an eval-time "unknown option" error instead of a machine that quietly doesn't have a desktop. Add the option in this file in the same commit that first references it in a profile or host.

Every host imports this module — in practice via `lib/mkHost.nix`, which puts it in every host's module list, rather than repeating the import per host. With the option declared, `features.x = true;`, `lib.mkDefault`, and `lib.mkForce` all behave exactly as the standard NixOS module system merging rules describe — a profile's `mkDefault` (low priority) is cleanly overridden by a host's plain assignment (normal priority), and any module can read the merged result at `config.features.x`.

## Hosts

Each physical machine has its own directory:

```
hosts/
    the-entertaining-nios-vm/        # bootstrapped; the dev/verification host
    the-entertaining-nios-desktop/   # bootstrapped; the daily driver, Umbriel
    inotmac/                         # bootstrapped; the shared GNOME iMac
    theseus/                         # installed; the Framework laptop, Umbriel
    installer/                       # not a host: operator identity for installer-iso
```

`hosts/installer/` is the odd one out — it holds only a `variables.nix` with
the operator's name and SSH public key, which `packages.installer-iso` reads
so a bootstrap ISO can be built without reaching into a real host's data. A
public key isn't a secret, so none of the sops machinery applies there.

Example:

```
hosts/theseus/
    default.nix
    hardware-configuration.nix
    variables.nix
    features.nix
    disko.nix
    secrets.nix
    secrets/
        secrets.yaml
```

A host defines:

- Hardware configuration (generated, not hand-edited).
- Machine identity (`variables.nix`).
- Feature overrides for this specific machine (`features.nix`).
- Disk layout (`disko.nix`).
- This host's encrypted secrets (`secrets/secrets.yaml`) and the sops-nix wiring that decrypts them (`secrets.nix`) — see **Secrets Management** below for why secrets live here rather than in a shared top-level directory.
- Which profile(s) it imports.

Hosts should stay small — a few imports and two small data files. A host describes **what machine is being built**, not how any feature works internally.

## Profiles

Profiles describe the *role* a machine plays. A host is the physical machine; a profile is what it's for.

```
profiles/
    base.nix          # exists — see below; the one profile that isn't a role
    gaming.nix        # exists (Phase 7) — the first actual role profile
    laptop.nix        # planned
    desktop.nix       # planned
    server.nix        # planned
    workstation.nix   # planned
```

`base.nix` is deliberately *not* a role: it's the universal foundation (boot,
nix, networking, users, ssh, shell, fonts, nix-ld, unfree) every host needs
whatever it's for, extracted once a second host's imports visibly overlapped
with the first.

**Every host imports `base.nix` itself; role profiles are purely additive and
never import it.** A role profile says what a machine has *on top of* the
baseline, so `gaming.nix` does not import `base.nix` and neither should any
profile that follows. Two reasons, both about reading the code rather than
about what it evaluates to (Nix dedupes imports by path, so this is a
readability rule, not a functional one):

- Every host's `default.nix` shows the same thing — that this machine has a
  bootloader, users and nix settings — instead of that fact being visible on
  some hosts and hidden inside a profile on others.
- Otherwise every future profile has to answer "does this one include base?",
  and eventually two will answer differently.

This is *not* in tension with "don't duplicate `base.nix`": the rule that
matters is that a role profile must never restate base's module list.
Declining to mention base is not restating it. The failure mode of forgetting
`base.nix` on a new host is a loud eval failure, not a silent one.

`gaming.nix` (Phase 7) is the first real role profile: it adds
`modules/programs/steam.nix` and `modules/hardware/controllers.nix`, and sets
`features.gaming = lib.mkDefault true`. Only the desktop imports it.
Note what it deliberately excludes — that host's CachyOS kernel and its
`lact` GPU control live in the host's own `default.nix`, because they
describe one machine's hardware rather than the role; a future gaming host on
different hardware must not inherit a kernel choice from a profile.

Further role profiles stay deferred until two hosts actually diverge — the
laptop and desktop are otherwise still scaffolded identically, so there is
nothing yet for a `laptop.nix` to say that a `desktop.nix` wouldn't. The VM
additionally imports its `modules/desktop/*` set by hand.

**What a profile actually contains**: a profile is a plain module that does two things — nothing more:

1. Imports the set of modules that role always needs (never `base.nix`, which every host imports itself).
2. Sets the *default* value of relevant feature flags for that role, using `mkDefault` so a host can still override them.

`profiles/gaming.nix`, the only role profile on disk, is the whole pattern:

```nix
# profiles/gaming.nix — comments trimmed; see the real file
{ lib, ... }:
{
  imports = [
    ../modules/programs/steam.nix
    ../modules/hardware/controllers.nix
  ];

  features.gaming = lib.mkDefault true;
}
```

Note that one flag defaults on here, not one per module: `features.gaming`
gates both imports above *and* `home/heroic.nix` on the Home Manager side.
Flags track capabilities, not files — see the module tree above.

Because `features` is a declared option (see **Declaring the `features` Option** above), `lib.mkDefault` here genuinely sets a low-priority default that the module system will merge — it isn't just data sitting in an attrset.

**Rule governing profiles vs. feature flags:** profiles set *defaults* for a role, at `mkDefault` priority; a host's `features.nix` sets plain, normal-priority values, which the module system's standard merging always resolves in the host's favor for any key both define. A module never checks "which profile am I in" — it only ever reads `config.features.x`. This keeps exactly one mechanism (`config.features.*`) controlling whether a module is active, and profiles become nothing more than a convenient bundle of sensible defaults plus module imports. There is never a case where a feature is "on because of a profile" in a way that a plain `features.nix` flag couldn't express directly — profiles are a convenience layer, not a second source of truth, and the module system (not hand-written logic) is what makes host overrides win.

**Pitfall to watch for:** a profile that imports a module but forgets to set that module's `mkDefault` will import inert code — the module is present in the build closure but stays off (via the module's own `lib.mkIf config.features.x`) until some host explicitly sets `features.x = true;`. Treat "add the import" and "set its `mkDefault`" as one atomic edit whenever a profile is touched; a profile with imports but no matching defaults is usually a mistake, not a deliberate choice.

```
Host
 │  imports one or more profiles, sets features.nix at normal priority
 ▼
Profile
 │  imports modules, sets features at mkDefault (low) priority
 ▼
Modules
 │  read config.features.* via mkIf, know nothing about hosts or profiles
 ▼
System
```

## Modules

Modules contain the actual NixOS configuration. Each module has a single responsibility and should describe **how a feature works**, never **which machine uses it**.

```
modules/
    system/            # all unconditional, all bundled by profiles/base.nix
        boot.nix
        networking.nix
        nix.nix
        users.nix
        ssh.nix
        shell.nix
        fonts.nix
        nix-ld.nix
        unfree.nix         # nixpkgs.config.allowUnfreePredicate allow-list — moved here
                           # from desktop/ in Phase 7, see below

    desktop/           # the shared stack gated on config.features.desktop,
                       # each compositor on its own flag
        session.nix        # what every compositor's session needs (OZONE, keyring, clipboard)
        niri.nix           # compositor package + session, system-level only (features.niri)
        umbriel.nix        # the other compositor, same shape (features.umbriel)
        greetd.nix
        noctalia.nix       # Noctalia Shell — native theming, replaces Stylix (see Phase 3)
        theming.nix        # cursor/icon-theme packages installed system-wide, for the greeter (see Phase 5)
        nautilus.nix       # package + dconf/gvfs/tumbler — same system/Home Manager split as niri (see Phase 6); the niri VM's
        luciole.nix        # Noctalia's file manager + file-picker portal, Nautilus's replacement on Umbriel hosts (features.umbriel)

    services/          # each gated on its own flag
        snapper.nix        # config.features.snapshots
        docker.nix         # config.features.docker
        tailscale.nix      # config.features.tailscale
        printing.nix       # config.features.printing
        moonshine.nix      # config.features.moonshine — remote streaming, desktop only
        kdeconnect.nix     # config.features.kdeconnect — phone integration; the
                           # firewall half, with the session half in home/kdeconnect.nix

    hardware/          # classes of hardware a machine may or may not have
        controllers.nix    # xone + xpadneo, config.features.gaming

    programs/          # system-level program modules
        steam.nix          # Steam/Millennium/proton-cachyos, config.features.gaming
```

Everything above exists on disk today. Four entries that appeared in earlier
drafts of this tree will **not** be created:

- `desktop/stylix.nix` — superseded by Noctalia's own native theming (Phase 3).
- `desktop/portals.nix` — XDG portals come free with `programs.niri`'s upstream
  module, which already pulls in the portal packages and the gnome-keyring
  integration.
- `hardware/audio.nix` — PipeWire arrives with
  `programs.noctalia.recommendedServices.enable`.
- `hardware/graphics.nix` — the only graphics option the stack needs is
  `hardware.graphics.enable32Bit`, which belongs with the thing requiring it
  (`programs/steam.nix`). AMD graphics need nothing else declared.

`programs/gaming.nix` was also planned, as a second module beside `steam.nix`
holding gamemode/gamescope/MangoHud. The operator chose a minimal gaming
stack instead, so there was nothing left for it to contain; Heroic and
umu-launcher, the only other pieces, are user-level and live in
`home/heroic.nix`.

**Note that `features.gaming` gates four modules across two directories**
(`programs/steam.nix`, `hardware/controllers.nix`, `home/heroic.nix`,
`home/prismlauncher.nix`), exactly
as `features.desktop` gates the shared half of `modules/desktop/`. One flag per *capability*,
not one flag per file — a module owning one responsibility does not imply a
capability owning one module.

**System vs. Home Manager split for desktop modules (previously blurred):** where a program has both a system half and a user half — Niri is the clearest example — the split is:

- `modules/desktop/niri.nix` (NixOS): installs the compositor package and enables the Wayland session entry. Nothing about the user's keybindings or layout lives here. greetd itself — configured to launch that session — is a separate `modules/desktop/greetd.nix`, gated on the same feature flag rather than folded into `niri.nix`, since it's a distinct systemd service with its own concerns (greeter package, PAM).
- `home/niri.nix` (Home Manager): the user's actual Niri configuration — keybindings, workspaces, window rules, appearance.

The same split applies to anything else that's "system package + user config": Noctalia Shell (`modules/desktop/noctalia.nix` for the package/services/Cachix substituter, `home/noctalia.nix` for theming/wallpaper settings), Nautilus (`modules/desktop/nautilus.nix` for the package plus `programs.dconf`/`services.gvfs`/`services.tumbler`, `home/nautilus.nix` for preferences — see Phase 6; the shared sidebar bookmarks are in `home/xdg-user-dirs.nix`) and its replacement on the Umbriel hosts, Luciole (`modules/desktop/luciole.nix` + `home/luciole.nix`), and shell tools where a system package is needed system-wide versus a user's personal shell config.

## Home Manager

Home Manager manages the user's personal environment; NixOS manages the machine.

```
NixOS                       Home Manager
 ├── Hardware                ├── Shell
 ├── Drivers                 ├── Applications
 ├── Services                ├── Themes
 ├── System packages         ├── Editor settings
 └── Security                └── Desktop preferences (user-level)
```

Examples of what Home Manager owns: Ghostty, Zsh, Starship, Git configuration, VS Code, Zen Browser, Niri's user configuration, GTK settings, themes, wallpapers.

**Home Manager rollback:** because Home Manager is integrated into the NixOS module (`home-manager.nixosModules.home-manager`), its generations are created and rolled back together with the system generation via `nixos-rebuild switch --rollback` — there is no separate Home Manager generation to manage. This is a deliberate reason to prefer NixOS-integrated Home Manager over standalone Home Manager for this repository: one rollback command covers both.

**Autostarting applications: systemd user services, not niri's `spawn-sh-at-startup`.** niri's own docs support a `spawn-sh-at-startup` directive for launching things at compositor start, but this repo prefers `systemd.user.services.<name>` instead, bound to the standard `graphical-session.target` (`Unit.PartOf`/`Unit.After = "graphical-session.target"`, `Install.WantedBy = [ "graphical-session.target" ]`) — the same target niri's own packaged systemd integration (`niri.service`) already binds to and pulls in automatically. This gets proper start/stop lifecycle (services stop when the session ends, rather than leaking a process), `Restart=on-failure`, `journalctl --user` logging, and ordering handled by systemd instead of a hardcoded `sleep N` guessing how long niri takes to be ready. Noctalia Shell already follows this (`programs.noctalia.systemd.enable = true`, paired with `shell.launch_apps_as_systemd_services = true`); apply the same pattern to any future autostarted application as its own Home Manager module is written, rather than a shared `cfg/autostart.kdl`. Vesktop (Phase 6) is the first application module to actually use this pattern (`home/vesktop.nix`), once the operator wanted it launching on login.

**Cross-app systemd ordering has a real limit: it only guarantees "started," not "actually ready."** Vesktop's own tray icon didn't reliably appear in Noctalia's bar when its service only ordered after `graphical-session.target` — its SNI tray registration was racing Noctalia's own tray-host initialization. Home Manager's stock `tray.target` (meant for exactly this) doesn't help here: it's just `Requires=graphical-session-pre.target`, reached essentially immediately, and none of Home Manager's own tray-host/tray-consumer module pairs actually get a real `Before=`/`After=` guarantee from it either — the `Wants=`/`PartOf=` relationships every one of them uses don't imply start-order. Since Noctalia is a separate flake's plain `Type=simple` service, with no dbus-readiness signaling this repo can add to it, `Unit.After = [ "noctalia.service" ]` is only best-effort ordering — closing the race in practice needed an explicit `Service.ExecStartPre = "sleep 5"` alongside it. Treat this as the documented exception, not the rule: reach for real systemd ordering first, and fall back to a startup delay only once a cross-app dependency's true readiness genuinely isn't observable through systemd at all.

**Per-app window transparency: try the app's own built-in transparency setting first, fall back to niri's `opacity` window-rule.** The order matters, and it's the reverse of what might seem simplest: check for a real, working, native transparency option in the app itself before reaching for a compositor-level workaround — an app's own mechanism can distinguish its background from its own text/icon colors, which a blanket compositor multiplier fundamentally cannot. Only fall back to niri once that's confirmed either not to exist, or too unreliable/fragile to depend on:

- **App's own setting, if one exists and holds up under live testing** — e.g. a Vencord/Vesktop-style `transparent: true` core setting, or a theme's own alpha-aware CSS variables. Tried for Vesktop specifically (`VencordSettings.store.transparent` + the active Discord theme's `--remove-bg-layer`/`--bg-*` toggles) and ultimately abandoned — not because it couldn't work, but because it depended on a third-party theme's internal variable structure (which panel maps to which CSS custom property, and whether that property is *also* reused for text/icon color elsewhere) holding steady release to release, and reasoning about it correctly proved genuinely error-prone in practice — see `docs/decisions.md`'s Phase 6 Vesktop section for the full investigation.
- **niri's `opacity <value>` window-rule** (`home/niri/cfg/rules.kdl`, driven by one shared value in `home/transparency.nix` rather than a per-app guess) — the fallback once the above isn't available or reliable. A compositor-level alpha multiplier applied to the app's entire composited window, independent of whether the app itself has any transparency support at all, so it always works uniformly — at the cost of dimming the whole window, including its own text, equally, since niri has no concept of text vs. background at this level. This is what Zen, Nautilus, and Vesktop all actually use today.
- **Blur is a *third* thing, and only the first bullet can ever get it.** niri's `background-effect { blur true }` renders a blurred backdrop *behind* a surface, so it is visible only where the surface's own background is genuinely translucent — real client-side alpha, produced by the app (Ghostty's `background-opacity`) or by the shell (Noctalia's `bar.default.background_opacity`, and `shell.panel.transparency_mode = "glass"`). The `opacity` window-rule does not qualify: it fades the whole already-composited window over whatever is actually on screen behind it, so the backdrop shows through sharp and unblurred no matter what the blur rules say. Established by screenshotting Ghostty and Vesktop side by side over one wallpaper — Ghostty's backdrop smeared, Vesktop's stars pin-sharp. The practical consequence: **an app that has no client-side transparency can have tinting or nothing, and no compositor setting will give it blur.** Don't add blur rules for such an app expecting a visual change, and don't read a sharp backdrop as a broken blur config.
- **`draw-border-with-background false`** — needed alongside `opacity` regardless of which path above got you there. niri's default focus-ring/border renders as a solid backing behind the window, which shows through a translucent surface. Whether to disable just the background fill (this option) or the ring/border entirely (`focus-ring { off } border { off }`) depends on whether the window actually has gap space around it to draw a ring into: a normal tiled window (Nautilus, Vesktop) does, so `draw-border-with-background false` gives a real ring in that space; a window that's also `open-maximized-to-edges` with zero surrounding gap (Zen) doesn't, so the ring has nowhere to render and needs disabling outright instead.

**Electron apps need `NIXOS_OZONE_WL` set, or they silently try X11 and crash.** nixpkgs' own Electron-based package wrappers (`vesktop`, `vscode`, and any future Electron app) only add their `--ozone-platform-hint=auto` Wayland flag when `$NIXOS_OZONE_WL` is set — without it, Electron falls back to X11 — which used to fail outright, since there was no XWayland at all (`modules/desktop/niri.nix` installs `xwayland-satellite` as of 2026-08-20, so there now is one; keeping Electron on Wayland natively is still the right thing, and this line is what does it). This is set once, system-wide (`environment.sessionVariables.NIXOS_OZONE_WL = "1";`, `modules/desktop/niri.nix`) rather than per-app — confirmed live (Phase 6) that niri's own KDL `environment {}` block does *not* reach the systemd `--user` manager's environment the way this does, so per-app Home Manager `sessionVariables` wouldn't be a reliable substitute. Any future Electron app needs nothing extra for this specifically; it's already covered.

**X11-only apps run under `xwayland-satellite`, installed system-wide, with no niri config.** niri 25.05+ starts and supervises xwayland-satellite itself, and the integration is *on by default* — its defaults are `off false` and `path "xwayland-satellite"`, i.e. a bare binary name looked up on the compositor's PATH. So the whole configuration is putting that binary on greetd's PATH (`environment.systemPackages` in `modules/desktop/niri.nix`); adding an `xwayland-satellite {}` block to the KDL would only restate defaults, and a `home.packages` entry would be found too late. niri assigns `DISPLAY` before running `systemctl --user import-environment`, and `DISPLAY` is in the set it imports, so this is one of the rare things that *does* reach the systemd `--user` manager (contrast the KDL `environment {}` block, above). It does not, however, get re-pushed on config reload — a fresh login is what makes a change here take effect. Steam is the app that forced this (its client has no Wayland backend); it applies equally to anything else X11-only.

**Some Home-Manager-owned apps still need one narrow system-level touchpoint.** The System vs Home Manager split above (package + session at the system level, user config in Home Manager) describes apps like Niri that have a real system-level *service*. Most Phase 6 applications don't — they're entirely Home Manager's (`home.packages`/`programs.*`, matching the Examples list above), but two needed a single NixOS-level line anyway because of *how* packages are unlocked, not because they need a system service: an unfree package (`pkgs.vscode`, `pkgs.obsidian`) is rejected at eval unless `nixpkgs.config.allowUnfreePredicate` allows it, and that option can only be set where `pkgs` itself is built — home-manager's `useGlobalPkgs = true` (`lib/mkHost.nix`) means it shares one `pkgs` instance already finalized by the time Home Manager evaluates, so the allow-list can't live in the home-manager module that actually installs the package. `modules/system/unfree.nix` is a single small module for this one purpose, growing a named list (not `nixpkgs.config.allowUnfree = true` outright) as more unfree packages are actually used — Phase 7 extended it with `steam`, `steam-unwrapped` and `xone-dongle-firmware` the same way. It lived in `modules/desktop/` and was gated on `config.features.niri` until Phase 7, when that gate turned out to be a latent bug: a gaming host with no compositor could not allow Steam at all, and failed eval with an unfree-license error pointing at nixpkgs rather than at the gate. It is now ungated and bundled by `profiles/base.nix` — an allow-list entry costs nothing on a host that never evaluates the package it names.

**Noctalia theming: three template layers, pick the right one per app.** `home/noctalia.nix`'s `theme.templates` has three distinct mechanisms, not one:

- `builtin_ids` — templates shipped with the `noctalia` package itself. In use here: `ghostty`, `gtk3`, `gtk4`, `niri`, `qt`. (A builtin `starship` template also exists but is deliberately *not* used — see below.)
- `community_ids` — templates fetched at runtime from `github:noctalia-dev/community-templates`. In use here: `yazi`, `discord`, `vscode`, `zen-browser`, `feishin`, `obsidian`. Note each id keys a whole cached catalog *directory*, not a single template: `yazi`'s one entry covers both the flavor and tmTheme templates its `template.toml` defines.
- `templates.user.<id>` — templates **this repo writes and checks in itself** (`home/noctalia-templates/`), registered with an explicit `input_path`/`output_path`/`post_hook` — or, where the template must share a definition with something Nix also renders, generated at build time and registered by the owning module (`niri-style` from `home/noctalia.nix`'s `style` block; `starship` from `home/starship.nix`'s `prompt` function, which also feeds the static copy on non-niri hosts).

Prefer `builtin_ids`/`community_ids` whenever the official template's own output path is a *separate* file from anything Home Manager manages (e.g. `ghostty/themes/noctalia`, `niri/noctalia.kdl`, `nvim/lua/matugen.lua`) — no conflict, nothing to write. Some official templates instead mutate an *existing* file in place (Starship's builtin template `sed -i`s `starship.toml`; Lazygit's community template `mv`s a rebuilt `config.yml` over the original) — both mechanisms destroy a Home-Manager-managed symlink at that path the same way. For those cases, write a custom `templates.user.<id>` entry instead: since we control the whole template rather than needing to stay compatible with an arbitrary pre-existing file, it can render its *entire* output fresh each time (the same behavior the clean, separate-file official templates already have), sidestepping the conflict by construction. `home/starship.nix` (whole file, no `post_hook` needed) and `home/lazygit.nix` (a separate theme-only file, merged at invocation time via lazygit's own `LG_CONFIG_FILE`) are the reference examples. Neovim is the third user template, and it exists for a different reason again: the official *community* `neovim` template writes the same `~/.config/nvim/lua/matugen.lua` path that the operator's own `neovim_dotfiles` repo does, so the two raced to own one file. Taking it over as a user template gave this repo sole ownership — follow this same triage (does the official template touch a separate file, or mutate an existing one in place?) before wiring up theming for any future app.

## Variables

`variables.nix` holds only machine **identity** — values that are set once per machine and rarely change:

```nix
# hosts/laptop/variables.nix
{
  system = {
    hostName = "laptop";
    timeZone = "Europe/Paris";
    keyMap = "fr-pc";
  };

  user = {
    name = "myuser";
    fullName = "My Name";
  };
}
```

## Features

`features.nix` holds only **capability toggles** — set as the `features` option (declared once in `modules/options.nix`, see above), expected to be overridden per host, and read via `config.features.x` with `lib.mkIf` inside modules. Being a module itself (not plain data), it sets `features` directly at normal priority, which overrides any `mkDefault` a profile set:

```nix
# hosts/<name>/features.nix
{ ... }:
{
  features = {
    snapshots = true;
  };
}
```

`modules/options.nix` is the full list of flags. Anything a host doesn't
name simply keeps the `false` default; there's no need to spell out every
flag per host.

**Not every capability needs its own flag.** Bluetooth was originally planned as one (`features.bluetooth`, `modules/hardware/bluetooth.nix`), but was dropped once it became clear no host in this repo, real or planned, would ever want a desktop environment (Niri + Noctalia Shell) *without* Bluetooth — the only thing that would have driven a per-host difference. Noctalia's own `programs.noctalia.recommendedServices.enable` now turns Bluetooth on directly (`modules/desktop/noctalia.nix`), rather than through a flag that could never actually differ between hosts. The lesson generalizes: a flag earns its place by expressing a *real* axis of variation between hosts, not just because a capability is optional in the abstract — reserve `features.*` for toggles a host or profile might genuinely set differently.

**`features.desktop` is the canonical example of a flag read from both sides.**
It gates the entire Noctalia desktop stack, and does so through two different
mechanisms depending on which side is asking. System modules
(`modules/desktop/{session,greetd,noctalia,theming,nautilus}.nix`) read
`config.features.desktop` and wrap themselves in `lib.mkIf`. Home Manager modules
can't see NixOS `config` at all, so they self-gate on `osConfig.features.desktop`
instead (`home/noctalia.nix`, `home/cursor.nix`, ...) — which
is why `home/default.nix` can import every user module unconditionally and
still produce an inert result on a host without a desktop. Adding a
desktop-only Home Manager module means adding that `osConfig` gate; forgetting
it is the one way to leak desktop config onto a headless host.

**The compositor is a separate, narrower flag.** Until 2026-10-17
`features.niri` *was* the desktop flag, which was fine while niri was the only
compositor. Adding Umbriel as a second one split it: `features.desktop` is the
stack, while `features.niri` and `features.umbriel` each gate only what is
their compositor's own: its system module (package, session entry, niri's
xwayland-satellite), its `home/` module and live config, and the few
compositor-specific pieces inside shared modules (Noctalia's per-compositor
builtin template, greetd's `--session`). Neither is meaningful alone, so
`modules/options.nix` asserts that a `desktop` host sets exactly one of them,
and that neither is set without `desktop`. Bools plus an assertion rather
than an enum, so each compositor's modules gate the same way every other
module does. Since 2026-10-20 both real Noctalia hosts (desktop, theseus)
run Umbriel and only the VM runs niri.

Modules consume the merged value, never hardcode it:

```nix
{ config, lib, ... }:
lib.mkIf config.features.snapshots {
  services.snapper.configs = { /* ... */ };
}
```

Splitting `features.nix` out of `variables.nix` keeps each file growing for a single reason — identity data almost never changes; feature flags change with every new machine or every experiment.

## Hardware Configuration

`hardware-configuration.nix` is generated by NixOS and should not be hand-edited. Machine choices belong in `variables.nix` / `features.nix`; hardware detection belongs in `hardware-configuration.nix`.

## Helper Library (`lib/`)

```
lib/
    mkHost.nix
```

`mkHost.nix` is the only helper that exists. It was extracted slightly ahead of
the "written by hand twice" rule below, as a deliberate and explicitly-requested
exception, once the desktop and laptop hosts made the duplication a certainty
rather than a hypothetical — not a precedent for pulling `mkUser.nix`,
`utils.nix`, or anything else forward on the same reasoning.

Per the over-engineering principle above: a helper only belongs here once the same pattern has already been written by hand at least twice across real hosts. `lib/` holds tools that help build the system; `modules/` holds what the system does. Keeping them separate prevents `flake.nix` from becoming a dumping ground for one-off functions.

## Specialisations

NixOS allows alternate versions of a configuration to exist alongside the main one — useful for experimental configurations, alternate kernels, gaming-specific tweaks, or debug environments, without touching the primary config.

**Cost worth noting:** each specialisation is built and kept in the system closure alongside the main configuration, which roughly multiplies build and switch time by the number of specialisations, and they are easy to silently bit-rot since they aren't boot into by default. Treat specialisations as a tool for short-lived experiments, not a permanent parallel configuration — if a specialisation is still in use after a few weeks, it's a sign it should become its own host or profile instead.

## Directory Philosophy

```
hosts/       -> machine definitions (identity + features + profile selection + this host's encrypted secrets)
profiles/    -> machine roles (module bundles + default features)
modules/     -> reusable, machine-agnostic system configuration
home/        -> Home Manager configuration
lib/         -> helper functions, introduced only when proven necessary
overlays/    -> package overlays
pkgs/        -> custom packages
scripts/     -> helper scripts
wallpapers/  -> wallpapers
assets/      -> static assets
docs/        -> project-specific runbooks (how to bootstrap a host, manage
                secrets) — distinct from this file (why) and per-directory
                READMEs (what belongs where); see docs/README.md
```

---

# Part 3 — Operational Concerns

## Secrets Management

Secrets are never stored in plaintext in the repository — no passwords, API keys, private tokens, or SSH private keys committed as-is.

**Tool decision:** use **sops-nix** from the start, rather than deciding this in a later phase. Reasoning: secrets are referenced from almost every module eventually (Git identity, Wi-Fi credentials, API tokens, and — see below — the SSH/GPG key material itself), so retrofitting a secrets tool after several hosts already exist means touching every one of them. agenix remains a reasonable alternative if age keys are preferred over PGP/age-via-sops, but pick one now rather than leaving it open.

Each host owns its own encrypted file at `hosts/<name>/secrets/secrets.yaml`, colocated with that host's other identity/data files (`variables.nix`, `disko.nix`) rather than in a shared top-level `secrets/` directory — a host directory is meant to hold everything about that one machine, and a top-level `secrets/` would split that across two places for no benefit once each host's secrets are already scoped to that host alone.

```
Configuration is public.
Secrets remain encrypted at rest, decrypted only at activation.
```

**Decryption key: a standalone per-host age key, not the host's SSH key.** The obvious default — deriving the sops recipient from the host's own SSH host key (`ssh-to-age`) — has a real cost: NixOS regenerates a fresh SSH host key on every reinstall unless you go out of your way to preserve the old one, so decryption capability would silently break on every reinstall too. A dedicated age keypair per host, generated once by the operator and independent of the host's SSH identity, decouples the two lifecycles — reinstalling (or rotating the SSH host key for any other reason) doesn't touch secrets decryption at all. The cost is one more key file to track per host; worth it for how often hosts get reinstalled during setup and testing.

**Onboarding a new host's secrets:**

1. Generate a standalone age keypair for the host: `age-keygen -o ~/.config/sops/age/<host>.txt` (kept locally by the operator, never committed).
2. Add its public key as a recipient in `.sops.yaml`, scoped to `hosts/<host>/secrets/.*\.yaml$`.
3. Write and encrypt `hosts/<host>/secrets/secrets.yaml` against that recipient (`sops --encrypt --in-place hosts/<host>/secrets/secrets.yaml`).
4. Provision the *private* key onto the target during install via `nixos-anywhere --extra-files <dir>`, where `<dir>/var/lib/sops-nix/key.txt` holds the key — this is the same install run that applies the rest of the host's config, so the machine boots already able to decrypt its own secrets. `hosts/<host>/secrets.nix` points `sops.age.keyFile` at that path.

Re-encrypting after adding a new secret or rotating a key: `sops updatekeys hosts/<host>/secrets/secrets.yaml`.

This is a manual step outside Nix evaluation — nothing in `nix flake check` catches a host that's missing from the recipient list, since the host will simply fail to decrypt secrets at activation time on real hardware, not at build time. Add the new recipient in the same commit as the host directory itself so the two never drift apart.

## SSH Agent Unlock at greetd Login

Goal: SSH keys are unlocked automatically as part of logging in through greetd, instead of requiring a separate `ssh-add` and passphrase prompt later.

**Revised from an earlier gpg-agent + pam_gnupg design (see git history) once it turned out this repo already has almost everything needed, for free.** `programs.niri`'s upstream NixOS module sets `services.gnome.gnome-keyring.enable = lib.mkDefault true;` (for portal support), so the keyring daemon runs on every niri host with no configuration from this repo. **Corrected 2026-08-20:** this section used to claim greetd's own module then sets `security.pam.services.greetd.enableGnomeKeyring = true;`. It does not, and nothing in nixpkgs does — both real hosts evaluated that option to `false`, i.e. the daemon was running with a *login keyring nothing ever unlocked*. `modules/desktop/greetd.nix` now sets it explicitly. With that in place gnome-keyring is unlocked at every greetd login, with a GCR-provided ssh-agent (`gcr-ssh-agent`, run as a per-session systemd user unit) already exporting `SSH_AUTH_SOCK` session-wide. Confirmed live: `systemctl --user show-environment` already shows `SSH_AUTH_SOCK=/run/user/<uid>/gcr/ssh` with no configuration from this repo beyond enabling Niri. Layering gpg-agent + pam_gnupg on top would have meant a second identity system (GPG capability subkeys) solving a problem that's already solved.

What's actually needed, then, is much smaller than originally planned — no new system or Home Manager module at all:

1. **Provision the private key via sops-nix**, decrypted straight to `~/.ssh/id_ed25519` rather than the usual `/run/secrets/` location:

   ```nix
   # hosts/<name>/secrets.nix
   { vars, ... }:
   {
     sops.secrets."ssh-private-key" = {
       path = "/home/${vars.user.name}/.ssh/id_ed25519";
       owner = vars.user.name;
       mode = "0400";
     };
   }
   ```

   `sops-install-secrets` creates missing parent directories itself, so `~/.ssh/` doesn't need to already exist.

2. **One manual, interactive step, done once per host**: log in graphically and run `ssh-add ~/.ssh/id_ed25519`, entering the passphrase. Whether gnome-keyring's login-keyring caching means this never needs repeating across reboots, or only lasts the one session, needs live verification per host — don't assume either way without checking.

**No `config.features.sshAgentUnlock` flag.** Whether a host wants this is expressed entirely by whether its `secrets.nix` declares the `ssh-private-key` secret — there's nothing else in the system that needs to react to a separate boolean, so one would just be a second, redundant way to say the same thing (the same lesson as dropping `features.bluetooth`, see **Features** above).

## Bootstrapping a New Host

**Gap previously left implicit:** "reproducible installations" is a stated goal, but everything above assumes a host already exists and is running — nothing describes going from bare metal (or a fresh VM) to a booted, disk-partitioned NixOS system declaratively. As written, that first step is an unstated manual process: boot the installer ISO, partition and format by hand, run `nixos-generate-config`, copy the result into the repo. That's the one place a fresh install can diverge from the repository before the repository even has a chance to describe the machine.

Two tools close this gap without adding a new mechanism to the repo's data model:

- **[disko](https://github.com/nix-community/disko)** — declares disk partitioning, formatting, and mounting as a Nix module, the same way everything else in this repo is declared. A host's disk layout becomes `hosts/<name>/disko.nix`, imported alongside `hardware-configuration.nix`, instead of a one-time manual `fdisk`/`mkfs` session that's never written down anywhere.
- **[nixos-anywhere](https://github.com/nix-community/nixos-anywhere)** — installs a flake-defined host over SSH from the installer ISO (or any Linux with SSH access), running disko's partitioning and the NixOS install in one step: `nixos-anywhere --flake .#<host> root@<installer-ip>`. No manual partitioning, no manual `nixos-generate-config` copy-paste.

**The installer ISO itself is a flake output**, not an ad hoc image built by hand each time: `packages.<system>.installer-iso`, a minimal installer with the *operator's* own SSH key (not any host's key) pre-authorized for root, so `nixos-anywhere` can reach it non-interactively. This is one key, reused to bootstrap every host — building it is `nix build .#installer-iso`.

Three distinct keys are in play during a bootstrap, worth keeping straight rather than conflating into "the" key:

1. **The operator's SSH key**, baked into the installer ISO — how `nixos-anywhere` reaches the target while it's still running the installer. Same key for every host.
2. **The host's own SSH host key** — generated fresh by NixOS during install, used afterward for that host's own sshd. Unrelated to secrets.
3. **The host's sops age key** — generated once by the operator (see **Secrets Management** above), provisioned onto the target via `nixos-anywhere --extra-files` during the same install run. Used only for decrypting that host's secrets, nothing else.

Onboarding a host is therefore: generate its age key → add it to `.sops.yaml` and encrypt its secrets → write `hosts/<name>/disko.nix` → run `nixos-anywhere` with `--extra-files` staging the age key onto the target → the machine boots already holding its secrets, with its own freshly-generated SSH host key for day-to-day access.

Recommended placement: **Phase 1 (Foundation)**, alongside sops-nix — both are "decide once, use for every host after" tooling, and retrofitting disko/nixos-anywhere after several hosts have been manually partitioned means those existing hosts stay undocumented exceptions to the "declarative disk layout" rule.

## Filesystem Choice and Snapshots

Filesystem is a per-host decision made in that host's `disko.nix`, not a repo-wide policy — a disposable test VM has no reason to carry the extra complexity of subvolumes and snapshot tooling, while a primary desktop benefits from being able to recover from a bad `rm` or browse file history. `the-entertaining-nios-vm` stays on plain ext4; hosts that want snapshotting use btrfs instead.

**Why btrfs, not ext4, for a snapshot-capable host:** ext4 has no native snapshot mechanism — the only way to get point-in-time recovery is a separate volume manager (LVM) layered underneath, one more moving part. btrfs bakes subvolumes and copy-on-write snapshots into the filesystem itself, and NixOS's `services.snapper` module manages them directly with no extra layer.

**On NVMe specifically**, btrfs's usual downsides (CoW/checksum overhead, compression CPU cost) are negligible — that overhead mattered more on spinning disks or slow SATA SSDs, where it was a meaningful fraction of total I/O time. On NVMe it's effectively free: `compress=zstd` doesn't measurably cost speed, since zstd's default level is cheap CPU, most already-compressed assets (game/media files) are detected and stored raw by btrfs's own heuristic, and reading fewer physical bytes off an already-fast drive costs nothing.

**Subvolume layout** (see `hosts/the-entertaining-nios-desktop/disko.nix` for the reference implementation):

```
@               -> /             (root)
@home           -> /home
@nix            -> /nix          (excluded from root's snapshot scope — the
                                   Nix store churns constantly and NixOS
                                   generations already give rollback for it;
                                   snapshotting it too would just bloat every
                                   snapshot for no benefit)
@snapshots      -> /.snapshots        snapper's own subvolumes, per its own
@home_snapshots -> /home/.snapshots   convention: nested under the subvolume
                                       each one snapshots
```

Mount options on every data subvolume: `compress=zstd` (see above) and `noatime` — btrfs is copy-on-write, so even a read-triggered atime update becomes a real write elsewhere on disk; skipping atime avoids that write amplification, at the cost of the handful of atime-dependent tools (some mail servers, `tmpreaper`-style cleaners) this repo doesn't use anyway.

**Swap** is a plain (non-btrfs) partition, sized to match the host's RAM, with disko's `resumeDevice = true` wiring NixOS's hibernation (suspend-to-disk) support automatically. Swap-on-a-btrfs-file is possible but needs extra no-CoW/subvolume ceremony that a dedicated partition avoids entirely — not worth it when a whole partition is cheap on a modern disk.

**The one exception is an encrypted host** (`theseus`): there, swap is an LVM logical volume beside the btrfs root, both inside a single LUKS2 container (LVM-on-LUKS). The reason is that a separate swap partition would need its own encryption. That means a second container with a second TPM enrollment and a second recovery key to keep in step, and swap must be encrypted, because hibernation writes all of RAM to it, unlocked keyring included. With one container, one unlock covers root, swap and resume. The btrfs subvolume layout inside it is unchanged. Unlock is by TPM (`tpm2-device=auto` in crypttab, so the systemd initrd), with the install passphrase as the fallback slot; enrollment is a post-install step, see `docs/bootstrapping-a-host.md`.

**Snapshot service, not a bootloader change:** automatic snapshots are handled by `modules/services/snapper.nix`, gated behind `config.features.snapshots` like any other capability toggle (declared in `modules/options.nix` alongside `docker`, `steam`, etc.). This deliberately does *not* involve switching away from `systemd-boot` to GRUB + `grub-btrfs` for per-snapshot boot menu entries — NixOS's own generation rollback (`nixos-rebuild switch --rollback`) already covers "boot into a previous system state," so a second, overlapping mechanism for that isn't worth the extra bootloader complexity. Snapper's snapshots are for file-level recovery (an accidentally deleted file, browsing `/home` history), used via the `snapper` CLI after a normal boot — not a boot-time concern at all.

## Deployment Model

```bash
# Build and switch to the current configuration
nixos-rebuild switch --flake .

# Update dependencies
nix flake update

# Validate before committing
nix flake check

# Roll back (covers NixOS and integrated Home Manager together)
nixos-rebuild switch --rollback
```

A machine should always be fully recoverable from the Git repository alone — this covers *system configuration and Home Manager–managed dotfiles*, not personal data. Documents, photos, and anything not declared as a Home Manager file are outside the scope of this repository and need their own backup strategy; "recoverable from Git" describes the OS and environment, not the whole disk. Note that this requirement is about the *source*, not the mechanism — both of the two ways Home Manager can own a file (below) satisfy it equally, since both ultimately resolve to something this same Git repository controls.

**Two mechanisms for Home-Manager-owned files, not one.** The default — `source = ./some/path;` or `.text = "..."` — copies content into the Nix store as part of the build: fully reproducible from a single Git commit, but any edit needs a `nixos-rebuild switch` before it takes effect, and the store ends up holding its own copy of the data (kept until old generations are garbage-collected). For static text config this cost is negligible. It stops being negligible for large or frequently-edited content, which is why this repo also uses **`config.lib.file.mkOutOfStoreSymlink`** — a real, ordinary Home Manager API, not a special-cased hack — to symlink a small set of files directly to this repo's own live clone at `~/.dotfiles` instead. Editing one of these then takes effect immediately (the relevant program just needs to reload/restart), no rebuild required. The tradeoff: it requires `~/.dotfiles` to actually be a clone of this repo, kept manually up to date (`git pull`) on every host that uses one of these files — a real manual step Nix doesn't automate, accepted deliberately for the files where it's worth it. See `docs/live-dotfiles.md` for the day-to-day commands and the current list of which files use which mechanism.

Choosing between the two is a per-file judgment call, not a rule: store-copy by default (it's simpler, and correct for anything that needs Nix-side logic — e.g. `home/niri/cfg/input.kdl`'s per-host XKB layout lookup can't be a static file at all); reach for an out-of-store symlink once a file is edited often enough, or is large enough, that "rebuild just to test one change" becomes real friction. Wallpapers (`home/noctalia.nix`'s `wallpaper.directory`) and Niri's static KDL config (`home/niri.nix`'s `mkLiveFile`) both made that call already.

## Command Runner (`just`)

**Introduced in Phase 8, once the command surface has actually grown (previously listed in Part 4 but never used):** the raw commands above are fine for a single host, but they grow — building a *specific* host without switching to it, re-encrypting secrets after adding a recipient, running the full check suite — and typing exact `nix`/`nixos-rebuild` invocations from memory gets error-prone as the repo scales to multiple machines. A thin `justfile` at the repo root wraps these as named recipes without introducing a second source of truth: each recipe calls the same underlying command verbatim, so there's nothing to drift.

```just
# justfile
default:
    @just --list

# Build and switch to the current host's configuration (through nh, for
# its package diff; --ask waits for confirmation before activating)
switch host=`hostname`:
    nh os switch --ask . -H {{host}}

# Build without switching — the safe way to test a host
build host=`hostname`:
    nix build .#nixosConfigurations.{{host}}.config.system.build.toplevel

# Roll back to the previous generation
rollback:
    nixos-rebuild switch --rollback --sudo

# Update flake inputs
update:
    nix flake update

# Run all checks (formatting, static analysis, dead code, per-host builds)
check:
    nix flake check

# Re-encrypt a host's secrets after adding a recipient
secrets-rekey host=`hostname`:
    sops updatekeys hosts/{{host}}/secrets/secrets.yaml
```

This is deliberately last in the roadmap, not first — wrapping commands before the repo has more than one host and a handful of recurring operations would be exactly the kind of premature abstraction this project avoids elsewhere (see **Why We Avoid Over-Engineering**). By Phase 8 the recipes reflect commands that have actually been typed by hand repeatedly, not ones guessed at up front. `direnv` (already part of the terminal stack) puts `just` on `PATH` automatically on entering the repo, so `just` alone is enough to see available recipes.

## Validation and CI

**Implemented in Phase 8.** Formatting and static analysis run as `nix flake check` checks, not as a separate ad hoc script, so `nix flake check` is the single command that gates a commit both locally and in CI. The checks in `flake.nix`:

- `format` — `nixfmt`, i.e. RFC 166 style. **Not `alejandra`**, which earlier drafts of this document recommended: the repo was already hand-written in RFC 166 style, so alejandra would have reformatted every file to gain nothing. (`nixpkgs` now calls this formatter plain `nixfmt`; `nixfmt-rfc-style` is an alias that warns.) Also exposed as `formatter.${system}`, so `nix fmt` formats in place — as a wrapper script rather than the bare `nixfmt` package, so that it applies the same `hardware-configuration.nix` exclusion the `format` check does. A bare formatter reformatted generated files the checks then ignored, leaving every `nix fmt` with a spurious diff.
- `statix` — static analysis / anti-pattern detection, configured by `statix.toml`.
- `deadnix` — dead code detection.
- `build-<hostname>` — one per entry in `nixosConfigurations`, built by `lib.mapAttrs'` over `self.nixosConfigurations` rather than listed by hand, so a host cannot be added without also being checked.

That last one has **one substitution, applied only to a host with `features.gaming`**: the check builds it with stock `pkgs.steam` in place of the Millennium-patched package. Millennium's Bun dependency derivation runs a build inside a fixed-output derivation and so re-rolls its hash on every runner — an upstream defect no re-pin can fix (see `docs/decisions.md`). Everything else in that host's closure is still built for real, and the unsubstituted configuration is still evaluated by `nix flake check`'s own pass over `nixosConfigurations`, so its wiring is still checked. `flake.nix`'s `ciClosure` is the whole of it; it should be deleted the day upstream's FOD stops being a build.

The last of these closes the gap that formatting and static analysis leave: `nix flake check` already *evaluates* every attribute under `nixosConfigurations`, which surfaces most eval errors, but building each host's real system closure catches breakage that only shows up once a derivation actually builds — a bad package reference, a broken overlay, a module that evaluates fine but fails to build. The cost is that a full `nix flake check` is now genuinely expensive; `nix flake check --no-build` (`just check-fast`, and what the repo's own driver script uses) is the routine local gate.

**Two deliberate exclusions**, both recorded in `docs/decisions.md`: generated `hardware-configuration.nix` files are excluded from all three lints (this repo never hand-edits them, so a linter fix would be undone on the next regeneration), and statix's `empty_pattern` and `repeated_keys` lints are disabled in `statix.toml` because they contradict how this repo's modules are deliberately written.

**Test that a check can fail.** Each lint was verified against a deliberately broken canary file before being trusted. A check whose file-selection expression silently matches nothing passes exactly as green as one that works.

`.github/workflows/check.yml` runs `nix flake check` and nothing else, rather than reimplementing a separate validation pipeline — CI and local validation stay identical by construction. Its only addition is the noctalia and chaotic-nyx substituters, which a NixOS host gets from its own config but a CI runner has no way to know about.

`check.yml` is the only workflow. There was briefly a second one, `update.yml`, bumping the `zen-browser` input daily and pushing the lock when a full `nix flake check` passed against it — necessary because `zen-browser` tracked Zen's `twilight` nightly, whose source rots in place: upstream replaces the tarball behind an already-locked revision, and the resulting fixed-output hash mismatch then fails on the next push regardless of what that push changed. **The fix was to stop depending on a rolling source rather than to automate around it**: `home/zen-browser.nix` now tracks the `beta` channel, whose per-release artifacts are immutable, so every input is pinned by revision and narHash and none can rot. That removes the only reason CI ever needed to write to the repo. When the lock moves is a decision about what the machines run, and stays manual (`just update`).

## Naming Conventions

Files use lowercase names describing responsibility, not implementation:

```
Good:  networking.nix, greetd.nix, docker.nix
Avoid: NetworkStuff.nix, DockerSupport.nix
```

Note that `hosts/*/features.nix` and a profile's default-setting file don't share a naming pattern — a profile (e.g. `gaming.nix`) sets `features.*` defaults too, it's just named after its role rather than after "features". When auditing every place a feature gets set, grep for `features =` and `config.features` rather than for files literally named `features.nix`.

---

# Part 4 — Software Stack

This is the **target** stack, not an inventory of what's installed. Items are
marked *planned* where nothing in the repo provides them yet; everything
unmarked is shipping today. `CLAUDE.md` tracks which phase each belongs to.

## Desktop

Niri, greetd, Noctalia Greeter, Noctalia Shell v5 (native theming, GTK/Qt theming templates), fonts, icons, wallpapers, Wayland portals.

## Terminal

Ghostty, Zsh, Starship, Git (+ delta), Lazygit, Neovim, zoxide, yazi, ripgrep,
fd, fzf, eza, bat, btop, Fastfetch, nix-index (prebuilt database) + comma.

## Applications

Zen Browser, Visual Studio Code (official build), Vesktop, Nautilus, Loupe
(image viewer), Papers (PDFs), Celluloid (video), Decibels (audio), Feishin,
Obsidian.

## Gaming

Steam (patched by Millennium), proton-cachyos, Heroic, umu-launcher,
protontricks, Xbox controller drivers (xone + xpadneo). Desktop host only.

Gamescope, MangoHud and Gamemode were in earlier versions of this list and
were **deliberately dropped** in Phase 7 in favour of a minimal stack — as
were Lutris, Bottles, goverlay, ludusavi, steamtinkerlaunch and vkbasalt,
all of which were proposed and declined. protontricks was declined with them
and later asked for anyway; it is now in, via
`programs.steam.protontricks.enable` rather than as a package of its own. Proton GE was replaced by
CachyOS's Proton fork, and the GUI Proton installers (protonup-qt,
protonplus) are deliberately absent, `programs.steam.extraCompatPackages`
doing that job declaratively instead. See `docs/decisions.md` before
re-proposing any of them.

## Networking

Tailscale.

## Containers

Docker Engine, Docker Compose.

## Core Services

PipeWire, Bluetooth, Printing (CUPS + Avahi), NetworkManager, Snapper (btrfs
snapshots). PipeWire and Bluetooth arrive with
`programs.noctalia.recommendedServices.enable` rather than from a module of
this repo's own.

## Development

nixd, nil, nixfmt, statix, deadnix, just, sops and age are provided by
`devShells.${system}.default` (`nix develop`), added in Phase 8 — a fresh
clone needs none of them installed globally. `alejandra` was dropped in
favour of `nixfmt`; see **Validation and CI** above. The `justfile` exists at
the repo root, and an `.envrc` holding `use flake` sits beside it, so direnv
enters that shell on `cd` into the repo.

---

# Part 5 — Roadmap

## Phase 1 — Foundation

**Status: done.** (`CLAUDE.md`'s roadmap table is the authoritative
per-phase status; the notes here describe scope, not progress.)

- Repository structure.
- Flake setup: `specialArgs` wiring for `vars`; `modules/options.nix` declaring the `features` option.
- `variables.nix` / `features.nix` split, each using its correct mechanism.
- sops-nix wired in from the start.
- disko + nixos-anywhere wired in from the start, so every host — including the first — is installed declaratively rather than via manual partitioning.
- Base system modules.
- First bootable configuration. This originally meant "no profiles yet, a host importing modules directly"; `profiles/base.nix` has since been extracted and all three hosts import it.

## Phase 2 — Profiles

**Status: in progress.** `profiles/base.nix` landed once the desktop host was
scaffolded with the same base imports as the VM. What remains is bootstrapping
the desktop host and installing the laptop — and, eventually, the *role*
profiles below, which stay deferred because no two hosts have actually diverged
yet.

- Introduce `profiles/` once at least two hosts exist and their module imports visibly overlap.
- Extract shared imports and default feature values into the first profile(s) (e.g. `desktop.nix`, `server.nix`).

## Phase 3 — Desktop Environment

**Status: done, verified live on `the-entertaining-nios-vm`.**

- Niri (system module + Home Manager split as described above).
- greetd, Noctalia Greeter.
- Noctalia Shell (native theming — see note below on why this replaces Stylix).
- SSH agent auto-unlock at greetd login.
- Wayland session.

**Stylix was dropped, not implemented alongside the above (decision made mid-Phase 3, not anticipated when this roadmap was first written).** Noctalia Shell — the desktop bar/shell paired with Niri here — turned out to already generate a palette from the wallpaper and render it into external app configs (official templates for GTK and Qt, community templates for terminals/editors/browsers) — the same job Stylix would have done. Running both would mean two systems fighting over the same GTK/Qt/terminal config files. `modules/desktop/stylix.nix` will not be created; the module tree above reflects this.

## Phase 4 — Terminal Environment

**Status: done, verified live.** Every item below has landed, including the
Neovim work.

- Ghostty, Zsh, Starship, Git, Lazygit.
- Shell migration into Home Manager.
- Full Neovim configuration (plugins, LSP, etc.) — done. Deliberately **not** ported to native Nix, unlike the rest of this phase: the operator's config (lazy.nvim + Mason) is rewritten upstream at `github:TechieOllie/neovim_dotfiles` instead, and `~/.config/nvim` stays an ordinary manually-cloned git checkout, not Home-Manager-managed at all. `home/neovim.nix` only installs base toolchain prerequisites (a C compiler and the `tree-sitter` CLI for parser compilation, `unzip`/`nodejs`/`go`/`php`/`python3` for Mason's own installers, `programs.nix-ld.enable` for running Mason-installed prebuilt dynamically-linked binaries at all). See `docs/decisions.md` for the full reasoning (a native port was drafted in detail first, then reversed once every finding — a breaking upstream API rewrite, a plugin needing vendoring, lost lazy-loading, a Noctalia-template compatibility hack — showed it bought nothing once Mason/lazy.nvim were kept anyway) and the live-verification details.

## Phase 5 — Theming

**Status: done, verified live.**

Icon theme, cursor theme, GTK/Qt modernization — also folds in theming work
already landed during Phases 3/4 (Noctalia's wallpaper-driven palette, the
official `ghostty`/`gtk3`/`gtk4`/`niri`/`qt` color templates, the `yazi`
community template, the custom `starship`/`lazygit`/`neovim` user templates, niri's
own cursor line) rather than leaving it scattered across those phases.

- Cursor: `home.pointerCursor` (Bibata-Modern-Classic) as the single Home
  Manager source of truth for GTK/Qt/Wayland, plus `modules/desktop/theming.nix`
  installing the package system-wide and `greetd.nix`'s `settings.cursor` so
  the greeter is themed too — resolving the cursor-theme TODO left open
  since Phase 3.
- Icons: Colloid-Dark (`home/gtk.nix`) since 2026-12-09. Its folder icons are
  drawn with KDE colour-scheme classes and it declares
  `FollowsColorScheme=true`, so Luciole repaints folders with the exact
  palette primary from Noctalia's `luciole` template, live. It replaced
  Papirus-Dark, whose fixed-colour folders Noctalia's `papirus-icons`
  community template could only snap to the nearest papirus-folders preset,
  and only through a writable copy of the theme seeded into `~/.local`.
- GTK modernization: `adw-gtk3` gives GTK3 apps a modern, libadwaita-like
  rounded look; GTK4 apps already render rounded via libadwaita itself, so
  no override is needed there.
- Qt: deliberately **color-theming only, no rounded corners**. Kvantum (the
  only way to get rounded Qt widgets) hardcodes its own palette per theme and
  never reads qt5ct/qt6ct's colors — confirmed by reading Kvantum's own
  source, not assumed — so adopting it would mean losing Noctalia's live
  wallpaper-color tracking for Qt apps. Decided to keep the existing
  Fusion + qt5ct/qt6ct live-color path instead, and finally install the
  actual `qt5ct`/`qt6ct` packages via Home Manager's `qt.*` module (a gap
  left open since Phase 4, when only a bare `QT_QPA_PLATFORMTHEME` env var
  was set). Revisit Kvantum + a theme like `kvmarwaita` later as its own
  research task if rounded Qt corners are wanted badly enough to accept that
  trade-off.

See `docs/decisions.md`'s Phase 5 section for full implementation detail
and the exact packages/options verified.

## Phase 6 — Applications

**Status: done, verified live.**

- VS Code, Zen Browser, Vesktop, Nautilus, Feishin, Obsidian.

## Phase 7 — Extra Features

**Status: done — eval-verified, not yet run on hardware.**

- Docker, Tailscale, printing: `modules/services/{docker,tailscale,printing}.nix`, gated on `features.docker`/`features.tailscale`/`features.printing`, enabled on the laptop and desktop. The VM deliberately runs none of them.
- Moonshine (added after the phase, same shape): `modules/services/moonshine.nix`, gated on `features.moonshine`, desktop only. A headless Moonlight-compatible streaming server whose "apps" are a full desktop (a nested Umbriel; niri until 2026-10-20), Steam Big Picture, Heroic in console mode and a remote poweroff, each in its own isolated compositor. The two launcher entries are additionally gated on `features.gaming`, which is the flag that installs them. The module is thin because upstream's `nixosModules.moonshine` already does lingering, `uinput`/`uhid`, udev, the moonshine-wsi Vulkan layer and the system unit. Reachable over the tailnet only — `openFirewall` is deliberately `false`, since `modules/services/tailscale.nix` already trusts `tailscale0`. Config is NixOS-side (`services.moonshine.settings`) with no `home/` counterpart, deliberately. Full reasoning in `docs/decisions.md`.
- Gaming: `profiles/gaming.nix` + `modules/programs/steam.nix` + `modules/hardware/controllers.nix` + `home/heroic.nix`, all gated on `features.gaming`, desktop only. Steam is Millennium-patched, Proton is CachyOS's fork, and the desktop additionally pins `boot.kernelPackages = pkgs.linuxPackages_cachyos` and enables `services.lact` in its own `default.nix`.
- Btrfs snapshots (snapper) — landed early, ahead of the rest of this phase: `modules/services/snapper.nix` and the `features.snapshots` toggle, enabled on the laptop and desktop hosts. See **Filesystem Choice and Snapshots** above; the subvolume layout itself is decided per-host at install time (in that host's `disko.nix`).

Each of `docker`, `steam`, and `gamemode` had been declared as a `features.*` flag
during Phase 1 and later removed, having gone the whole time without a single
module reading it. `docker` returned in this phase alongside the module that
consumes it, per the atomic import-plus-`mkDefault` rule above; `steam` and
`gamemode` did not — the capability is one `features.gaming` flag gating three
modules, not one flag per module.

**The limit of "done" here:** everything the gaming stack configures targets
the desktop, which has no `nixosConfigurations` entry yet, so it was verified
by temporarily importing `profiles/gaming.nix` on the VM, evaluating, and
reverting. That is an evaluation, not a boot. Per this repo's own standing
rule, eval passing is not verification — the first real test is the desktop's
bootstrap.

## Phase 8 — Long-Term Improvements

**Status: done, except multi-host hardening, which is blocked on hardware.**

- `nix flake check` as unified CI gate — done. `.github/workflows/check.yml` runs that one command; `flake.nix` carries `checks` (format/statix/deadnix/per-host closure builds), `formatter` and `devShells`. `.github/workflows/update.yml` was added afterwards, the first time a rolling input's source rotted and failed an unrelated push. See **Validation and CI** above.
- Command runner (`justfile`) — done, at the repo root, wrapping `switch`, `build`, `eval`, `rollback`, `update`, `check`, `check-fast`, `fmt`, `iso`, `secrets-rekey` and `install`.
- Configuration polishing — done: the unfree allow-list moved out from behind the wrong feature gate (see above), and the whole repo was brought under a formatter.
- Documentation upkeep — done: this file, `CLAUDE.md`, `docs/decisions.md` and every directory README were brought back in line with what's on disk.
- Multi-host support hardening — **partly closed; what remains needs the machines.** The desktop has since been brought up to the laptop's level: a `nixosConfigurations` entry, a sops age key registered in `.sops.yaml`, its real system disk resolved to a `/dev/disk/by-id/` path, and the niri desktop stack wired to `features.niri`. Adding that flake entry also means CI builds the Phase 7 gaming stack's closure for the first time, since the desktop is its only consumer. It now also has a generated `hardware-configuration.nix` and an encrypted `secrets/secrets.yaml` carrying both its password hash and a real per-host SSH key. The 2 TB storage drive has since been attached and its placeholder resolved to a real `by-id` path. Still open, and not a documentation problem: the laptop's `/dev/CHANGEME` placeholder. Nothing in this repo can close it.
- *Worth considering, not committing to yet:* NixOS's `nixosTest` framework can boot a host's config in a QEMU VM and assert on runtime behavior (does Docker actually start, does greetd actually produce a login) — a step beyond "does it build" that the current CI gate doesn't cover. Heavier to set up and run, so introduce it only if a build-only check has actually let a real regression through.
- *Worth considering, not committing to yet:* once `hosts/` has several entries, `flake.nix`'s per-host list in `nixosConfigurations` could be generated from `builtins.readDir ./hosts` instead of hand-maintained. Don't do this until adding a host to the list-by-hand has actually become repetitive — doing it earlier is exactly the kind of abstraction-before-the-pattern-repeats this project avoids.

---

# Design Principles Summary

When making changes, prefer:

- Readability over cleverness.
- One responsibility per module.
- Comments explaining *why* a setting exists, not just what it does.
- Declarative configuration over imperative steps.
- Minimal duplication — one source of truth per document, per value.
- Small, understandable commits.
- Reusable modules, reusable profiles.
- Abstractions introduced only once a pattern has already repeated.
- A single mechanism (`config.features.*`, a declared NixOS option) governing whether functionality is active — profiles set `mkDefault` values, hosts set normal-priority overrides, modules only ever read `config.features.*`.

Avoid premature abstraction, avoid duplicate sources of truth, and avoid a module needing to know which machine or profile is using it.

---

# Target Repository Structure

```
.
├── flake.nix
├── flake.lock
│
├── hosts/
│   ├── laptop/
│   │   ├── default.nix
│   │   ├── hardware-configuration.nix
│   │   ├── variables.nix
│   │   ├── features.nix
│   │   ├── disko.nix
│   │   ├── secrets.nix
│   │   └── secrets/
│   │       └── secrets.yaml
│   └── ...
│
├── profiles/
│   ├── laptop.nix
│   ├── desktop.nix
│   ├── gaming.nix
│   ├── server.nix
│   └── workstation.nix
│
├── modules/
│   ├── system/
│   ├── hardware/
│   ├── desktop/
│   ├── services/
│   └── programs/
│
├── home/
│
├── lib/
│
├── overlays/
│
├── pkgs/
│
├── scripts/
│
├── wallpapers/
│
├── assets/
│
└── docs/
```
