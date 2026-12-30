# MyWhoosh — indoor cycling on a Bluetooth home trainer (a Van Rysel D100).
# It has no Linux version; Dj0ulo/mywhoosh-linux runs the Windows one under
# Wine in a container and forwards its Bluetooth calls to the host's BlueZ, so
# the trainer pairs from the game's own device screen.
#
# Only the launcher is packaged here. It pins its image by release tag, and
# docker pulls that when it is missing. The game, the Wine prefix and the login
# live in the docker volume `mywhoosh-standard`: `docker volume rm` it to
# start over.
#
# To update: bump `version` and `hash` (the release's `mywhoosh` asset), then
# `docker rmi` the old image. The game itself updates at every launch.
{
  config,
  pkgs,
  lib,
  osConfig,
  ...
}:
let
  version = "0.4.0";
  launcher = pkgs.fetchurl {
    url = "https://github.com/Dj0ulo/mywhoosh-linux/releases/download/v${version}/mywhoosh";
    hash = "sha256-1kLd3Cl3naJgcPHJXaJobNYO5ufpMmA5aXQ4NWPx2/4=";
  };

  cursor = config.home.pointerCursor;
  containerArgs = [
    # The image's Mesa (25.0, Debian 13) knows theseus's Panther Lake GPU but
    # refuses it without this, and the game then renders on the CPU. Mesa 25.2
    # drops the requirement; ignored on any other GPU.
    "-e INTEL_FORCE_PROBE=b090"
    # The image only ships Adwaita, so the desktop's cursor theme is mounted in.
    "-v ${cursor.package}/share/icons/${cursor.name}:/usr/share/icons/${cursor.name}:ro"
    "-e XCURSOR_THEME=${cursor.name}"
    "-e XCURSOR_SIZE=${toString cursor.size}"
  ];

  mywhoosh = pkgs.writeShellScriptBin "mywhoosh" ''
    # The launcher would replace its own file, which the store doesn't allow.
    export MYWHOOSH_SELF_UPDATE=0
    export MYWHOOSH_CONTAINER_TOOL=docker
    export MYWHOOSH_CONTAINER_ARGS="${lib.concatStringsSep " " containerArgs}"
    exec ${lib.getExe pkgs.bash} ${launcher} "$@"
  '';
in
lib.mkIf osConfig.features.cycling {
  assertions = [
    {
      assertion = osConfig.features.docker && osConfig.features.desktop;
      message = "features.cycling needs features.docker (MyWhoosh runs in a container) and features.desktop.";
    }
  ];

  home.packages = [ mywhoosh ];

  xdg.desktopEntries.mywhoosh = {
    name = "MyWhoosh";
    genericName = "Indoor cycling";
    exec = "mywhoosh";
    # The game's own logo, copied out of its Assets/ directory.
    icon = "${../assets/mywhoosh.png}";
    categories = [
      "Game"
      "Sports"
    ];
    settings.StartupWMClass = "mywhoosh-win64-shipping.exe";
  };
}
