# Camera app. theseus's webcam (Framework's "Laptop Webcam Module (2nd
# Gen)", a plain UVC device at /dev/video0) worked from the kernel's side,
# but nothing on the Noctalia desktop could show it — only OBS Studio, by
# way of a V4L2 capture source. inotmac already gets Snapshot from GNOME's
# stock app set (modules/desktop/gnome.nix); this gives the other desktop
# stack the same tool.
#
# Snapshot is GNOME's own, GTK4/libadwaita like Nautilus, Loupe and Papers,
# so it inherits this repo's existing theming with nothing new needed here.
# It reaches the camera through xdg-desktop-portal's Camera portal and
# PipeWire (whose WirePlumber exposes V4L2 devices by default), both already
# present via programs.noctalia.recommendedServices — no `video` group
# membership required. It claims no MIME types, so there is no default to set.
#
# Self-gates on osConfig.features.desktop, same convention as home/loupe.nix.
#
# Verified live on theseus 2026-12-08: Snapshot shows the webcam.
{
  pkgs,
  lib,
  osConfig,
  ...
}:
lib.mkIf osConfig.features.desktop {
  home.packages = [ pkgs.snapshot ];
}
