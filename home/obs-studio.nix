# OBS Studio, for recording or streaming. Screen capture goes through the
# PipeWire portal the compositor already provides, so it needs no plugin;
# game-only capture (obs-vkcapture) is left out until there is a reason for it.
#
# On features.gaming: the gaming hosts are the only ones that record.
{ lib, osConfig, ... }:
lib.mkIf osConfig.features.gaming {
  programs.obs-studio.enable = true;
}
