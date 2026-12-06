# Keeps Home Manager's dconf step from leaving a gvfs FUSE mount in ~.
#
# At boot, home-manager-<user>.service activates before any user session,
# so HM's dconfSettings step runs `dconf load` on a throwaway
# dbus-run-session bus. The unit's login shell inherits NixOS's
# GIO_EXTRA_MODULES, so GIO loads gvfs's module, which activates gvfsd on
# that bus. gvfsd starts gvfsd-fuse, and with no XDG_RUNTIME_DIR that
# falls back to ~/.gvfs and outlives the bus. Root can't lstat that mount,
# which failed the restic backup (modules/services/backup.nix, 2026-12-06).
#
# dconf load needs no remote filesystems, so GIO's local-only VFS is
# enough. The export is scoped to that one step and cleared right after.
{ lib, ... }:
{
  home.activation = {
    dconfLocalVfs = lib.hm.dag.entryBetween [ "dconfSettings" ] [ "installPackages" ] ''
      export GIO_USE_VFS=local
    '';
    dconfLocalVfsEnd = lib.hm.dag.entryAfter [ "dconfSettings" ] ''
      unset GIO_USE_VFS
    '';
  };
}
