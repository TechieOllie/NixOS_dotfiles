{
  config,
  lib,
  pkgs,
  vars,
  nixos-hardware,
  ...
}:
{
  imports = [
    ./features.nix
    ./disko.nix
    ./hardware-configuration.nix
    ./secrets.nix
    ../../profiles/base.nix
    ../../profiles/gaming.nix
    ../../modules/services/snapper.nix
    ../../modules/services/backup.nix
    ../../modules/services/docker.nix
    ../../modules/services/libvirt.nix
    ../../modules/services/tailscale.nix
    ../../modules/services/printing.nix
    ../../modules/services/kdeconnect.nix
    ../../modules/hardware/debug-probes.nix

    # The desktop stack, on Umbriel: the desktop's six modules with
    # umbriel.nix in place of niri.nix. features.desktop and .umbriel in
    # ./features.nix are the matching flags; one edit.
    ../../modules/desktop/session.nix
    ../../modules/desktop/umbriel.nix
    ../../modules/desktop/greetd.nix
    ../../modules/desktop/noctalia.nix
    ../../modules/desktop/theming.nix
    ../../modules/desktop/luciole.nix

    # Framework 13 Pro, Intel Core Ultra 5 325 (Series 3). Turns on fprintd
    # — which reaches sudo, polkit and Noctalia's lock screen, and is kept
    # off the greeter by modules/desktop/greetd.nix — plus fwupd (already in
    # base), the Framework EC module and framework-tool, iio sensors for
    # automatic brightness, and laptop power defaults. Its TLP default stands
    # down by itself, because Noctalia's recommendedServices already enables
    # power-profiles-daemon.
    nixos-hardware.nixosModules.framework-intel-core-ultra-series3
  ];

  networking.hostName = vars.system.hostName;
  time.timeZone = vars.system.timeZone;
  console.keyMap = vars.system.keyMap;

  # Language from `locale`, the regional categories from `regionalLocale`:
  # French currency, paper size, units, addresses and phone numbers.
  # Everything else stays on the default, deliberately including two
  # regional ones:
  #   - LC_NUMERIC, because fr_FR's decimal comma (1,5) breaks scripts and
  #     CLI tools that parse or print decimals, for no visible gain.
  #   - LC_TIME, so dates and weekdays read in English. en_GB already has
  #     day/month order, a 24-hour clock and a Monday week start; the only
  #     loss is %x's two-digit year (20/10/26), and Noctalia's date_format
  #     spells %Y out anyway.
  # Both locales are generated without further wiring:
  # i18n.supportedLocales defaults to defaultLocale plus every
  # extraLocaleSettings value. Reaches a session through /etc/locale.conf,
  # so it needs a fresh login, not just a switch.
  i18n = {
    defaultLocale = vars.system.locale;
    extraLocaleSettings = lib.genAttrs [
      "LC_ADDRESS"
      "LC_IDENTIFICATION"
      "LC_MEASUREMENT"
      "LC_MONETARY"
      "LC_NAME"
      "LC_PAPER"
      "LC_TELEPHONE"
    ] (_: vars.system.regionalLocale);
  };

  # The newest kernel rather than nixpkgs' default LTS, which Framework's
  # own NixOS guide for this board rules out ("NOT LTS kernel"): Series 3
  # is new enough that its support is still landing upstream release by
  # release. nixos-hardware only bumps the kernel when
  # the default is older than 6.17, which the 6.18 LTS already isn't.
  # Host-level, like the desktop's CachyOS kernel: a statement about this
  # machine's hardware, not about the gaming role it shares.
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # The xe GPU driver, not i915. nixos-hardware's Series 3 module reaches the
  # *generic* Intel GPU profile (common/gpu/intel), which defaults to i915 —
  # loading it in the initrd for early KMS — and installs both VA-API
  # drivers because it doesn't know the generation. Panther Lake's Xe3
  # graphics belong to xe, which is what nixos-hardware's own Lunar Lake
  # profile already selects for the same reason (these two settings, word
  # for word); Series 3 simply never got a profile of its own. Without this
  # the initrd's early-KMS driver binds nothing on this GPU, so the boot
  # screen (and the LUKS passphrase fallback) would most likely be left on
  # the firmware framebuffer. intel-media-driver alone: the legacy
  # intel-vaapi-driver only covers much older generations, so it adds a
  # VA-API driver to probe and nothing it can drive.
  hardware.intelgpu = {
    driver = "xe";
    vaapiDriver = "intel-media-driver";
  };

  # Boot splash logo: drawn at 920 of the panel's 2880 pixels, since Plymouth
  # doubles everything on a screen this dense. That softens it slightly, but
  # keeps the password prompt and startup list readable.
  boot.plymouth.logoWidth = 460;

  # Panel self-refresh off. With PSR2 (the driver's default for this panel)
  # some logins showed a few seconds of "loose cable" artifacting at the
  # switch into the HDR format; with PSR off, HDR logins were clean, and
  # PSR1 only traded that for 5-10 s of black screen after login (all
  # tested 2026-10-25 through debugfs). Costs some idle battery.
  # boot.kernelParams = [ "xe.enable_psr=0" ];

  # Closing the lid on battery suspends, and hibernates after two hours of
  # that, so a bag-bound laptop doesn't come back flat. Hibernation was
  # already provisioned for: ./disko.nix sizes swap to RAM inside the LUKS
  # container, and resume goes through the same TPM unlock as a cold boot.
  # On external power plain suspend is enough; docked (lid shut, external
  # monitor) stays logind's default of ignore. Noctalia locks before any of
  # these, since its lockscreen hooks logind's PrepareForSleep. The power
  # key does the same as a lid close on battery, on any power source,
  # instead of logind's default of powering off.
  services.logind.settings.Login = {
    HandleLidSwitch = "suspend-then-hibernate";
    HandleLidSwitchExternalPower = "suspend";
    HandlePowerKey = "suspend-then-hibernate";
  };
  # On AC, suspend-then-hibernate stays a plain suspend, and the 2 h only
  # starts counting once unplugged. That is what makes it safe for Noctalia's
  # idle suspend and session-menu Suspend to use it too (home/noctalia.nix),
  # whichever power source they fire on.
  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = "2h";
    HibernateOnACPower = false;
  };

  # At the critical battery level, hibernate rather than NixOS's default of
  # HybridSleep. A hybrid sleep stays in
  # suspend, and the EC's battery events wake it as the charge runs out: it
  # then resumes from RAM, discards the image, and dies with the session open
  # (2026-12-24: hybrid-sleep at 2%, woke unprompted 2.5 min later, power lost
  # a minute after). A hibernated machine is off, so nothing can wake it and
  # the image survives until it is plugged in.
  #
  # It acts at 5% rather than UPower's 2%, which is about two minutes at a
  # gaming load against a ~25 s image write. UPower ignores the configured
  # levels unless low > critical > action, so the critical warning moves up
  # to 10% with it.
  services.upower = {
    criticalPowerAction = "Hibernate";
    percentageCritical = 10;
    percentageAction = 5;
  };

  # Without this, the 2 h hibernate only happens by luck. When the suspend
  # wakes, systemd-sleep checks its timerfd at once, with no grace period, and
  # hibernates only if the timer has already fired. But the RTC wake alarm
  # has whole-second resolution, so this machine wakes up to a second early
  # and the timer hasn't fired yet. systemd then treats it as a manual wakeup
  # and returns, logind sees the lid still shut and suspends again, and the
  # cycle repeats every two hours until the battery is flat (the night of
  # 2026-12-03: seven wakes at 7199.7-7199.99 s, no hibernate; the one run
  # that did hibernate had slept 7200.04 s). `post` hooks run synchronously
  # before that check, so waiting out the RTC's resolution here lets the
  # timer fire first. The cost is two extra seconds before an opened lid
  # thaws, and only on battery. Upstream: systemd#38193, and PR #44650
  # (unmerged as of 2026-12-04), whose author measured 1 s of grace missing
  # 1 wake in 8 and 2 s hibernating 12 of 12; drop this hook once that lands.
  environment.etc."systemd/system-sleep/s2h-timer-grace".source =
    pkgs.writeShellScript "s2h-timer-grace" ''
      if [ "$1" = post ] && [ "$2" = suspend-then-hibernate ] \
        && [ "$SYSTEMD_SLEEP_ACTION" = suspend ]; then
        ${pkgs.coreutils}/bin/sleep 2
      fi
    '';

  # The French keymap in the initrd too, not only from stage 2 on. That
  # passphrase prompt is typed on this AZERTY keyboard, and without early
  # setup the initrd has no vconsole.conf and reads keys as US: a correct
  # passphrase is then simply rejected. The only host that needs this,
  # since it is the only one that asks for anything before stage 2.
  console.earlySetup = true;

  # eduroam at ESEO, declared rather than left to the school's eduroam CAT
  # installer, which only writes a wpa_supplicant file this NetworkManager
  # host never reads (and needs dbus-python to do anything better). The
  # settings are the CAT profile's: PEAP/MSCHAPv2, pinned to the school's
  # CA and RADIUS server name so the password is only ever sent to it.
  # Host-level, like inotmac's home network: it describes where this one
  # laptop goes. The login and password come from sops (./secrets.nix),
  # substituted by name when NetworkManager writes the profile — as are the
  # VPNs' below, from their own file.
  networking.networkmanager.ensureProfiles.environmentFiles = [
    config.sops.secrets.eduroam-env.path
    config.sops.secrets.vpn-env.path
  ];
  networking.networkmanager.ensureProfiles.profiles.eduroam = {
    connection = {
      id = "eduroam";
      type = "wifi";
      autoconnect = true;
    };
    wifi = {
      ssid = "eduroam";
      mode = "infrastructure";
    };
    wifi-security.key-mgmt = "wpa-eap";
    "802-1x" = {
      eap = "peap";
      phase2-auth = "mschapv2";
      identity = "$EDUROAM_IDENTITY";
      anonymous-identity = "$EDUROAM_IDENTITY";
      password = "$EDUROAM_PASSWORD";
      ca-cert = "${./eduroam-ca.pem}";
      altsubject-matches = "DNS:eduroam.eseo.fr";
    };
    ipv4.method = "auto";
    ipv6.method = "auto";
  };

  # Two VPNs, declared beside eduroam for the same reason: they describe
  # where this laptop goes. Both are plain NetworkManager connections,
  # toggled by hand from Noctalia's network panel (the Wi-Fi widget), and
  # neither autoconnects. Being declared, they live in /run (root-only,
  # rewritten at every boot), so they can't be edited or deleted from any
  # UI: change them here.
  #
  # Every key, the home address and the school login come from sops
  # (./secrets.nix, `vpn-env` and `eseo-vpn-key`); the certificates in this
  # directory are public.

  # The club's network (ESEOLAB), through its UniFi router's WireGuard
  # server — NetworkManager's native WireGuard, no plugin needed. The
  # settings are the UniFi-generated client file's: a full tunnel (every
  # IPv4 and IPv6 route) with the router as resolver. The negative DNS
  # priority makes systemd-resolved (modules/system/networking.nix) use the
  # tunnel's resolver alone while it is up, so names don't leak to the
  # local network's DNS, and the club LAN's own names resolve.
  networking.networkmanager.ensureProfiles.profiles.eseolab-vpn = {
    connection = {
      id = "ESEOLAB VPN";
      type = "wireguard";
      interface-name = "wg-eseolab";
      autoconnect = false;
    };
    wireguard.private-key = "$WG_ESEOLAB_PRIVATE_KEY";
    # The club router's public key, so public; the section name is the peer.
    "wireguard-peer.kx7urNI0j9YTas2347F1qvgbjZzipCkYR30VMKrowgE=" = {
      endpoint = "$WG_ESEOLAB_ENDPOINT";
      allowed-ips = "0.0.0.0/0;::/0;";
    };
    ipv4 = {
      method = "manual";
      address1 = "192.168.4.2/32";
      dns = "192.168.4.1;";
      dns-priority = -50;
    };
    ipv6 = {
      method = "manual";
      address1 = "fdd9:e72d:f668:3d51::2/128";
      dns = "fdd9:e72d:f668:3d51::1;";
      dns-priority = -50;
      # A WireGuard interface has no MAC, so NetworkManager's default
      # EUI-64 link-local address can't be derived and it logs
      # `linklocal6: failed to get interface identifier` every 10 s.
      addr-gen-mode = "stable-privacy";
    };
  };

  # ESEO's VPN: a Stormshield SSL VPN, which is OpenVPN underneath, and
  # needs NetworkManager's OpenVPN plugin. Translated from the school's
  # openvpn_client.ovpn. The CA and client certificate are the appliance's
  # defaults, shared by every student (CN=openvpnclient) — what identifies
  # you is the login, sent as auth-user-pass. The client key is still a
  # private key, so it is in sops rather than here; openvpn reads it as root
  # before dropping privileges. `auth-retry interact` and `hand-window` from
  # the .ovpn have no NetworkManager equivalent and are left out.
  networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];
  networking.networkmanager.ensureProfiles.profiles.eseo-vpn = {
    connection = {
      id = "ESEO";
      type = "vpn";
      autoconnect = false;
    };
    vpn = {
      service-type = "org.freedesktop.NetworkManager.openvpn";
      connection-type = "password-tls";
      remote = "77.158.156.138";
      port = "443";
      proto-tcp = "yes";
      dev-type = "tun";
      ca = "${./eseo-vpn-ca.pem}";
      cert = "${./eseo-vpn-cert.pem}";
      key = config.sops.secrets.eseo-vpn-key.path;
      # The key is unencrypted: never ask for its passphrase.
      cert-pass-flags = "4";
      # Every student holds a client certificate from this same CA, so a
      # CA check alone would accept any of them posing as the server — and
      # take the login. This also requires the server-auth key usage.
      remote-cert-tls = "server";
      cipher = "AES-256-CBC";
      data-ciphers = "AES-256-CBC";
      tls-cipher = "TLS-ECDHE-RSA-WITH-AES-128-CBC-SHA256";
      auth = "SHA256";
      compress = "lz4";
      reneg-seconds = "0";
      username = "$ESEO_VPN_USERNAME";
      # 0: the password is stored in the profile rather than asked of a
      # secret agent, so the tunnel comes up from one click with nothing
      # to type.
      password-flags = "0";
    };
    vpn-secrets.password = "$ESEO_VPN_PASSWORD";
    ipv4.method = "auto";
    ipv6.method = "auto";
  };

  # The latest released stable at first install (2026-10-19; 26.11 is not
  # out yet). Leave it untouched — it only marks the compatibility baseline
  # from first install, same rule as the-entertaining-nios-vm.
  system.stateVersion = "26.05";
}
