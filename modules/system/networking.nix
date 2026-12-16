{ ... }:
{
  networking.networkmanager.enable = true;
  networking.firewall.enable = true;

  # systemd-resolved, so each link carries its own DNS instead of one
  # /etc/resolv.conf that whoever wrote last owns. Without it, Tailscale
  # took over resolv.conf and forwarded every query from tailscaled itself,
  # whose fwmark routes around any other tunnel: on theseus the local
  # network saw every name looked up through the home WireGuard. With it,
  # Tailscale only answers for its own domain on tailscale0, and a VPN's
  # negative dns-priority makes its resolver the only one while it is up
  # (docs/decisions.md, "Two VPNs on theseus"). This is the setup
  # Tailscale's Linux DNS guide recommends; on a host without Tailscale it
  # changes nothing but where resolv.conf points.
  #
  # NetworkManager would detect resolved's stub symlink by itself; `dns`
  # says so explicitly. mDNS stays with Avahi where a host runs it (theseus,
  # the desktop, inotmac), which already holds port 5353; LLMNR is off,
  # since it broadcasts lookups to the local network.
  services.resolved = {
    enable = true;
    settings.Resolve = {
      MulticastDNS = false;
      LLMNR = false;
    };
  };
  networking.networkmanager.dns = "systemd-resolved";
}
