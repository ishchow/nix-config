# AGENTS.md

NixOS config for headless homelab servers, as a flake. Runs like an appliance: everything is declared here. No home-manager or other frameworks; keep it simple.

## Layout
- `flake.nix`: inputs are `nixpkgs` (`nixos-26.11`) and `disko` (follows nixpkgs), plus a `mkHost` helper. Each host is `mkHost "<name>"`, which loads the disko module, `modules/common.nix` and `hosts/<name>/`.
- `flake.lock`: pins nixpkgs and disko. Change it only when you mean to upgrade.
- `modules/common.nix`: shared by every host. Covers flakes, `allowUnfree`, base packages (git, just, neovim), NetworkManager, timezone and locale, keymap, the `nixos` user and OpenSSH (key login only).
- `modules/services/<name>.nix`: one file per service. It sets the upstream NixOS `services.<name>` options directly, with no custom option layer. A host runs a service by importing its file.
- `hosts/<name>/default.nix`: settings for one machine: hardware import, service imports, boot loader, `networking.hostName` and `system.stateVersion`.
- `justfile`: shortcuts for building and applying the config.
- `hosts/<name>/disko.nix`: the host's disk layout (partitions, filesystems, swap). Disko generates `fileSystems` and `swapDevices` from it. Running the disko CLI on this file wipes the disk, so only use it on a fresh install, never on a running host.
- `hosts/<name>/hardware-configuration.nix`: created by `nixos-generate-config --no-filesystems`, because disko owns the filesystems. Never edit it by hand.

Hosts: `ceres` (HP EliteDesk 705 G4).

## Commands
Run from `/etc/nixos` with `just` (see `justfile`). The host defaults to `hostname`; to choose one, use `just host=<name> <recipe>`. Flakes only see files git tracks, so run `git add` on new files before building.

```sh
just build    # nixos-rebuild build into ./result (no sudo)
just diff     # build, then diff-closures against /run/current-system
just check    # nix flake check
just update   # nix flake update: upgrades nixpkgs (only when asked)
```

A refactor should leave the system unchanged. Check by comparing `readlink result` before and after: the store paths should match.

To apply a build, the user runs these with sudo. Agents don't:
```sh
just test     # activate without adding a boot entry
just switch   # activate and make it the boot default
just boot     # make it the boot default; takes effect on reboot
```

## Adding a host
1. Boot the new machine from the NixOS installer. Run `nixos-generate-config --no-filesystems --show-hardware-config` and save the output as `hosts/<name>/hardware-configuration.nix`.
2. Write `hosts/<name>/disko.nix` for its disk (use a `/dev/disk/by-id/...` path). Create `hosts/<name>/default.nix` with that machine's imports (including `./disko.nix`), boot loader, `hostName` and `stateVersion`.
3. Add `<name> = mkHost "<name>";` to `nixosConfigurations` in `flake.nix`, run `git add`, then build.
4. Install from the installer. This wipes the target disk:
   ```sh
   nix run github:nix-community/disko -- --mode destroy,format,mount hosts/<name>/disko.nix
   nixos-install --flake .#<name>
   ```
   Or install remotely with `nixos-anywhere --flake .#<name> root@<ip>`.

## Adding a service
1. Create `modules/services/<name>.nix` and set the upstream `services.<name>` options there (`enable = true`, settings, `openFirewall` if needed).
2. Add `../../modules/services/<name>.nix` to `imports` in each `hosts/<host>/default.nix` that should run it.
3. Run `git add` on the new file, then `just check` and `just build`.

## Rules
- Never use `sudo`. The user runs `test` and `switch`.
- Never commit or push without the user's explicit signoff. Approving one commit or push doesn't approve the next.
- Never edit `hardware-configuration.nix` or change `system.stateVersion`.
- Never commit secrets.
- Don't upgrade nixpkgs as part of other changes.
