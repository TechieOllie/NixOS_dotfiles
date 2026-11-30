# System half of Umbriel, features.desktop's other compositor (the
# alternative to niri.nix). Package, Wayland session entry, the
# umbriel.service user unit and xdg-desktop-portal-umbriel all come from
# upstream's own module; user config lives in home/umbriel.nix. What every
# compositor needs (NIXOS_OZONE_WL, the keyring daemon, wl-clipboard) is in
# session.nix, and greetd.nix picks the `umbriel` session from the flag.
#
# No XWayland wiring here, unlike niri.nix: Umbriel's package wraps plain
# Xwayland onto the compositor's own PATH and starts it itself
# (general.xwayland defaults true), so Steam's X11-only client has a DISPLAY
# without xwayland-satellite.
{
  config,
  lib,
  umbriel,
  ...
}:
{
  # Imported unconditionally, like greetd.nix's noctalia-greeter module, so
  # only the hosts that import this file carry the input at all.
  imports = [ umbriel.nixosModules.default ];

  config = lib.mkIf config.features.umbriel {
    programs.umbriel.enable = true;

    # Upstream routes every portal interface to its own portal, then GTK's.
    # That covers GlobalShortcuts with no setting here: since the 2026-11-30
    # bump xdg-desktop-portal-umbriel implements it, so an app can register
    # a shortcut that fires while unfocused (push-to-talk, recorder hotkeys).
    # Each new one needs a physical approval key press the first time; to
    # rebind or disable one, `[global_shortcuts."<app-id>"]` in
    # home/umbriel/cfg/ (Umbriel's configuration.md, "Global shortcuts").
    # programs.niri additionally sends Secret to gnome-keyring, and nothing
    # here would otherwise: an app asking the Secret portal for a key (a
    # Flatpak, or anything libsecret-over-portal) would get no answer. The
    # keyring daemon itself is enabled in session.nix.
    xdg.portal.config.umbriel."org.freedesktop.impl.portal.Secret" = "gnome-keyring";

    # Workaround for an upstream regression, removable once it is fixed.
    # PipeWire's x11-bell module connects to DISPLAY=:0, and Umbriel's
    # Xwayland is lazy: shut down when the last X client exits, restarted on
    # demand. Every shutdown hands the module an X11 I/O error. It always
    # did, harmlessly, until the 2026-10-25 input bump rebuilt pipewire 1.6.9
    # against libX11 1.8.14 (from 1.8.13; glibc moved too): since then the
    # module's error handler segfaults PipeWire (loop_destroy_source ←
    # x11_io_error_exit_handler ← _XIOError), killing every audio stream (Zen
    # stays silent) and dropping Bluetooth headsets with it. To retire this,
    # remove the block and check that `coredumpctl list pipewire` stays empty
    # across an X11 app closing. Nothing on a Wayland desktop needs X11 bells
    # played as sounds anyway. See docs/decisions.md, 2026-11-05.
    services.pipewire.extraConfig.pipewire."90-no-x11-bell" = {
      "context.properties"."module.x11.bell" = false;
    };

    # Substitute prebuilt Umbriel instead of building a wlroots/SceneFX
    # compositor from source — the reason flake.nix's umbriel input
    # deliberately doesn't follow this repo's nixpkgs. Same shape as
    # noctalia.nix's block.
    nix.settings = {
      substituters = [ "https://umbriel.cachix.org" ];
      trusted-public-keys = [
        "umbriel.cachix.org-1:JfNq/2yg2S6D6z4Z2dVSZrZlDPQTKtexB6GAVLD98nw="
      ];
    };
  };
}
