{
  config,
  pkgs,
  vars,
  ...
}:
let
  # What the Pi's key is pinned to, in place of a bare `systemctl poweroff`.
  #
  # The point of the grace period is that "Alexa, turn off Desktop" is said by
  # someone in another room, who cannot see whether anyone is sitting at the
  # machine. Ten seconds is enough to notice the warning and cancel it —
  # `pkill -f alexa-poweroff` — and short enough that nobody stands there
  # wondering whether Alexa heard.
  #
  # Two channels, because there are two kinds of user to warn: `wall` reaches
  # TTYs and SSH sessions, notify-send reaches the graphical session, which is
  # the one that actually matters here — a desktop user sees nothing of a wall
  # banner. The bus address is spelled out rather than inherited: this runs
  # from an sshd session, which knows nothing of the graphical session's bus.
  # Both are best-effort; a missing notification daemon must not cost us the
  # shutdown, hence `|| true` on each.
  alexa-poweroff = pkgs.writeShellScript "alexa-poweroff" ''
    grace=10
    msg="Powering off in $grace seconds (asked for via Alexa). Cancel with: pkill -f alexa-poweroff"

    ${pkgs.util-linux}/bin/wall "$msg" || true
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(${pkgs.coreutils}/bin/id -u)/bus" \
      ${pkgs.libnotify}/bin/notify-send -u critical "Shutting down" "$msg" || true

    sleep "$grace"
    exec ${pkgs.systemd}/bin/systemctl poweroff -i --no-block
  '';

  # The forced command: fork that script off and return immediately. fauxmo
  # gives the command 15 seconds and Alexa is waiting on the answer, so the
  # connection has to close with status 0 now, not in half a minute. setsid
  # and nohup put the sleep in a session of its own, where the SIGHUP from
  # the closing SSH session cannot reach it.
  alexa-poweroff-cmd = "${pkgs.util-linux}/bin/setsid ${pkgs.coreutils}/bin/nohup ${alexa-poweroff} >/dev/null 2>&1 &";
in
{
  imports = [
    ./features.nix
    ./disko.nix
    ./hardware-configuration.nix
    ./secrets.nix
    ../../profiles/base.nix
    ../../profiles/gaming.nix
    ../../modules/services/snapper.nix
    ../../modules/services/docker.nix
    ../../modules/services/libvirt.nix
    ../../modules/services/tailscale.nix
    ../../modules/services/printing.nix
    ../../modules/services/moonshine.nix
    ../../modules/services/kdeconnect.nix
    ../../modules/programs/star-citizen.nix

    # The desktop stack, on Umbriel like theseus (niri until 2026-10-20):
    # the VM's six modules with umbriel.nix in place of niri.nix. This is
    # the machine's daily driver session, not a headless box.
    # features.desktop and .umbriel in ./features.nix are the matching
    # flags; one edit.
    ../../modules/desktop/session.nix
    ../../modules/desktop/umbriel.nix
    ../../modules/desktop/greetd.nix
    ../../modules/desktop/noctalia.nix
    ../../modules/desktop/theming.nix
    ../../modules/desktop/luciole.nix
  ];

  # Pin the login greeter to the primary monitor. amdgpu exposes a
  # `Writeback-1` DRM connector alongside the two real ones (DP-1, HDMI-A-1),
  # and noctalia-greeter's default behaviour — mirror onto every output —
  # counts it as a third display, builds a surface on it that can never be
  # presented, and dies with an xdg_surface protocol error before it draws
  # anything. The result is a black screen with a live cursor. Naming one
  # connector skips the multi-output path entirely.
  #
  # Host-level, not in modules/desktop/greetd.nix: a connector name describes
  # this machine's cabling, and the VM (which shares that module) has neither
  # a DP-1 nor a writeback connector.
  services.displayManager.noctalia-greeter.settings.output.name = "DP-1";

  networking.hostName = vars.system.hostName;
  time.timeZone = vars.system.timeZone;
  console.keyMap = vars.system.keyMap;

  # CachyOS's gaming kernel. Host-level rather than a module, on the same
  # reasoning as the VM's spice-vdagentd: this is a choice about *this*
  # machine (the one that runs games), not a capability another host would
  # opt into — and profiles/gaming.nix deliberately doesn't impose a
  # kernel on every future gaming host. The attribute comes from the
  # chaotic-nyx overlay, which modules/programs/steam.nix brings in via
  # profiles/gaming.nix; the same flake's binary cache is what keeps this
  # from being a from-source kernel build.
  #
  # TEMPORARY (2026-10-25), remove once NixOS/nixpkgs#575192 is closed:
  # since nixpkgs 6bd7526744 the module aggregator `cat`s a `.ko.cer` for
  # every external module and fails the build when one is missing. These
  # two, built against this kernel, ship none (xpad-noone comes in through
  # controllers.nix's hardware.xone). An empty certificate adds nothing to
  # the merged modules.cer, and the modules load exactly as before.
  boot.kernelPackages =
    let
      withEmptyModuleCerts =
        pkg:
        pkg.overrideAttrs (old: {
          postFixup = (old.postFixup or "") + ''
            for ko in $(find $out/lib/modules -name '*.ko*' ! -name '*.cer'); do
              touch "''${ko%.ko*}.ko.cer"
            done
          '';
        });
    in
    pkgs.linuxPackages_cachyos.extend (
      _: prev: {
        r8168 = withEmptyModuleCerts prev.r8168;
        xpad-noone = withEmptyModuleCerts prev.xpad-noone;
      }
    );

  # Boot splash logo for the 1440p main monitor. Both monitors share one
  # size, so it is larger (43% of the width) on the 1080p one.
  boot.plymouth.logoWidth = 819;

  # Fan curves, clock and power limits for the Radeon RX 6600. amdgpu
  # itself needs nothing declared — the kernel driver and Mesa's RADV are
  # already the default — so this is the only GPU-specific config the
  # machine needs. Host-level for the same reason as the kernel above: it
  # describes this machine's hardware, not a reusable capability.
  services.lact.enable = true;

  # Compressed swap in RAM, ahead of the 16G partition, for Star Citizen:
  # 16G of RAM is its floor and it routinely spills past it. zram's
  # priority (5) beats the partition's (-1), so pages go to compressed RAM
  # first and only reach the NVMe once that's full — cheaper stalls than
  # disk swap for the same overflow. zstd at 50% of RAM is the module's
  # default; stated so the sizing is visible. Host-level: it's sized to this
  # machine's RAM, and the only other swap-backed host (theseus) needs its
  # disk swap for hibernation and has twice the memory.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };

  # The 2TB bulk-storage drive from ./disko.nix. Host-level for the same
  # reason as the kernel and lact above: only this machine has this drive.
  #
  # disko formats the ext4 filesystem but its root directory ends up owned by
  # root, so the `d` rule is what actually makes it writable as the user. The
  # `L+` symlink puts it one click away in the file manager and in every
  # file dialog without mounting anything inside /home — a mountpoint under /home would
  # sit in the middle of snapper's @home scope (features.snapshots), and
  # would silently look like an empty folder rather than a missing disk if
  # the drive ever dropped out. It deliberately isn't in home/: that entry
  # point is machine-agnostic (there's no per-host Home Manager module), so a
  # symlink declared there would dangle on the VM and the laptop.
  systemd.tmpfiles.rules = [
    "d /mnt/storage 0755 ${vars.user.name} users - -"
    "L+ /home/${vars.user.name}/Storage - - - - /mnt/storage"
  ];

  # The HP OfficeJet 4650 on the LAN, as a declared queue instead of the one
  # added by hand on 2026-08-20. Host-level: it names one printer on one
  # network, which modules/services/printing.nix deliberately doesn't know.
  #
  # The PPD is vendored rather than `model = "everywhere"`, and that is the
  # important part. ensurePrinters runs its lpadmin calls in cups.service's
  # ExecStartPost under `set -e`, and "everywhere" makes lpadmin query the
  # printer live to build the PPD — so a printer that is switched off at boot
  # would fail CUPS outright, taking every other queue down with it. The
  # vendored file is byte-for-byte the IPP Everywhere PPD CUPS generated for
  # the hand-made queue (fetched from localhost:631/printers/<name>.ppd), so
  # nothing about printing changes; lpadmin just stops needing the network.
  # Regenerate it the same way if the printer's firmware ever changes what it
  # advertises.
  #
  # The name matches the hand-made queue's, so lpadmin -p updates that queue
  # in place instead of adding a third.
  services.printing.drivers = [
    (pkgs.runCommand "officejet-4650-ppd" { } ''
      install -Dm644 ${../../assets/officejet-4650.ppd} $out/share/cups/model/officejet-4650.ppd
    '')
  ];
  hardware.printers = {
    ensurePrinters = [
      {
        name = "HP_OfficeJet_4650_series";
        description = "HP OfficeJet 4650";
        deviceUri = "ipp://HP30E17143BDD4.local:631/ipp/print";
        model = "officejet-4650.ppd";
        ppdOptions.PageSize = "A4";
      }
    ];
    ensureDefaultPrinter = "HP_OfficeJet_4650_series";
  };

  # cups-browsed made a second, automatic queue for the same printer
  # (HP_OfficeJet_4650_series_43BDD4) next to the one above. With the printer
  # declared, it has nothing left to do here. GTK's print dialog still lists
  # any other driverless printer on the network through CUPS's own DNS-SD
  # temporary queues, which don't need cups-browsed.
  services.printing.browsed.enable = false;

  # The Logitech Z407 is the default output at every login; picking another
  # device from the panel still works, it just doesn't survive a reboot.
  #
  # Two halves, both needed. WirePlumber normally remembers whatever was last
  # picked (~/.local/state/wireplumber/default-nodes) and restores it, so
  # without the first setting a runtime choice would stick. With that off, it
  # falls back to the highest priority.session among the outputs present,
  # and the Z407's own (1010) loses to the Yeti Nano's headphone jack (1109)
  # and the HDMI audio (696) — hence the second. 2000 just clears both.
  #
  # A runtime pick still wins while the session lasts: WirePlumber gives the
  # currently selected device +30000 (find-selected-default-node.lua), so the
  # speaker reconnecting over Bluetooth doesn't steal it back. The Z407 only
  # exists once Bluetooth has reconnected, so audio sits on the Yeti for the
  # first few seconds after login and then moves over by itself.
  #
  # Host-level: it names this machine's speaker by MAC address. The `.*`
  # suffix is the profile index WirePlumber appends to the node name.
  services.pipewire.wireplumber.extraConfig."50-default-output" = {
    "wireplumber.settings"."node.restore-default-targets" = false;
    "monitor.bluez.rules" = [
      {
        matches = [ { "node.name" = "~bluez_output.EC_81_93_94_96_DB.*"; } ];
        actions.update-props."priority.session" = 2000;
      }
    ];
  };

  # Wake-on-LAN, and the shutdown path that pairs with it.
  #
  # A Raspberry Pi on the LAN emulates a Wemo smart plug (fauxmo), so "Alexa,
  # turn on Desktop" sends a magic packet to this NIC and "turn off" makes the
  # Pi SSH in and power the machine down. Host-level for the same reason as
  # the kernel and lact above: it names *this* machine's NIC and trusts *one*
  # specific Pi's key, neither of which another host should inherit.
  #
  # Wake after the AC has actually been pulled is a *driver* question, not a
  # BIOS one. The in-kernel r8169 only programs the chip's volatile WoL
  # registers, and those die with the +5VSB rail; the Realtek vendor module
  # writes the EEPROM-backed config instead, so the NIC comes up armed from
  # cold power with no OS in the picture. That is the whole difference between
  # waking after a normal shutdown (r8169 manages it, via the flag below) and
  # waking after the plug has been out (it does not). This machine ran the
  # vendor module under CachyOS for exactly this reason; the setting was lost
  # in the move to NixOS and the symptom came back with it.
  #
  # The blacklist is not optional: both drivers match this PCI ID and r8169
  # normally wins. r8168 is out-of-tree, so if it ever stops building against
  # linuxPackages_cachyos the rebuild fails outright rather than quietly
  # booting without it — at which point the choice is the vendor driver or
  # that kernel, not both.
  boot.extraModulePackages = [ config.boot.kernelPackages.r8168 ];
  boot.blacklistedKernelModules = [ "r8169" ];

  # The firmware half is not expressible here. "Wake on PCI-E" (or equivalent)
  # has to be set once in the BIOS, or the NIC loses standby power at S5 and
  # the magic packet is never seen. This option only keeps the driver-side
  # flag set across reboots, which ethtool otherwise forgets.
  networking.interfaces.enp4s0.wakeOnLan.enable = true;

  # ...and the .link file above is applied by udev on device *add*, which is
  # boot and nothing else. Pulling the ethernet cable and putting it back
  # re-activates the NetworkManager connection but fires no add event, so
  # nothing re-arms the flag. Pinning the profile default to `magic` means
  # every activation programs it, rather than merely inheriting whatever the
  # last one left. NM's own default is "don't touch", so this is strictly
  # more re-arming, never less.
  networking.networkmanager.settings.connection."ethernet.wake-on-lan" = "magic";

  # PME has to travel from the NIC up to the root complex, and every bridge on
  # the path has to be armed to pass it on. The path here is
  #
  #   00:01.2  ->  02:00.2  ->  03:08.0  ->  04:00.0 (enp4s0)
  #
  # and 02:00.2 — a downstream port of the chipset switch, which ACPI does not
  # list in /proc/acpi/wakeup and so nothing else ever enables — came up
  # `disabled`, breaking the chain one hop below the NIC. This matters most
  # for wake from suspend; wake from S5 is mainly the firmware's business.
  # Matching by slot rather than by ID because the ID is shared by the switch's
  # other ports, which have no business being armed.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", KERNEL=="0000:02:00.2", ATTR{power/wakeup}="enabled"
  '';

  # The Pi's key, pinned to exactly one command. `restrict` drops port, agent
  # and X11 forwarding plus PTY allocation; the forced command overrides
  # whatever the client asks to run. Together they mean a compromised Pi can
  # power this machine off and do nothing else — worth the care, because
  # fauxmo's whole job is running commands named in a config file.
  #
  # Merges with the key set in modules/system/ssh.nix rather than replacing
  # it: authorizedKeys.keys is a list option.
  #
  # The command is the wrapper defined above rather than systemctl itself, so
  # that anyone actually sitting at the machine gets warned and has a few
  # seconds to stop it; see the comments there.
  #
  # -i for the reason moonshine's Shutdown app documents — systemd otherwise
  # refuses while another session or inhibitor is present. --no-block is the
  # SSH-specific half: without it systemctl waits on a job that only finishes
  # as the machine dies, the connection drops before an exit status is sent,
  # and fauxmo reports failure, which Alexa relays as "something went wrong"
  # after a long pause. Backgrounding the wrapper does not make --no-block
  # redundant: the systemctl call is still the last thing in a session
  # systemd is tearing down around it.
  #
  # Authorization comes from the polkit rule in modules/services/moonshine.nix,
  # which already grants this user the two power-off actions from exactly this
  # kind of non-interactive session. That is a real coupling: turning
  # features.moonshine off would leave this key authenticated but unauthorized,
  # failing with InteractiveAuthorizationRequired.
  users.users.${vars.user.name}.openssh.authorizedKeys.keys = [
    ''restrict,command="${alexa-poweroff-cmd}" ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHxwuZAw0GuGTMfyukGCt4KDOx8AY6LBGV3tpfJv7Wft fauxmo@wakeonlan''
  ];

  # Provisional: the latest released stable at scaffold time. Reconfirm
  # against the actually-released version when this host is bootstrapped for
  # real, then leave it untouched — it only marks the compatibility baseline
  # from first install, same rule as the-entertaining-nios-vm.
  system.stateVersion = "26.05";
}
