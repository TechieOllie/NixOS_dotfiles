# Found live while investigating why Nautilus wasn't showing distinct
# icons for Documents/Downloads/Pictures/etc.: nothing in this repo had
# ever configured XDG user directories at all — confirmed on the VM,
# `~/.config/user-dirs.dirs` didn't exist, and `xdg-user-dirs-update` (the
# tool that normally creates it) wasn't even installed. Without it, GLib/
# Nautilus has no way to recognize those folders as special at all (this is
# unrelated to icon theming — it's what makes Nautilus request the
# "folder-download"/"folder-pictures"/etc. icon names in the first place
# instead of the generic "inode-directory" one every other folder gets).
# The directories already existed on disk (created ad hoc, not via this
# mechanism), which is why they showed up as plain folders rather than
# missing entirely.
#
# `projects` is home-manager's own non-standard addition (not a real
# freedesktop XDG user directory), so GTK gives it no special icon — but it
# is enabled anyway, purely so `createDirectories` guarantees ~/Projects
# exists on a fresh host. The bookmarks below pin it in the sidebar, and a
# bookmark pointing at a missing directory is a dead entry.
#
# Self-gates on osConfig.features.desktop, same convention as home/gtk.nix
# — XDG user dirs only matter for GUI apps (file managers, browsers' save
# dialogs, ...), all niri-gated in this repo today.
{
  config,
  lib,
  osConfig,
  ...
}:
lib.mkIf osConfig.features.desktop {
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
    projects = "${config.home.homeDirectory}/Projects";

    # Dropped 2026-12-09 at the operator's request: Luciole lists every XDG
    # user folder in its sidebar, and these two had no use here. Public is
    # only GNOME's file-sharing drop folder (no such service runs); Templates
    # only feeds a file manager's "New Document" menu, which keeps its empty
    # file without it. Desktop stays on purpose: with it unset, the
    # shortcuts Steam, Wine/Proton installers and the like drop on "the
    # desktop" would land in ~ itself. Unsetting only stops declaring and
    # creating them — an existing empty folder is left for removal by hand.
    publicShare = null;
    templates = null;
  };

  # GTK's shared sidebar bookmarks, read by Nautilus (the VM), Luciole (the
  # Umbriel hosts, which shows this file but won't edit a symlinked one) and
  # every GTK file dialog. Moved here from home/nautilus.nix when Luciole
  # replaced it, since neither file manager owns it. Confirmed live (on the
  # operator's real, currently-used Nautilus 50.2.2) that this legacy gtk-3.0
  # path is still exactly what present-day GTK4 Nautilus reads for this — one
  # "file://<path> <Label>" per line. Deliberately close to the standard
  # XDG set (matching the user dirs above, "the usual folders" per the
  # operator's own request) plus ~/Projects, not the operator's own real
  # bookmarks file's extra personal entries (custom Documents subfolders)
  # — those are workflow-specific to that machine, not a repo-wide default.
  # Home is deliberately absent: Nautilus already shows it unconditionally
  # in the sidebar's top section, so a bookmark for it only duplicates the
  # entry (there is no way to reorder around that built-in one).
  xdg.configFile."gtk-3.0/bookmarks".text = ''
    file://${config.home.homeDirectory}/Documents Documents
    file://${config.home.homeDirectory}/Downloads Downloads
    file://${config.home.homeDirectory}/Music Music
    file://${config.home.homeDirectory}/Pictures Pictures
    file://${config.home.homeDirectory}/Projects Projects
    file://${config.home.homeDirectory}/Videos Videos
  '';
}
