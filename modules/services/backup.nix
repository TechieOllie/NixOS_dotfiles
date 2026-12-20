# Off-machine backup of the operator's home to the NAS, with restic.
#
# Snapper's snapshots live on the disk they protect; this is the copy that
# survives the disk. The NAS runs restic's rest-server with one private
# repo per host, not append-only: each host forgets and prunes its own
# snapshots after backing up. A host that deletes its backups (say, a
# compromised laptop) can be undone on the NAS, from its ZFS snapshots of
# the repos or from its off-site copy (DockerComposeFiles, MIGRATION 7.5).
#
# The repository URL and the encryption password come from the host's
# sops file (hosts/<name>/secrets.nix declares them): the URL carries the
# rest-server login, and this repo is public.
{
  config,
  lib,
  pkgs,
  vars,
  ...
}:
let
  home = "/home/${vars.user.name}";
  unit = "restic-backups-nas";
in
lib.mkIf config.features.backup {
  assertions = [
    {
      assertion = config.sops.secrets ? restic-repository && config.sops.secrets ? restic-password;
      message = "features.backup needs the restic-repository and restic-password sops secrets in the host's secrets.nix.";
    }
  ];

  services.restic.backups.nas = {
    repositoryFile = config.sops.secrets.restic-repository.path;
    passwordFile = config.sops.secrets.restic-password.path;
    # First run on a new host creates its repo; afterwards a no-op check.
    initialize = true;

    paths = [ home ];
    exclude = [
      # Separate subvolumes holding games (see the hosts' disko.nix):
      # re-downloadable, and large.
      "${home}/.local/share/Steam"
      "${home}/Games"
      "${home}/.cache"
      "${home}/.local/share/Trash"
      # Re-downloadable, by the operator's choice.
      "${home}/Downloads"
      # gvfs's FUSE mount, when one lands here: Home Manager's boot-time
      # dconf load runs on a throwaway bus with no XDG_RUNTIME_DIR, so
      # gvfsd-fuse falls back to ~/.gvfs and outlives it. Root can't even
      # lstat a FUSE mount without allow_other, so restic exits 3 and the
      # run counts as failed (2026-12-06).
      "${home}/.gvfs"
    ];
    # Also skips any directory that marks itself as a cache (CACHEDIR.TAG):
    # build trees, browser and toolchain caches outside ~/.cache.
    extraBackupArgs = [ "--exclude-caches" ];

    # Daily, caught up after sleep or power-off (Persistent), spread over
    # an hour so it doesn't land on the exact moment of every wake-up.
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
    # After each backup: forget beyond these, then prune the unused data.
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 12"
    ];

    # Idle sleep waits for the upload to finish. Closing the lid still
    # suspends: logind ignores inhibitors for the lid switch by default.
    inhibitsSleep = true;
  };

  # Retry a failed run instead of losing the day. The Persistent timer
  # fires the instant the laptop wakes, often before logind has finished
  # the suspend, and systemd-inhibit then refuses ("The operation inhibition
  # has been requested for is already running"): 7 runs lost that way in
  # December 2026. A retry also rides out a NAS or tailnet that isn't up
  # yet after resume. Four tries in all, then the unit fails for real and
  # onFailure fires (auto-restart doesn't count as failed).
  systemd.services.${unit} = {
    onFailure = [ "${unit}-failed.service" ];
    # Most of the race above is avoided by waiting for the sleep job itself
    # to finish; logind clears its in-progress state a few ms after that,
    # which is what the retry is for.
    after = [
      "systemd-suspend.service"
      "systemd-hibernate.service"
      "systemd-hybrid-sleep.service"
      "systemd-suspend-then-hibernate.service"
    ];
    serviceConfig = {
      Restart = "on-failure";
      RestartSec = "5min";
      # Exit 3 is restic's "snapshot saved, some files unreadable": a retry
      # would read the same files and upload another incomplete snapshot.
      # Fail at once and notify instead.
      RestartPreventExitStatus = 3;
    };
    startLimitIntervalSec = 3600;
    startLimitBurst = 4;
  };

  # A failed run is otherwise silent: say so on the desktop, through the
  # same systembus-notify channel smartd uses (modules/system/disk-health.nix).
  services.systembus-notify.enable = true;
  systemd.services."${unit}-failed" = {
    description = "Notify that the restic backup to the NAS failed";
    serviceConfig.Type = "oneshot";
    script = ''
      ${pkgs.dbus}/bin/dbus-send --system / net.nuetzlich.SystemNotifications.Notify \
        'string:Backup to the NAS failed' \
        'string:See: journalctl -u ${unit}'
    '';
  };
}
