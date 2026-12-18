{ vars, ... }:
{
  sops = {
    defaultSopsFile = ./secrets/secrets.yaml;
    age.keyFile = "/var/lib/sops-nix/key.txt";

    secrets.password-hash = {
      # Needed early: user creation (activation) requires the hash to
      # already be decrypted, before the rest of sops-nix's normal
      # (later) secret-decryption phase would otherwise run it.
      neededForUsers = true;
    };

    # This machine's own GitHub identity (`ol@theseus`), the same mechanism
    # as the desktop's — see that host's secrets.nix for the reasoning in
    # full. Unlocked into the gcr SSH agent at login by the password typed
    # at the greeter, which is the other reason modules/desktop/greetd.nix
    # keeps the fingerprint off that one prompt.
    #
    # Per-host so it can be revoked from GitHub without touching any other
    # machine. No passphrase: what guards it is the age key at
    # /var/lib/sops-nix/key.txt, root-only, on a LUKS-encrypted disk.
    secrets."ssh-private-key" = {
      path = "/home/${vars.user.name}/.ssh/id_ed25519";
      owner = vars.user.name;
      mode = "0400";
    };
  };

  # The eduroam login, as a NetworkManager environment file for
  # ensureProfiles in ./default.nix — its decrypted content is two lines,
  # `EDUROAM_IDENTITY=<login>` and `EDUROAM_PASSWORD=<password>`. The login
  # is in here too, not just the password: it's the operator's school
  # address, and this repo is public. Not neededForUsers, so a missing key
  # fails at activation rather than breaking eval (see CLAUDE.md).
  sops.secrets.eduroam-env = { };

  # The two VPNs in ./default.nix. `vpn-env` is another NetworkManager
  # environment file, four lines: `WG_ESEOLAB_PRIVATE_KEY=`,
  # `WG_ESEOLAB_ENDPOINT=<club address>:51820` (the club's public IP is no
  # one else's business, and this repo is public), `ESEO_VPN_USERNAME=` and
  # `ESEO_VPN_PASSWORD=`. `eseo-vpn-key` is the PEM client key from the
  # school's OpenVPN bundle, read by openvpn as root. Both must exist before
  # a switch: a missing environment file fails the unit that also writes
  # eduroam's profile.
  sops.secrets.vpn-env = { };
  sops.secrets.eseo-vpn-key = { };

  # The restic backup to the NAS (modules/services/backup.nix). The
  # repository is a whole URL, `rest:http://theseus:<login>@nas:8000/theseus/`,
  # because it carries the rest-server login; the password encrypts the
  # backup itself and is also in the password manager, since without it the
  # backup can't be restored. Root-only, read by the root backup unit.
  sops.secrets.restic-repository = { };
  sops.secrets.restic-password = { };

  # sops-install-secrets creates ~/.ssh itself if missing, but as
  # root:root 0755 — so it is declared first, owned by the user, as on the
  # desktop.
  systemd.tmpfiles.rules = [
    "d /home/${vars.user.name}/.ssh 0700 ${vars.user.name} users - -"
  ];
}
