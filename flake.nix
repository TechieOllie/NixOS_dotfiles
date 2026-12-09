{
  description = "NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    noctalia-greeter = {
      url = "github:noctalia-dev/noctalia-greeter";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Deliberately not following this repo's nixpkgs (would disable
    # Noctalia's Cachix binary cache) and deliberately pinned to the
    # `cachix` branch rather than `main` — per upstream's own docs, `main`
    # may point at a commit CI hasn't finished caching yet, while `cachix`
    # always points at the latest commit that's already been built and
    # pushed to the cache. Tracking `main` cost a ~20min from-source build
    # of this native Wayland/OpenGL project before this was caught.
    noctalia.url = "github:noctalia-dev/noctalia/cachix";

    # Zen Browser isn't in nixpkgs at all (confirmed via nix eval against
    # this repo's pinned nixpkgs revision) — this community flake provides
    # the package + a home-manager module (programs.zen-browser). Follows
    # this repo's nixpkgs/home-manager, unlike noctalia above: no separate
    # binary cache to lose by doing so.
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # CachyOS's Proton fork and gaming kernel (Phase 7). Neither exists in
    # nixpkgs — confirmed against this repo's pinned revision, where the
    # only "cachy" attribute is `ananicy-rules-cachyos`. Deliberately does
    # **not** follow this repo's nixpkgs, on upstream's own instruction:
    # following it produces hash mismatches against their prebuilt cache,
    # which for `linuxPackages_cachyos` means compiling a kernel from
    # source. Same tradeoff already accepted for `noctalia` above. The
    # substituter is wired in by `chaotic.nixosModules.default` itself, so
    # unlike noctalia there's no nix.settings block of our own to keep in
    # sync.
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    # Millennium (Steam client mod framework) is likewise absent from
    # nixpkgs — there's an open packaging request, and upstream ships this
    # flake instead. It pins its own nixpkgs on purpose (its Bun
    # fixed-output derivation is version-sensitive and breaks when the
    # revision moves), so following ours is not an option either. The cost
    # is a third nixpkgs in the closure and a Steam that trails ours by a
    # patch release.
    millennium = {
      url = "github:SteamClientHomebrew/Millennium?dir=packages/nix";
    };

    # Moonshine, a headless Moonlight-compatible game/desktop streaming
    # server. Not in nixpkgs (confirmed against this repo's pinned
    # revision); upstream ships the flake, whose nixosModules.moonshine is
    # the whole install procedure — lingering, uinput/uhid, udev rules, the
    # moonshine-wsi Vulkan layer and the system unit — done declaratively.
    #
    # Unlike noctalia/chaotic/millennium above this one *does* follow our
    # nixpkgs: upstream publishes no binary cache, so there is no cache to
    # lose by following, and not following would mean a fourth nixpkgs in
    # the closure for nothing. The cost either way is that moonshine builds
    # from source (~300 derivations), which the full `nix flake check`
    # closure-build for the desktop now pays for.
    moonshine = {
      url = "github:hgaiser/moonshine";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Star Citizen's RSI Launcher (wine-astral, DXVK, the launcher's install
    # script) and the sysctl/udev prerequisites, from the Star Citizen Linux
    # Users Group's own flake. Not in nixpkgs. Deliberately does **not**
    # follow this repo's nixpkgs: its Cachix cache is built against its own
    # pin, and a miss means compiling a Wine fork from source. Imported by
    # modules/programs/star-citizen.nix, desktop only.
    nix-citizen.url = "github:LovingMelody/nix-citizen";

    # Claude Code, on its own update cadence. Upstream ships a release most
    # days, and nixpkgs' `claude-code` trails it by however long the bump PR
    # takes to reach nixos-unstable — while moving it any faster meant
    # `nix flake update`, i.e. a whole new nixpkgs for one CLI. This flake
    # is bumped hourly by its own CI, so `nix flake update claude-code`
    # (`just update-claude-code`) moves Claude Code and nothing else.
    #
    # Only its package.nix is used, called with *our* pkgs in
    # home/claude-code.nix, so the flake's own nixpkgs is never evaluated
    # and the `.follows` just keeps a second copy out of flake.lock. That is
    # also why the binary cache it advertises is not wired in: the package
    # is a fetchurl of Anthropic's prebuilt native binary plus a wrapper,
    # so there is nothing to compile and nothing a cache would save.
    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # A prebuilt nix-index database, published weekly, so nix-locate,
    # command-not-found and comma work without anyone running the
    # hour-long `nix-index` crawl locally. The database is a plain fetch of
    # a release asset, so following nixpkgs costs no cache. It is pinned
    # like any input: it moves on `nix flake update`, and between updates
    # it describes the nixpkgs of its own release week. Imported by
    # home/nix-index.nix.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Umbriel, Noctalia's own wlroots compositor — features.umbriel's
    # compositor, the alternative to niri. Not following this repo's
    # nixpkgs, for exactly noctalia's reason above: upstream's docs say a
    # `.follows` defeats its Cachix cache, which would mean building a
    # wlroots/SceneFX compositor from source on every host. Pinned to the
    # `cachix` branch for the same reason too — it only ever points at a
    # commit the cache already holds. Imported by modules/desktop/umbriel.nix.
    umbriel.url = "github:noctalia-dev/umbriel/cachix";

    # Luciole, Noctalia's own file manager — the Umbriel hosts' replacement
    # for Nautilus. Same rules as noctalia and umbriel above, for the same
    # reason: no `.follows` (it would miss noctalia.cachix.org, which
    # serves it) and the `cachix` branch, which only points at cached
    # commits. Imported by modules/desktop/luciole.nix and home/luciole.nix.
    luciole.url = "github:noctalia-dev/luciole/cachix";

    # Per-model hardware quirks, for theseus (Framework 13 Pro, Intel Core
    # Ultra Series 3): fprintd, fwupd, the Framework EC kernel module and
    # framework-tool, iio sensors, and the laptop power defaults. Its own
    # nixpkgs input only feeds its formatter and tests; the modules a host
    # imports are evaluated with *our* pkgs either way, so following just
    # keeps a second nixpkgs out of flake.lock (claude-code's reasoning
    # above). Imported by hosts/theseus/default.nix.
    nixos-hardware = {
      url = "github:NixOS/nixos-hardware";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The Plymouth theme. Source only: modules/system/plymouth.nix builds its
    # package with our pkgs and skips its NixOS module.
    x-plymouth = {
      url = "github:x-tech-laboratories/X-Plymouth";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      home-manager,
      disko,
      sops-nix,
      noctalia-greeter,
      noctalia,
      zen-browser,
      chaotic,
      millennium,
      moonshine,
      nix-citizen,
      claude-code,
      nix-index-database,
      umbriel,
      luciole,
      nixos-hardware,
      x-plymouth,
      ...
    }:
    let
      system = "x86_64-linux";
      inherit (nixpkgs) lib;
      pkgs = nixpkgs.legacyPackages.${system};
      installerVars = import ./hosts/installer/variables.nix;
      mkHost = import ./lib/mkHost.nix {
        inherit
          nixpkgs
          disko
          sops-nix
          home-manager
          noctalia-greeter
          noctalia
          zen-browser
          chaotic
          millennium
          moonshine
          nix-citizen
          claude-code
          nix-index-database
          umbriel
          luciole
          nixos-hardware
          x-plymouth
          ;
      };

      # A repo-wide lint/format check as a derivation, so `nix flake check`
      # is the one command that gates a commit both locally and in CI
      # (ARCHITECTURE.md, "Validation and CI") rather than a second script
      # CI would have to reimplement.
      mkLint =
        name: deps: script:
        pkgs.runCommandLocal "check-${name}" { nativeBuildInputs = deps; } ''
          cd ${self}
          ${script}
          touch $out
        '';

      # Every hand-written .nix file. hardware-configuration.nix is excluded
      # throughout: nixos-generate-config writes it, so making it satisfy a
      # formatter or a linter would be undone the next time a host is
      # regenerated. (statix reads the same exclusion from statix.toml.)
      handWrittenNix = "$(find . -name '*.nix' -not -name 'hardware-configuration.nix')";

      # What CI actually realizes for a host. Normally that is the host's
      # own system closure, unmodified — the point of the build checks
      # below. A host importing profiles/gaming.nix is the one exception:
      # its closure pulls in Millennium, whose Bun dependency derivation
      # runs a *build* inside a fixed-output derivation, which is the one
      # thing an FOD cannot promise. Its hash re-rolls on every runner (a
      # different wrong hash each time, so no re-pin can ever hold), and
      # nothing repo-side fixes that — see the standing gotcha in CLAUDE.md
      # and Phase 7 in docs/decisions.md.
      #
      # So the check builds that host with stock Steam substituted for the
      # Millennium-patched one. Every other path in the closure — the niri
      # stack, proton-cachyos, the controller modules, Home Manager — is
      # still built for real; only the single package upstream cannot make
      # reproducible is swapped out. The unsubstituted config is still
      # *evaluated*, by `nix flake check`'s own pass over
      # nixosConfigurations, so a change that breaks Millennium's wiring at
      # eval time still fails here. Drop this the day upstream's FOD stops
      # being a build (nixpkgs#382086 would also make it moot).
      #
      # The same host also skips one protontricks test. Its package is always
      # rebuilt (programs.steam bakes extraCompatPaths into it, so it is never
      # in a cache), and 1.15.0 added test_get_runtime_library_paths, which
      # runs the real steam-run — a bubblewrap sandbox nested inside Nix's.
      # That passes on a NixOS host and fails on GitHub's Ubuntu runner, so
      # it is skipped here only; the machine still runs the full suite.
      ciClosure =
        host:
        (
          if host.config.features.gaming then
            host.extendModules {
              modules = [
                (
                  { lib, pkgs, ... }:
                  {
                    programs.steam.package = lib.mkForce pkgs.steam;
                    # makeOverridable, because overridePythonAttrs drops the
                    # .override the steam module calls to add extraCompatPaths.
                    programs.steam.protontricks.package = lib.makeOverridable (
                      args:
                      (pkgs.protontricks.override args).overridePythonAttrs (old: {
                        disabledTests = (old.disabledTests or [ ]) ++ [ "test_get_runtime_library_paths" ];
                      })
                    ) { };
                  }
                )
              ];
            }
          else
            host
        ).config.system.build.toplevel;
    in
    {
      nixosConfigurations.the-entertaining-nios-vm = mkHost {
        inherit system;
        hostPath = ./hosts/the-entertaining-nios-vm;
      };

      # Framework 13 Pro: the only encrypted host (LUKS2 + TPM).
      nixosConfigurations.theseus = mkHost {
        inherit system;
        hostPath = ./hosts/theseus;
      };

      # Wired in before the machine has ever been installed, deliberately:
      # the `checks` attribute below is derived from this set, so an entry
      # here is what makes CI build this host's closure — and this is the
      # only host that imports profiles/gaming.nix, so until now the entire
      # Phase 7 gaming stack was never built by anything.
      nixosConfigurations.the-entertaining-nios-desktop = mkHost {
        inherit system;
        hostPath = ./hosts/the-entertaining-nios-desktop;
      };

      # Mid-2011 21.5" iMac (iMac12,1): the only host running GNOME rather
      # than niri, the only one with more than one human account (ol plus
      # three non-admin users, see hosts/inotmac/variables.nix), and the
      # only real host on plain ext4 — a single spinning 2011 SATA HDD is
      # not the case btrfs's CoW overhead is free on. See hosts/inotmac/.
      nixosConfigurations.inotmac = mkHost {
        inherit system;
        hostPath = ./hosts/inotmac;
      };

      # Bootstrap tool, not a host: a minimal installer ISO with the
      # operator's key pre-authorized for root, so nixos-anywhere can SSH in
      # without any manual console step. Reads hosts/installer/variables.nix
      # (the operator's identity and keyboard, not a real host — see that
      # file's own comment) rather than any one real host's variables.nix.
      packages.${system}.installer-iso =
        (nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
            {
              users.users.root.openssh.authorizedKeys.keys = installerVars.user.sshPublicKeys;
              # Everything typed on this image is typed on one of the
              # operator's own French keyboards — see variables.nix.
              console.keyMap = installerVars.system.keyMap;
            }
          ];
        }).config.system.build.isoImage;

      # `nix fmt`. This is the RFC 166 style formerly packaged as
      # nixfmt-rfc-style, which nixpkgs has since made plain `nixfmt` (the
      # old attribute is now an alias that warns). Chosen over
      # ARCHITECTURE.md's original alejandra suggestion because the repo was
      # already hand-written in this style — adopting alejandra would have
      # reformatted every .nix file to gain nothing. See docs/decisions.md.
      # Wrapped rather than bare, so that `nix fmt` honours the same
      # hardware-configuration.nix exclusion the format check does —
      # otherwise the formatter reformats generated files the checks then
      # ignore, and every `nix fmt` produces a spurious diff. Nix hands the
      # formatter the paths to format (none at all when invoked bare, which
      # left plain nixfmt reading stdin and erroring); directories are
      # expanded here, and a generated file named explicitly is skipped too.
      formatter.${system} = pkgs.writeShellApplication {
        name = "nixfmt-repo";
        runtimeInputs = [
          pkgs.nixfmt
          pkgs.findutils
        ];
        text = ''
          targets=( "$@" )
          [ ''${#targets[@]} -gt 0 ] || targets=( . )

          files=()
          for target in "''${targets[@]}"; do
            if [ -d "$target" ]; then
              while IFS= read -r -d "" file; do
                files+=( "$file" )
              done < <(find "$target" -name '*.nix' -not -name 'hardware-configuration.nix' -print0)
            elif [ "$(basename "$target")" != hardware-configuration.nix ]; then
              files+=( "$target" )
            fi
          done

          [ ''${#files[@]} -eq 0 ] || nixfmt "''${files[@]}"
        '';
      };

      # `nix develop` — the tools this repo is maintained with, so a fresh
      # clone needs nothing installed globally. direnv (already part of the
      # terminal stack) picks this up automatically.
      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          just
          nixfmt
          statix
          deadnix
          nixd
          nil
          sops
          age
        ];
      };

      checks.${system} = {
        format = mkLint "format" [ pkgs.nixfmt ] "nixfmt --check ${handWrittenNix}";
        statix = mkLint "statix" [ pkgs.statix ] "statix check .";
        deadnix = mkLint "deadnix" [ pkgs.deadnix ] "deadnix --fail ${handWrittenNix}";
      }
      # `nix flake check` already *evaluates* every nixosConfigurations
      # entry; these go one step further and build each host's real system
      # closure, which is what catches a module that evaluates fine but
      # fails to build. Derived from self.nixosConfigurations rather than
      # listed by hand, so a new host can't be added without also being
      # checked.
      // lib.mapAttrs' (
        name: host: lib.nameValuePair "build-${name}" (ciClosure host)
      ) self.nixosConfigurations;
    };
}
