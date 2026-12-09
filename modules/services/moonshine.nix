# Moonshine: a headless Moonlight-compatible game/desktop streaming server.
#
# Unlike Sunshine, Moonshine does not capture an existing session — every
# stream gets its own isolated compositor, spun up fresh, and what Moonlight
# lists as an "app" is just a command Moonshine runs inside it. So a full
# remote *desktop* is not a special mode: it's an app entry whose command
# happens to be a compositor session launcher.
#
# This is the system half only, and deliberately has no home/ counterpart:
# upstream's module generates the TOML into the store and passes it to the
# daemon as argv, and Moonshine only ever writes a config of its own when
# the given path doesn't exist. A Home-Manager-managed
# ~/.config/moonshine/config.toml would be read by nothing.
{
  config,
  lib,
  pkgs,
  vars,
  moonshine,
  ...
}:
let
  # Box art for the entries below. Moonshine will guess one for an app that
  # declares none, but the guess can't work here for two independent reasons:
  # it looks the app's own lowercased title up in the XDG icon directories,
  # and (a) the moonshine daemon is a systemd *system* service, which on
  # NixOS gets no XDG_DATA_DIRS at all — so the lookup falls back to
  # /usr/local/share and /usr/share, neither of which exists here — and (b)
  # two of the four titles ("Desktop", "Shutdown") are not application names
  # and would match nothing even with the search path fixed. Declaring the
  # path outright sidesteps both, and pins which icon each entry gets rather
  # than leaving it to whatever the resolver scores highest.
  #
  # Papirus-Dark, the session's icon theme until 2026-12-09 (home/gtk.nix is
  # Colloid now). Kept for box art because Papirus has an icon for every
  # entry here and the art is a picked look, not a mirror of the session.
  # It ships SVG only and Moonshine
  # decodes raster formats only (png/jpg/webp/bmp/ico — no SVG), so each icon
  # is rasterized here at build time. 600px square is Moonshine's own box art
  # *width*: it letterboxes anything that isn't 600x801 onto a transparent
  # canvas of that size, so rendering at the width means it centres the icon
  # without rescaling it.
  #
  # Interpolating the result into settings puts a store reference in the
  # generated config TOML, which is part of the system closure — so these
  # can't be garbage-collected out from under a running daemon.
  boxart =
    name: iconPath:
    pkgs.runCommand "moonshine-boxart-${name}.png" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
      rsvg-convert -w 600 -h 600 \
        -o "$out" \
        ${pkgs.papirus-icon-theme}/share/icons/Papirus-Dark/${iconPath}
    '';

  # The Desktop entry's command: Umbriel, nested inside Moonshine's
  # per-stream compositor. Moonshine launches each app with WAYLAND_DISPLAY
  # and DISPLAY pointing at that compositor, and a plain `umbriel` started
  # that way picks wlroots' Wayland backend by itself and nests.
  #
  # Since Moonshine 0.20 every app runs in a bubblewrap sandbox that has a
  # systemd user manager and session bus of its own, in a private
  # $XDG_RUNTIME_DIR, started on a Moonshine target rather than
  # default.target (src/sandbox/user_manager.rs; it needs the service's
  # Delegate=yes, which upstream's module sets). That is upstream's answer
  # for exactly this case — TIPS.md, "Run a desktop environment", with
  # `start-cosmic` — and it settles what this wrapper used to guard by hand:
  # `systemctl --user` in here reaches the sandbox's manager, never the
  # desktop's, so a stream can neither take over nor tear down a local
  # login's session, and the sandbox's init stops the whole session when the
  # stream ends. The old "a local login owns graphical-session.target, so
  # degrade to a bare compositor" branch and its umbriel-shutdown.target
  # trap went with it (docs/decisions.md has the history).
  #
  # Still not `start-umbriel`: its MANAGERPID branch execs plain `umbriel`
  # with no session wiring, and which branch it takes depends on how the
  # sandbox's init happens to spawn it. The wiring is done here instead,
  # from Umbriel's own startup command (`umbriel -s <cmd>`) rather than
  # before it, because the values to publish are the *nested* instance's
  # WAYLAND_DISPLAY and UMBRIEL_SOCKET, which don't exist until it is up.

  # The variables Umbriel's own native session publishes
  # (sessionEnvironmentCommand() in server.cpp), verbatim. Publishing them
  # is what makes graphical-session.target's units — Noctalia above all —
  # attach to the streamed compositor instead of nothing.
  sessionEnv = "WAYLAND_DISPLAY DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_DESKTOP XDG_SESSION_TYPE XCURSOR_THEME XCURSOR_SIZE UMBRIEL_SOCKET";

  xkb = import ../../lib/xkb.nix vars.system.keyMap;

  desktopStartup = pkgs.writeShellScript "moonshine-desktop-startup" ''
    export PATH=/run/current-system/sw/bin:$PATH

    # Only wire the session into a user manager that is the sandbox's own.
    # Moonshine falls back to the *desktop's* session bus when its private
    # manager doesn't get ready (DBUS_SESSION_BUS_ADDRESS then names
    # .moonshine-host-bus), and gives no private manager at all without
    # Delegate=yes. Either way the publishing below would reach the real
    # session — dbus-update-activation-environment would point the desktop's
    # D-Bus activation at this nested compositor — so degrade to a bare
    # Umbriel instead, as the pre-sandbox wrapper did beside a local login.
    # The sandbox has its own PID namespace and /proc, so a `systemd`
    # process is visible here only if it is the sandbox's manager.
    case "''${DBUS_SESSION_BUS_ADDRESS:-}" in
      *.moonshine-host-bus*) private=0 ;;
      *) pgrep -u "$(id -u)" -x systemd >/dev/null && private=1 || private=0 ;;
    esac
    if [ "$private" != 1 ]; then
      echo "moonshine: no private user manager in this sandbox; streaming a" \
           "bare Umbriel without the shell rather than touching the desktop's" \
           "session. Check journalctl -u moonshine for why." >&2
      exit 0
    fi

    systemctl --user import-environment ${sessionEnv}

    # D-Bus's activation environment is separate from systemd's, and not
    # every activatable service is SystemdService=.
    dbus-update-activation-environment --systemd ${sessionEnv}

    # What a native Umbriel starts once its environment is published:
    # BindsTo= graphical-session.target, Wants= xdg-desktop-autostart.target.
    systemctl --user start umbriel-session.target
  '';

  # Steam is single-instance per user, so a steam:// URL handed to a Steam
  # that is already running is forwarded to *it* — Big Picture opens on the
  # physical screen instead of in the stream. Upstream's recipe (TIPS.md,
  # "Close a desktop Steam before streaming Steam", issue #134): ask a
  # running Steam to quit, then wait up to ~30s for it to go away. Pre
  # commands run *outside* the sandbox, which is what lets this see the
  # desktop's Steam at all.
  #
  # Upstream's other answer, a `profile` (a separate home folder for the
  # streamed app), was passed over: it would be a second Steam install with
  # its own login and none of the library on ~/.local/share/Steam.
  steamShutdown = [
    [
      "/run/current-system/sw/bin/bash"
      "-c"
      "if pgrep -x steam >/dev/null; then /run/current-system/sw/bin/steam -shutdown &>/dev/null; for i in $(seq 1 30); do ! pgrep -x steam >/dev/null && break; sleep 1; done; fi"
    ]
  ];

  # Heroic's counterpart, needed for the same reason and shaped differently
  # because Heroic gives less to work with. It is single-instance too — its
  # main process takes Electron's `requestSingleInstanceLock()` and the
  # `second-instance` handler forwards a later invocation's argv to the
  # running copy and shows its window (read out of 2.22.0's `app.asar`, not
  # assumed). So `heroic --console` or a `heroic://launch?...` URL sent while
  # a desktop Heroic is open acts on *that* instance: the launcher or the
  # game appears on the physical screen and the stream gets a compositor with
  # no client in it.
  #
  # Unlike Steam there is no `-shutdown` to ask politely with, so this asks
  # the main process with SIGTERM — the browser process handles it and shuts
  # down the way a window close would. Two guards around that, because the
  # thing being terminated may be doing real work:
  #
  #   * If any of Heroic's own helper binaries are running (`legendary`,
  #     `gogdl`, `nile`, `comet`) then something is downloading, installing,
  #     or actually playing — Heroic drives all four as child processes. This
  #     refuses rather than terminating, which is the case the old "close it
  #     by hand" note was really protecting.
  #   * Only the *main* process is signalled, identified as a `heroic`
  #     process whose parent is not itself one; the renderer, GPU and zygote
  #     children share the name and go away with it.
  #
  # Refusing means exiting non-zero, and that aborts the launch: Moonshine
  # builds pre-commands into the transient unit's ExecStartPre with the
  # ignore-failure flag off, so a failed one fails the unit and the app never
  # starts. That is the point — a visible failure on the client beats a game
  # silently starting on the machine's own screen.
  heroicShutdown = [
    [
      "${pkgs.writeShellScript "moonshine-heroic-shutdown" ''
        export PATH=/run/current-system/sw/bin:$PATH

        pgrep -x heroic >/dev/null || exit 0

        for helper in legendary gogdl nile comet; do
          if pgrep -x "$helper" >/dev/null; then
            echo "moonshine: Heroic is busy ($helper is running — a download," \
                 "install or game). Refusing to close it; finish or stop that" \
                 "first, or close Heroic by hand." >&2
            exit 1
          fi
        done

        # The main process is the one Electron holds the single-instance lock
        # in; its children (renderer, GPU, zygote) carry the same name, so
        # pick out the processes whose parent is not also a heroic.
        mains=""
        for pid in $(pgrep -x heroic); do
          ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
          [ -n "$ppid" ] || continue
          if [ "$(ps -o comm= -p "$ppid" 2>/dev/null | tr -d ' ')" != "heroic" ]; then
            mains="$mains $pid"
          fi
        done

        if [ -z "$mains" ]; then
          echo "moonshine: heroic processes are running but none looks like the" \
               "main process; not signalling anything." >&2
          exit 1
        fi

        kill -TERM $mains 2>/dev/null || true

        for _ in $(seq 1 30); do
          pgrep -x heroic >/dev/null || exit 0
          sleep 1
        done

        echo "moonshine: Heroic did not exit within 30s of SIGTERM. Not" \
             "escalating to SIGKILL — close it by hand." >&2
        exit 1
      ''}"
    ]
  ];
in
{
  imports = [
    # Imported here, in the one module that consumes it, rather than in
    # lib/mkHost.nix — the same rule modules/programs/steam.nix follows for
    # chaotic/millennium and modules/desktop/noctalia.nix for noctalia. A
    # host that never sets features.moonshine doesn't carry the flake.
    moonshine.nixosModules.moonshine
  ];

  config = lib.mkIf config.features.moonshine {
    services.moonshine = {
      enable = true;

      # The user whose applications get streamed. Upstream's module enables
      # lingering for this user itself (users.users.<user>.linger), which is
      # what makes the whole thing work with nobody logged in locally: the
      # user's systemd instance and session D-Bus — which Moonshine needs to
      # launch apps as transient units — come up at boot rather than at
      # graphical login. No `loginctl enable-linger` step to run by hand.
      user = vars.user.name;

      # uid is left to the module's own default, which reads
      # users.users.<user>.uid. modules/system/users.nix pins that to 1000
      # precisely so this resolves; the module asserts rather than guesses.

      # Silences the WARN logged for every dropped TLS probe. A Moonlight
      # client sitting idle on its Computers screen polls the HTTPS port
      # every 5s, which otherwise fills the journal with "TLS handshake
      # failed" for a client that is behaving perfectly normally.
      logFilter = "moonshine=info,moonshine_core::tls=error";

      # Deliberately left off. modules/services/tailscale.nix already puts
      # tailscale0 in networking.firewall.trustedInterfaces, so Moonshine is
      # reachable over the tailnet — authenticated and encrypted — without
      # opening the GameStream ports to the LAN. Upstream is explicit that
      # Moonshine is not designed for untrusted networks. Flip this to true
      # only to stream from a client that can't be on the tailnet.
      openFirewall = false;

      settings = {
        name = "Moonshine";

        # The stream's keymap, from the same vars.system.keyMap the
        # compositors use (lib/xkb.nix), so it is AZERTY like the machine.
        # Left empty, Moonshine (since 0.19) asks systemd-localed for the
        # host's X11 keymap per stream, and this host reports `us` there:
        # the X11 layout is never set on it, only console.keyMap and the
        # compositors' own input config. The Desktop entry's nested Umbriel
        # applies its own keymap and is unaffected either way; this is for
        # Steam and Heroic.
        compositor.keyboard = {
          inherit (xkb) layout variant;
        };

        # Split rather than one flat list: the two game launchers only exist
        # when features.gaming is on, and features.moonshine is an
        # independent flag. A host that streamed without the gaming stack
        # would otherwise advertise two entries in Moonlight whose commands
        # point at binaries that were never installed — an app that fails
        # with no diagnostics, which is exactly the failure mode the
        # stdout/stderr settings below exist to avoid.
        # The Desktop entry is gated for the same reason the two launcher
        # entries below are: features.moonshine and features.umbriel are
        # independent flags, and a streaming host with no compositor would
        # otherwise advertise a card whose command isn't installed.
        application =
          lib.optionals config.features.umbriel [
            {
              # The full remote desktop: Umbriel, nested. A wlroots
              # compositor, so it renders into Moonshine's compositor through
              # the Wayland backend, which is what makes it a fit for
              # Moonshine's isolated-compositor model. GNOME is not an option
              # here: Mutter grabs the DRM device rather than nesting, and
              # GNOME 49 removed --nested outright.
              #
              # See desktopStartup above for the session wiring, and for why
              # the sandbox makes a full Noctalia session safe to start here
              # even while someone is logged in locally.
              title = "Desktop";
              # Umbriel ships no icon of its own. Papirus' generic
              # devices/video-display is the obvious stand-in but is a
              # near-black monitor on a transparent background, which
              # disappears into Moonlight's own dark app grid; this one says
              # "remote desktop" and is legible there.
              boxart = boxart "desktop" "64x64/apps/preferences-desktop-remote-desktop.svg";
              # steam_integration is deliberately left off (its default).
              # Upstream: "With it on, only Steam windows get focus and
              # keyboard input." It replaced the server-wide steam_mode that
              # once forced a dummy `AppId=2000000000` argument onto this
              # command just so the keyboard reached the nested Umbriel.
              command = [
                "/run/current-system/sw/bin/umbriel"
                "-s"
                "${desktopStartup}"
              ];
              stdout = "journal";
              stderr = "journal";
            }
          ]
          ++ lib.optionals config.features.gaming [
            {
              # Upstream's own entry, verbatim from the README and nix/README
              # (0.20). `-steamos3` makes Steam run its SteamOS helpers, which
              # Moonshine mounts into the sandbox — that is what lets "Switch
              # to Desktop" in Big Picture's power menu end the stream.
              # steam_integration is what makes Big Picture's overlay and
              # focus work; it is per app, so the other entries leave it off.
              title = "Steam";
              boxart = boxart "steam" "64x64/apps/steam.svg";
              command = [
                "/run/current-system/sw/bin/steam"
                "-steamos3"
                "steam://open/bigpicture"
              ];
              steam_integration = true;
              # See steamShutdown above for why this is needed.
              pre_command = steamShutdown;
              stdout = "journal";
              stderr = "journal";
            }
            {
              # The other half of the library — Epic, GOG and Amazon, which
              # Steam doesn't cover. `--console` is Heroic's console mode: a
              # controller-driven, TV-shaped UI that replaces the normal
              # sidebar layout with a full-viewport one, which is what you
              # want on the end of a stream. Verified as a real CLI flag
              # rather than assumed — Heroic's main process reads it as
              # `process.argv.includes("--console")`, alongside `--fullscreen`
              # and `--no-gui`. Add `--fullscreen` here too if the window ever
              # comes up smaller than the stream. Upstream documents Heroic
              # only as a scanner, so this entry follows the README's generic
              # application shape; steam_integration stays off, as the README
              # says it should for anything but Big Picture.
              #
              # A different profile from the entries above, not a different
              # kind of path. Heroic is a Home Manager package
              # (home/heroic.nix), so it isn't in `environment.systemPackages`
              # and never appears in /run/current-system/sw/bin —
              # /etc/profiles/per-user is where `home.packages` land, which is
              # true only because lib/mkHost.nix sets
              # `home-manager.useUserPackages`. With that off this would have
              # to be a store path, since the packages would live in the
              # user's own ~/.nix-profile and no system unit could name it.
              title = "Heroic";
              boxart = boxart "heroic" "64x64/apps/heroic.svg";
              command = [
                "/etc/profiles/per-user/${vars.user.name}/bin/heroic"
                "--console"
              ];
              # See heroicShutdown above: without this, a Heroic already open
              # on the physical screen swallows this invocation and the stream
              # gets an empty compositor.
              pre_command = heroicShutdown;
              stdout = "journal";
              stderr = "journal";
            }
          ]
          ++ [
            {
              # Remote poweroff, so the machine doesn't have to be left on
              # after a session. -i is not optional here: without it systemd
              # refuses while any other session is logged in or holding an
              # inhibitor ("Please retry after closing inhibitors"). The
              # polkit rule below is a separate matter — it grants the
              # *authorization*; -i governs whether other sessions block it.
              #
              # Since 0.20 this runs inside the sandbox too. It binds the
              # host's `/`, so the system bus socket logind listens on is
              # still there, and polkit identifies the caller by its real
              # uid — so the rule below should still match. Not yet verified
              # live; if it starts failing, a pre_command runs outside the
              # sandbox and is the place to move this to.
              title = "Shutdown";
              boxart = boxart "shutdown" "64x64/apps/system-shutdown.svg";
              command = [
                "/run/current-system/sw/bin/systemctl"
                "poweroff"
                "-i"
              ];
              stdout = "journal";
              stderr = "journal";
            }
          ];

        # No scanners, by operator choice (2026-11-30): Moonlight lists only
        # the four entries above, and a game is picked from inside Big
        # Picture or Heroic's console mode rather than from one card per
        # installed game. Stated as an empty list rather than left out, so
        # it can't depend on how upstream defaults the field — its Config
        # default carries a Steam scanner, which today only applies when no
        # config file is given at all (src/config.rs).
        application_scanner = [ ];
      };
    };

    # Two groups, for two unrelated reasons:
    #
    # `input` — streamed games read the virtual gamepad/keyboard/mouse that
    # Moonshine creates through inputtino. With an active local session the
    # seat's ACLs would cover that, but the headless case (the point of
    # lingering) has no active seat, and upstream's module deliberately
    # doesn't grant it.
    #
    # `uinput` — the virtual gamepads themselves are created through
    # /dev/uinput, and upstream's GROUP="input" rule for it (60-moonshine)
    # loses to nixpkgs' hardware.uinput rule (99-local, GROUP="uinput") as
    # soon as anything enables that option. programs.kdeconnect started doing
    # so (mkDefault, for its digitizer plugin) in a nixpkgs bump, and every
    # streamed pad then failed with `Failed to create gamepad: ... Permission
    # denied` while keyboard and mouse kept working. The `uaccess` tag doesn't
    # cover it either: headless, the seat's ACL goes to the greeter. So this
    # enables the option itself — the group exists whatever KDE Connect does —
    # and joins it.
    #
    # *Not* `moonshine`, though the user was in it until 2026-11-30 (for the
    # sleep inhibitor's polkit rule). Since 0.19.2 upstream's service gets
    # the group itself (SupplementaryGroups=moonshine), and since 0.20 the
    # group is also what 72-moonshine-isolation.rules hands the stream's
    # gamepads to. TIPS.md: with the user in it, "the desktop's games also
    # get the stream's gamepads", which undoes the sandbox's isolation.
    hardware.uinput.enable = true;
    users.users.${vars.user.name}.extraGroups = [
      "input"
      "uinput"
    ];

    # Authorization for the Shutdown app above. Moonshine launches apps from
    # a service context that polkit does not consider an active, interactive
    # session, so `systemctl poweroff` fails with
    # InteractiveAuthorizationRequired. Scoped to the one user and the two
    # power-off actions rather than granted wholesale.
    #
    # security.polkit.extraConfig, not a file dropped in /etc: nixpkgs builds
    # polkit with its rules directory under /run/current-system/sw/share, so
    # an /etc/polkit-1/rules.d drop — what a non-NixOS host would use — is
    # read by nothing.
    security.polkit.extraConfig = ''
      polkit.addRule(function(action, subject) {
        if ((action.id == "org.freedesktop.login1.power-off" ||
             action.id == "org.freedesktop.login1.power-off-multiple-sessions") &&
            subject.user == "${vars.user.name}") {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
