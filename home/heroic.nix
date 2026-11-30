# Heroic Games Launcher — Epic, GOG and Amazon libraries, the half of the
# game library Steam doesn't cover. Purely user-level (no service, no
# system integration), so unlike modules/programs/steam.nix it lives
# entirely here, matching the other Phase 6 applications.
{
  osConfig,
  lib,
  pkgs,
  ...
}:
lib.mkIf osConfig.features.gaming {
  home.packages = [
    pkgs.heroic

    # Not a launcher of its own, and not optional in practice: umu is the
    # runtime Heroic hands its Proton games to. Steam runs Proton inside
    # its own container (pressure-vessel + the Steam Linux Runtime); Heroic
    # on its own runs Proton bare against host libraries, which is the
    # usual cause of "runs under Steam, breaks under Heroic". umu gives
    # Heroic that same containerised runtime, so a game behaves the same
    # either side.
    pkgs.umu-launcher
  ];

  # The same proton-cachyos build Steam gets from
  # programs.steam.extraCompatPackages. That option only exports
  # STEAM_EXTRA_COMPAT_TOOLS_PATHS into Steam's own FHS environment, so
  # Heroic — a separate app with its own search paths — never sees it, and
  # the compatibility dropdown offers only whatever was downloaded by hand.
  #
  # Heroic scans ~/.config/heroic/tools/proton/<name>/proton (plus Steam's
  # compatibilitytools.d, which this repo deliberately doesn't populate:
  # extraCompatPackages means no such directory exists). Linking the store
  # path in under a name of our choosing is the declarative equivalent of
  # Heroic's own downloader, which writes real directories there — the
  # app-owned mutable state the standing gotchas are about.
  #
  # The link target is the package's `steamcompattool` output, which is
  # where the Proton tool tree (proton, toolmanifest.vdf, files/) lives —
  # the same shape as proton-ge-bin below. It has moved twice: $out/bin
  # until chaotic's 2026-10 layout change, then $out itself, until the
  # 2026-11 rename to proton-cachyos-bin_x86_64_v3 left $out a 113-byte
  # text stub ("should not be installed into environments"). Either stale
  # link evaluates green and Heroic only says "Wine not found" at launch,
  # so if that returns, check where `proton` sits in the store path first.
  #
  # The link names are load-bearing: Heroic stores each game's chosen
  # Proton as a path under this directory (GamesConfig/<id>.json), so
  # renaming a link orphans every game using it. "proton-cachyos" holds
  # the x86-64-v3 build now, and "GE-Proton-latest" is the name Heroic's
  # own downloader used for the copy this replaced.
  home.file.".config/heroic/tools/proton/proton-cachyos".source =
    pkgs.proton-cachyos-bin_x86_64_v3.steamcompattool;
  home.file.".config/heroic/tools/proton/GE-Proton-latest".source =
    pkgs.proton-ge-bin.steamcompattool;
}
