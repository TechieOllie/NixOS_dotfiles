# User-level Ghostty config. No system half. Merges the operator's live
# ~/.config/ghostty/config and ~/.config/ghostty/config.ghostty (the
# latter was never actually loaded under that filename, but its settings
# read like intended additions) into the one real config Home Manager
# manages.
#
# Deliberately does NOT set programs.ghostty.themes.noctalia (or manage
# ~/.config/ghostty/themes/noctalia in any way) — that file is Noctalia
# v5's own runtime-generated output (its "ghostty" template, confirmed by
# reading assets/templates/builtin.toml + ghostty/apply.sh in the
# noctalia flake input directly), regenerated whenever the wallpaper /
# palette changes. Managing it here would immediately go stale and
# conflict with Noctalia's own writes — the same class of conflict
# already fixed once for niri/noctalia.kdl. See home/noctalia.nix, where
# "ghostty" is added to theme.templates.builtin_ids to keep this in sync
# automatically instead.
# Self-gates on osConfig.features.workstation: this is part of the
# operator's personal terminal environment, wanted only on machines they
# actually work on. inotmac is not one — ol holds an admin account there
# and nothing else — so the whole toolkit stays off it. Zsh and Starship
# are deliberately *not* on this flag: a login shell that behaves the way
# its owner expects is worth having even on a machine visited only to fix
# something.
{
  config,
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  opacity = import ./transparency.nix osConfig;
in
lib.mkIf osConfig.features.workstation {
  programs.ghostty = {
    enable = true;
    package = pkgs.ghostty;

    settings = {
      "font-family" = "JetBrainsMono Nerd Font";
      theme = "noctalia";
      "background-opacity" = opacity;
      # Ask the compositor for blur (ext-background-effect-v1). Not left to a
      # window rule: a GTK 4 client can send an empty blur region, and that
      # overrides the rule.
      "background-blur" = opacity < 1.0;
      "shell-integration-features" = "ssh-env,ssh-terminfo";

      # Only what Ghostty's defaults lack; `ghostty +list-keybinds` shows the
      # merged set. The defaults kept as they are: Ctrl+Shift+O/E split
      # right/down, Ctrl+Alt+arrows focus, Ctrl+Shift+Enter zoom.
      keybind = [
        # Focus with hjkl too, as in Umbriel's binds.
        "ctrl+alt+h=goto_split:left"
        "ctrl+alt+j=goto_split:down"
        "ctrl+alt+k=goto_split:up"
        "ctrl+alt+l=goto_split:right"

        # The default resize binds are Super+Ctrl+Shift+arrows, which the
        # compositor takes first (column-move-to-output). J replaces a
        # default that opens the screen's contents as a file.
        "ctrl+alt+shift+arrow_left=resize_split:left,40"
        "ctrl+alt+shift+arrow_down=resize_split:down,40"
        "ctrl+alt+shift+arrow_up=resize_split:up,40"
        "ctrl+alt+shift+arrow_right=resize_split:right,40"
        "ctrl+alt+shift+h=resize_split:left,40"
        "ctrl+alt+shift+j=resize_split:down,40"
        "ctrl+alt+shift+k=resize_split:up,40"
        "ctrl+alt+shift+l=resize_split:right,40"
        "ctrl+alt+e=equalize_splits"

        # The default closes the whole tab, splits included. This closes the
        # focused split, and the tab once it is the last one.
        "ctrl+shift+w=close_surface"
      ];
    };
  };

  # The shell integration's prompt marks (OSC 133, `cl=line`) are what let
  # Ghostty clear and redraw the prompt on resize. Starship's $fill pads
  # line 1 to exactly the terminal width, so without them a resize reflows
  # that line and leaves a stale copy behind. Locally Ghostty points
  # GHOSTTY_RESOURCES_DIR at the integration and Home Manager sources it,
  # but nothing carries that over SSH. A Ghostty client is still
  # recognisable there by the TERM that ssh-terminfo sets (TERM_PROGRAM
  # would need AcceptEnv on sshd), so source this host's own copy. With
  # GHOSTTY_SHELL_FEATURES unset it adds the prompt marks and nothing else.
  programs.zsh.initContent = lib.mkOrder 1000 ''
    if [[ -n $SSH_CONNECTION && -z $GHOSTTY_RESOURCES_DIR && $TERM == xterm-ghostty ]]; then
      source ${config.programs.ghostty.package}/share/ghostty/shell-integration/zsh/ghostty-integration
    fi
  '';

  # Home Manager validates this config (`ghostty +validate-config`) as its
  # onChange, and on a fresh install that runs before Noctalia's first
  # template pass has written themes/noctalia — so the unknown theme failed
  # the whole home-manager-ol.service on theseus's first boot, skipping
  # every activation step after it. An empty theme is valid, and the
  # template renders the whole file over it. Create-if-missing only, so it
  # never clobbers a rendered palette. Same shape as seedNiriStyle in
  # home/noctalia.nix.
  home.activation.seedGhosttyTheme =
    lib.hm.dag.entryBetween [ "onFilesChange" ] [ "writeBoundary" ]
      ''
        theme="${config.xdg.configHome}/ghostty/themes/noctalia"
        if [ ! -e "$theme" ]; then
          run mkdir -p "$(dirname "$theme")"
          run touch "$theme"
        fi
      '';
}
