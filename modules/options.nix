{ config, lib, ... }:
{
  options.features = lib.mkOption {
    type = lib.types.submodule {
      options = {
        snapshots = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable automatic btrfs snapshots (snapper) of / and /home.";
        };
        backup = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Back up the operator's home daily to the NAS's restic rest-server. Needs the restic-repository and restic-password sops secrets in the host's secrets.nix.";
        };
        desktop = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Noctalia desktop: greetd + noctalia-greeter, Noctalia Shell, theming, a file manager (Nautilus; Luciole with features.umbriel) and the graphical apps in home/. Compositor-agnostic; pair it with exactly one of features.niri / features.umbriel.";
        };
        niri = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Use Niri as features.desktop's compositor (system package + session entry; user config lives in home/niri.nix).";
        };
        umbriel = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Use Umbriel as features.desktop's compositor (system package + session entry; user config lives in home/umbriel.nix).";
        };
        gaming = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the gaming stack: Steam (Millennium-patched) with proton-cachyos, Xbox controller drivers, and Heroic on the Home Manager side.";
        };
        starCitizen = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable Star Citizen: the RSI Launcher on wine-astral from the nix-citizen flake, plus the vm.max_map_count and joystick udev rules it needs.";
        };
        docker = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Docker daemon and Compose, with the primary user in the docker group.";
        };
        virtualisation = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable desktop VMs: libvirt/QEMU/KVM with virt-manager, swtpm and SPICE USB redirection, with the primary user in the libvirtd group.";
        };
        tailscale = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Tailscale daemon and trust the tailscale0 interface in the firewall.";
        };
        printing = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable CUPS printing and Avahi-based network printer/scanner discovery.";
        };
        kdeconnect = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable KDE Connect phone integration: the daemon and its tray indicator, plus the 1714-1764 firewall range pairing needs.";
        };
        cad = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the CAD stack: FreeCAD, on the Home Manager side.";
        };
        photography = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable photo editing: darktable, on the Home Manager side.";
        };
        cycling = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable indoor cycling on a Bluetooth home trainer: MyWhoosh in a Docker container, on the Home Manager side. Needs docker and desktop.";
        };
        development = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable developer tooling beyond the universal terminal stack: IntelliJ IDEA and the Claude Code CLI, both on the Home Manager side.";
        };
        embedded = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable microcontroller development: udev access to debug probes (ST-Link and the rest of OpenOCD's list), the dialout group for their serial ports, and STM32CubeMX on the Home Manager side. Toolchains come from each project's own dev shell.";
        };
        moonshine = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the Moonshine streaming server: a headless Moonlight-compatible host exposing a full niri desktop, Steam Big Picture and a remote poweroff.";
        };
        workstation = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the operator's personal terminal environment (Ghostty, Git, Lazygit, Neovim, Yazi) on the Home Manager side. Off for hosts where the operator only holds an admin account rather than actually working on the machine; Zsh and Starship are unconditional and stay either way.";
        };
        laptop = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Mark the host as a laptop: adds the battery and Wi-Fi widgets to Noctalia's bar, which a wired, mains-powered machine has no use for.";
        };
        gnome = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = "Enable the GNOME desktop (GDM + GNOME Shell), independent of features.desktop. A separate desktop stack for hosts that aren't running Noctalia.";
        };
      };
    };
    default = { };
    description = "Feature flags controlling optional functionality. Every toggle a host or profile can set must be declared here.";
  };

  # The compositor flags only choose *which* compositor features.desktop runs
  # on; neither means anything alone, and the shared modules (greetd's
  # --session, Noctalia's compositor template) assume exactly one. An
  # assertion rather than an enum so each compositor keeps a plain bool that
  # its own modules can gate on, like every other flag here.
  config.assertions =
    let
      f = config.features;
      compositors = lib.filter (x: x) [
        f.niri
        f.umbriel
      ];
    in
    [
      {
        assertion = f.desktop -> lib.length compositors == 1;
        message = "features.desktop needs exactly one compositor: set one of features.niri / features.umbriel.";
      }
      {
        assertion = compositors != [ ] -> f.desktop;
        message = "features.niri / features.umbriel only pick features.desktop's compositor; set features.desktop = true as well.";
      }
    ];
}
