{ ... }:
{
  features = {
    snapshots = true;
    # The operator's own machines: their full terminal environment
    # (Ghostty, Git, Lazygit, Neovim, Yazi) belongs here. Off by default,
    # so a host where ol only holds an admin account — inotmac — gets
    # Zsh and Starship and nothing else.
    workstation = true;
    # The Noctalia desktop, on Umbriel (niri until 2026-10-20). desktop is
    # the stack, umbriel only picks its compositor — modules/options.nix
    # asserts the two together.
    desktop = true;
    umbriel = true;
    docker = true;
    # Distro-hopping and LFS in VMs (modules/services/libvirt.nix).
    virtualisation = true;
    tailscale = true;
    printing = true;
    # Remote streaming. Only this host: it's the machine with the GPU and
    # the games, and it's the one that's worth reaching when away from it.
    moonshine = true;
    # Phone integration. Desktop-only for now on availability, not on
    # principle: the laptop would want it too once it's installed.
    kdeconnect = true;
    # FreeCAD, and the developer tooling (IntelliJ IDEA, Claude Code)
    # that sits on top of the workstation terminal stack above.
    cad = true;
    development = true;
    # darktable (home/darktable.nix).
    photography = true;
    # Star Citizen (modules/programs/star-citizen.nix). Only here: it wants
    # the RX 6600 and ~100G of the system disk.
    starCitizen = true;
    # gaming is left to profiles/gaming.nix's mkDefault rather than
    # restated here — a host's features.nix is for overriding a profile,
    # not for echoing it.
  };
}
