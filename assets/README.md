# assets/

Static files the configuration copies into the Nix store and points system
state at — as opposed to `wallpapers/`, which is read live from each host's
own clone and never enters the store.

- `avatar.jpg` — the operator's account picture, declared on every host by
  `modules/system/users.nix` (AccountsService, so the greeter, GDM and
  Noctalia's own fallback all show it).
- `mywhoosh.png` — MyWhoosh's logo (theirs, not ours), for the launcher entry
  in `home/mywhoosh.nix`.
- `officejet-4650.ppd` — the household printer's driver file, used by the
  desktop and inotmac.

Anything here is public: this repo is, and so is every host's store.
