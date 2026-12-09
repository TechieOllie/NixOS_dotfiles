# Icon theme (Colloid-Dark) and GTK3 shape theme (adw-gtk3) — self-gates on
# osConfig.features.desktop, same convention as home/niri.nix/home/cursor.nix.
#
# GTK4 has no theme set here on purpose: GTK4 apps already render rounded,
# libadwaita-style widgets by default, and home-manager's own gtk4 module
# notes that setting gtk.gtk4.theme is an unofficial "@import" workaround
# being deprecated per stateVersion — nothing to gain by using it. Noctalia's
# existing gtk3/gtk4 builtin_ids color templates (home/noctalia.nix) are
# untouched and layer their palette on top of adw-gtk3/libadwaita exactly as
# they already do today.
{
  pkgs,
  lib,
  osConfig,
  ...
}:
lib.mkIf osConfig.features.desktop {
  gtk = {
    enable = true;

    # The shared UI font. modules/system/fonts.nix's fontconfig sansSerif
    # default would already resolve GTK's own "Sans 10" default to this
    # family, so this is belt-and-braces on the *family* — but not on the
    # size: GTK's default is 10, and 11 is what actually matches the visual
    # weight of Noctalia's bar next to a Nautilus window. Set here rather than
    # in fonts.nix because it's a Home Manager toolkit setting with no
    # system-level equivalent, and because the greeter (which fonts.nix does
    # have to cover) has no GTK surface of its own.
    #
    # Qt deliberately has no counterpart in home/qt.nix — see the note in
    # modules/system/fonts.nix on qt5ct/qt6ct storing fonts as a serialized
    # QFont blob that can't be written as INI.
    font = {
      package = pkgs.adwaita-fonts;
      name = "Adwaita Sans";
      size = 11;
    };

    # Colloid, not Papirus (2026-12-09): its folder SVGs draw their body with
    # KDE's `ColorScheme-Highlight` class and its index.theme says
    # FollowsColorScheme=true, so Luciole repaints every folder with the
    # exact primary color from Noctalia's luciole/colors.toml, live on each
    # wallpaper change. Papirus' folders are fixed hex fills: Noctalia's
    # "papirus-icons" template could only swap them to the nearest of
    # papirus-folders' presets ("carmine" against a salmon accent), and it
    # needed a writable seeded copy of the theme in ~/.local/share/icons to
    # do even that — both gone with it. Other GTK/Qt apps show Colloid's own
    # default folder color; only Luciole recolors.
    iconTheme = {
      package = pkgs.colloid-icon-theme;
      name = "Colloid-Dark"; # confirmed in the package's share/icons
    };

    gtk3.theme = {
      package = pkgs.adw-gtk3;
      name = "adw-gtk3-dark"; # confirmed real folder name via a live build
    };
  };
}
