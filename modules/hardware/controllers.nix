# Xbox controller support. Wired pads need nothing here: the kernel's own
# xpad driver handles them. xone was dropped on 2026-12-24 — it only adds the
# Xbox Wireless Adapter dongle and headset audio, neither of which is used,
# and as an out-of-tree module it broke on Linux 7.4. Enabling it again would
# also blacklist xpad.
{ config, lib, ... }:
lib.mkIf config.features.gaming {
  # Bluetooth-connected controllers (Xbox One S and later). Out-of-tree, so
  # it builds against the running kernel and can break on a kernel bump.
  hardware.xpadneo.enable = true;
}
