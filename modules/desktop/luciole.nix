# System half of Luciole, Noctalia's own file manager — the Umbriel hosts'
# replacement for Nautilus (nautilus.nix stays for the niri VM). The user
# half (preferences, mime defaults, the Noctalia color template) lives in
# home/luciole.nix.
#
# Gated on features.umbriel rather than features.desktop: the two Umbriel
# hosts are exactly the ones that swapped, and xdg-desktop-portal-umbriel's
# own umbriel-portals.conf already prefers Luciole for FileChooser
# (`org.freedesktop.impl.portal.FileChooser=luciole;gtk`). So putting the
# package in xdg.portal.extraPortals — which is what links its
# luciole.portal into the portal search path — is the whole of making it
# every app's Open/Save dialog; nothing in xdg.portal.config is needed.
# Without it, the config's `gtk` fallback takes over and dialogs stay GTK's.
#
# Upstream's NixOS module only installs the package. Its runtime helpers
# (ffmpeg/ffmpegthumbnailer/poppler/7zz/bubblewrap, gvfs's GIO module) are
# wrapped onto its own PATH and GIO_EXTRA_MODULES, so it makes its own
# thumbnails and needs no tumbler. What it can't wrap is system-wide:
#   - services.gvfs.enable: the gvfsd daemons behind Trash, MTP/PTP devices
#     and smb/sftp locations — the GIO module alone finds nothing to talk to.
#   - programs.gphoto2.enable: the udev ID_GPHOTO2 tag gvfs needs before a
#     PTP camera shows up at all (the desktop's Nikon; see nautilus.nix).
#   - programs.dconf.enable: not Luciole's — the other GTK apps' settings
#     (home/gtk.nix's dconf.settings) need it. upstream's umbriel module
#     already mkDefaults it on; restated so dropping nautilus.nix from a
#     host can't quietly take it away.
#
# The package comes from noctalia.cachix.org, already trusted by
# modules/desktop/noctalia.nix on every desktop host.
{
  config,
  lib,
  pkgs,
  luciole,
  ...
}:
{
  imports = [ luciole.nixosModules.default ];

  config = lib.mkIf config.features.umbriel {
    programs.luciole.enable = true;
    xdg.portal.extraPortals = [ luciole.packages.${pkgs.stdenv.hostPlatform.system}.default ];

    programs.dconf.enable = true;
    services.gvfs.enable = true;
    programs.gphoto2.enable = true;
  };
}
