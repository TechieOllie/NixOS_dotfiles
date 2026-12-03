{
  config,
  lib,
  pkgs,
  x-plymouth,
  ...
}:
let
  # X-Plymouth, whose list of starting units is why it was picked. Only the
  # package: upstream's module forces the splash on (the VM opts out) and also
  # drives the screen backlight.
  theme = import "${x-plymouth}/x-plymouth.nix" {
    inherit pkgs;
    variant = "classic";
    inherit (config.boot.plymouth) logoWidth;
  };
in
{
  # Declared here rather than in a host's variables.nix: it has a default, and
  # only a host whose screen isn't 1080p needs to set it.
  options.boot.plymouth.logoWidth = lib.mkOption {
    type = lib.types.ints.positive;
    default = 614;
    description = "Width in pixels of the boot splash logo; about a third of the screen's width looks right (614 at 1080p). Halve it on a HiDPI screen, where Plymouth draws at 2x.";
  };

  config = {
    # mkDefault so the VM can opt out in its own default.nix.
    boot.plymouth = {
      enable = lib.mkDefault true;
      theme = "x-plymouth";
      themePackages = [ theme ];
    };

    # Guarded, so a host without the splash keeps its readable boot log.
    boot.kernelParams = lib.mkIf config.boot.plymouth.enable [
      "quiet"

      # Plymouth normally reads keyboards itself, with the XKBLAYOUT from
      # /etc/vconsole.conf. NixOS only writes KEYMAP there, so Plymouth asks
      # xkbcommon for its default, US. On theseus that would reject a correct
      # LUKS passphrase typed on AZERTY. This makes it read the console, which
      # has the right keymap (console.earlySetup).
      "plymouth.use-legacy-input"
    ];

    # Errors still reach the console (upstream's README uses 0, which would
    # hide even a kernel panic).
    boot.consoleLogLevel = lib.mkIf config.boot.plymouth.enable 3;
  };
}
