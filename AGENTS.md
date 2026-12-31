# AGENTS.md

NixOS config for headless homelab servers, as a flake. Runs like an appliance: everything is declared here. No home-manager or other frameworks; keep it simple.

## Layout
- `flake.nix`: inputs are `nixpkgs` (`nixos-26.11`), plus `disko`, `sops-nix` and `crosspoint-sync` (all follow nixpkgs), and a `mkHost` helper. Each host is `mkHost "<name>"`, which loads the disko, sops-nix and crosspoint-sync modules, `modules/common.nix` and `hosts/<name>/`. The crosspoint-sync flake only provides the `services.crosspoint-sync` module; it does nothing unless a host imports `modules/services/crosspoint-sync.nix`.
- `flake.lock`: pins nixpkgs, disko, sops-nix and crosspoint-sync. Change it only when you mean to upgrade.
- `modules/common.nix`: shared by every host. Covers flakes, `allowUnfree`, base packages (git, just, neovim), NetworkManager, timezone and locale, keymap, the `nixos` user and OpenSSH (key login only). Imports `modules/sops.nix`.
- `modules/sops.nix`: sops-nix setup. Secrets decrypt at activation into `/run/secrets`, using the host's age key at `/var/lib/sops-nix/key.txt`. The SSH host key is not used.
- `secrets/secrets.yaml`: encrypted secrets, safe to commit. `.sops.yaml` lists the post-quantum age public keys (`age1pq1...`) that can decrypt it: the admin key (backed up in Bitwarden) and one key per host.
- `modules/services/<name>.nix`: one file per service. It sets the upstream NixOS `services.<name>` options directly, with no custom option layer. A host runs a service by importing its file.
- `hosts/<name>/default.nix`: settings for one machine: hardware import, service imports, boot loader, `networking.hostName` and `system.stateVersion`.
- `justfile`: shortcuts for building and applying the config.
- `hosts/<name>/disko.nix`: the host's disk layout (partitions, filesystems, swap). Disko generates `fileSystems` and `swapDevices` from it. Running the disko CLI on this file wipes the disk, so only use it on a fresh install, never on a running host.
- `hosts/<name>/hardware-configuration.nix`: created by `nixos-generate-config --no-filesystems`, because disko owns the filesystems. Never edit it by hand.

Hosts: `ceres` (HP EliteDesk 705 G4).

## Where data lives
- `/var/lib/<service>`: the service's own private state (databases, caches, config it writes). The NixOS module creates and owns it, usually readable only by the service user. Leave it to the service.
- `/srv/<kind>` (e.g. `/srv/music`): content the user manages and the host serves. It is owned by `nixos` so files can be copied in over SSH without root. Services get read access through world-readable permissions (`0755`). Since the content isn't tied to one service, another service could replace or join it and point at the same folder. Create it with `systemd.tmpfiles` in the service module (see `modules/services/navidrome.nix`).
- `/srv/kavita/<library>`: the exception. Kavita serves several libraries (textbooks now, maybe books and manga later), so its content sits under one folder with a subfolder per library, named after the app. Same ownership and permissions as the rest of `/srv`.

## Commands
Run from `/etc/nixos` with `just` (see `justfile`). The host defaults to `hostname`; to choose one, use `just host=<name> <recipe>`. Flakes only see files git tracks, so run `git add` on new files before building.

```sh
just build    # nixos-rebuild build into ./result (no sudo)
just diff     # build, then diff-closures against /run/current-system
just check    # nix flake check
just update   # nix flake update: upgrades nixpkgs (only when asked)
just secrets  # edit secrets/secrets.yaml with sops (user only; agents never run it)
just rekey    # re-encrypt secrets after changing keys in .sops.yaml
```

A refactor should leave the system unchanged. Check by comparing `readlink result` before and after: the store paths should match.

To apply a build, the user runs these with sudo. Agents don't:
```sh
just test     # activate without adding a boot entry
just switch   # activate and make it the boot default
just boot     # make it the boot default; takes effect on reboot
just backup   # start the restic-backups-local and restic-backups-b2 units now
```

## Adding a host

`BOOTSTRAP.md` is the user-facing version of these steps, including logins and outside accounts. Keep it in sync. It lists only what the user does by hand (see "Adding a service", step 4).

1. Boot the new machine from the NixOS installer. Run `nixos-generate-config --no-filesystems --show-hardware-config` and save the output as `hosts/<name>/hardware-configuration.nix`.
2. Write `hosts/<name>/disko.nix` for its disk (use a `/dev/disk/by-id/...` path). Create `hosts/<name>/default.nix` with that machine's imports (including `./disko.nix`), boot loader, `hostName` and `stateVersion`.
3. Add `<name> = mkHost "<name>";` to `nixosConfigurations` in `flake.nix`, run `git add`, then build.
4. Install from the installer. This wipes the target disk:
   ```sh
   nix run github:nix-community/disko -- --mode destroy,format,mount hosts/<name>/disko.nix
   nixos-install --flake .#<name>
   ```
   Or install remotely with `nixos-anywhere --flake .#<name> root@<ip>`.
5. Give the host a secrets key. On it, as root, run `mkdir -p /var/lib/sops-nix && nix shell nixpkgs#age -c age-keygen -pq -o /var/lib/sops-nix/key.txt` (or pass the key with `nixos-anywhere --extra-files`). Add the public key it prints to `.sops.yaml` and to the `creation_rules` group. Then the user, who holds the admin key, runs `just rekey`.

## Adding a service
1. Create `modules/services/<name>.nix` and set the upstream `services.<name>` options there (`enable = true`, settings, `openFirewall` if needed).
2. Add `../../modules/services/<name>.nix` to `imports` in each `hosts/<host>/default.nix` that should run it.
3. If it has a web UI or other HTTP endpoint, add an uptime check to `endpoints` in `modules/services/gatus.nix`. Use the service's health endpoint on localhost if it has one (e.g. `/ping`, `/health`). If it has no local port (e.g. php-fpm behind Caddy), check its public `https://<sub>.ishaat.party` URL instead. Match on `[STATUS] == 200`.
4. Prefer setting things up from config: passwords and accounts from sops secrets, a oneshot service that creates an account, and so on. `BOOTSTRAP.md` documents only the steps the user must do by hand, such as generating a secret value (with the command to make it), copying data in (rsync), logging in on a device or setting up an outside account. If config handles something, leave it out of `BOOTSTRAP.md`, and don't describe what config does there. Explaining it belongs in the module's comments.
5. Add a row to the host's table under "Services" in `README.md`: the service name linked to its upstream site, and a short description. Keep rows alphabetical. Removing a service or moving it between hosts updates the table too.
6. Run `git add` on the new file, then `just check` and `just build`.

## Adding a secret
1. The user runs `just secrets` and adds `<name>: <value>`. Agents never see or handle plaintext secrets.
2. In the service module, declare `sops.secrets.<name> = { owner = "<service user>"; };` and point the service at `config.sops.secrets.<name>.path`. If the service wants an env file, use `sops.templates` with `config.sops.placeholder.<name>` (see `modules/services/caddy.nix`).
3. Check that the value isn't in the store: only `<SOPS:...:PLACEHOLDER>` should show up in `./result`.

## Rules
- Never use `sudo`. The user runs `test` and `switch`.
- Never commit or push without the user's explicit signoff. Approving one commit or push doesn't approve the next.
- Never edit `hardware-configuration.nix` or change `system.stateVersion`.
- Never commit secrets.
- Don't upgrade nixpkgs as part of other changes.
- Flake inputs are nixpkgs, disko, sops-nix and crosspoint-sync. Don't add others without asking.
