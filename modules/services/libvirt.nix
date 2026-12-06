# Desktop VMs: libvirt/QEMU/KVM with virt-manager as the front end, for
# trying distros and building Linux From Scratch.
{
  config,
  lib,
  vars,
  ...
}:
lib.mkIf config.features.virtualisation {
  virtualisation.libvirtd = {
    enable = true;
    # No guest autostarts or keeps running across a host shutdown: these are
    # throwaway machines, and suspending them to disk at every poweroff
    # would write their whole RAM to /var/lib/libvirt for nothing.
    onBoot = "ignore";
    onShutdown = "shutdown";
    # Some distros' installers (and Windows, should one ever be tried)
    # want a TPM; swtpm emulates one per guest.
    qemu.swtpm.enable = true;
  };

  # The GUI, plus the polkit/dconf wiring it needs to reach qemu:///system.
  programs.virt-manager.enable = true;

  # Pass a USB stick or other device through to a guest from virt-manager
  # without root (the setuid spice-client-glib-usb-acl-helper).
  virtualisation.spiceUSBRedirection.enable = true;

  # libvirt's NAT network ("default", virbr0) hands out leases with its own
  # dnsmasq. NixOS's firewall drops a guest's DHCP and DNS on that bridge
  # unless it is trusted, which shows up as a guest with no network.
  networking.firewall.trustedInterfaces = [ "virbr0" ];

  # Root-equivalent, like the docker group: it grants full control of
  # qemu:///system, whose guests can be given any host disk. Same accepted
  # trade — the only member already has sudo.
  users.users.${vars.user.name}.extraGroups = [ "libvirtd" ];
}
