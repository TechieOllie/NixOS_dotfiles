# User half of Luciole, the Umbriel hosts' file manager (system half,
# including the file-picker portal: modules/desktop/luciole.nix). Replaced
# Nautilus there on 2026-12-09; home/nautilus.nix keeps the VM's.
#
# Theming needs nothing here: Noctalia's builtin "luciole" template writes
# ~/.config/luciole/colors.toml (home/noctalia.nix), and color_scheme
# "auto" (the default) follows it live. Sidebar bookmarks are GTK's shared
# ~/.config/gtk-3.0/bookmarks, declared in home/xdg-user-dirs.nix; Luciole
# shows a symlinked file but refuses to edit it, so pin folders there.
#
# `settings` is Luciole's base config.toml, validated at build time by
# upstream's module (`luciole config validate` rejects unknown keys). The
# in-app Settings dialog writes ~/.config/luciole/settings.toml instead,
# which overrides it key by key — the same sidecar shape as Noctalia's
# settings.toml: a value once changed in the UI shadows this file until
# that key is removed from there.
{
  lib,
  osConfig,
  luciole,
  ...
}:
let
  opacity = import ./transparency.nix osConfig;

  # Every type Luciole's own desktop entry declares except inode/directory,
  # read from its source rather than guessed, so a default can't name a type
  # it won't take. It browses them as folders (browse_archives, default on);
  # extraction is a context-menu action from there.
  archiveTypes = [
    "application/zip"
    "application/x-tar"
    "application/x-7z-compressed"
    "application/vnd.rar"
    "application/x-rar"
    "application/x-rar-compressed"
    "application/x-compressed-tar"
    "application/x-bzip2-compressed-tar"
    "application/x-bzip-compressed-tar"
    "application/x-xz-compressed-tar"
    "application/x-zstd-compressed-tar"
    "application/gzip"
    "application/x-bzip2"
    "application/x-xz"
    "application/zstd"
  ];
in
{
  imports = [ luciole.homeModules.default ];

  config = lib.mkIf osConfig.features.umbriel {
    # Upstream's module mkDefaults the flake's package, the same store path
    # the system half installs. Leave it: nulling the package would also
    # skip the config validation (its config_file.nix needs one to run).
    programs.luciole = {
      enable = true;

      # Carried over from home/nautilus.nix's dconf preferences, where
      # Luciole has an equivalent: icon view, hidden files shown, a Delete
      # Permanently entry beside Move to Trash, and the type and modified
      # date under each icon. Nautilus' "detailed" date is Luciole's
      # default "iso". show-create-link has no counterpart.
      settings.browser = {
        # Its own background only, so text and icons stay opaque. The blur
        # behind it is a window rule (home/umbriel/cfg/rules.toml).
        background_opacity = opacity;

        view_mode = "grid";
        show_hidden = true;
        show_permanent_deletion = true;
        show_type_caption = true;
        show_modified_caption = true;

        # "Open in Terminal". Nothing sets $TERMINAL, and its automatic
        # discovery needn't find Ghostty first.
        terminal_command = "ghostty";
      };
    };

    # Needs home/xdg-mime-apps.nix enabled to reach disk at all. Folders
    # matter beyond the file manager: with no inode/directory default,
    # xdg-open fell back to VS Code (see home/nautilus.nix).
    xdg.mimeApps.defaultApplications = lib.genAttrs (archiveTypes ++ [ "inode/directory" ]) (
      _: "dev.noctalia.luciole.desktop"
    );
  };
}
