# AGENTS.md

NixOS config for headless homelab servers, as a flake. Runs like an appliance: everything is declared here. No home-manager or other frameworks; keep it simple.

## Layout
- `flake.nix`: one `nixpkgs` input (`nixos-26.11`) and a `mkHost` helper. Each host is `mkHost "<name>"`, which loads `modules/common.nix` and `hosts/<name>/`.
- `flake.lock`: pins nixpkgs. Change it only when you mean to upgrade.
- `modules/common.nix`: shared by every host. Covers flakes, `allowUnfree`, base packages (git, just, neovim), NetworkManager, timezone and locale, keymap, the `nixos` user and OpenSSH (key login only).
- `modules/services/<name>.nix`: one file per service. It sets the upstream NixOS `services.<name>` options directly, with no custom option layer. A host runs a service by importing its file.
- `hosts/<name>/default.nix`: settings for one machine: hardware import, service imports, boot loader, `networking.hostName` and `system.stateVersion`.
- `justfile`: shortcuts for building and applying the config.
- `hosts/<name>/hardware-configuration.nix`: created by `nixos-generate-config`. Never edit it by hand.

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
1. On the new machine, run `nixos-generate-config` and copy its `hardware-configuration.nix` to `hosts/<name>/`.
2. Create `hosts/<name>/default.nix` with that machine's boot loader, `hostName` and `stateVersion`.
3. Add `<name> = mkHost "<name>";` to `nixosConfigurations` in `flake.nix`, run `git add`, then build.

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
