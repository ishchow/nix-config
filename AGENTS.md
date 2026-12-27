# AGENTS.md

NixOS config for headless homelab servers, as a flake. Runs like an appliance: everything is declared here. No home-manager or other frameworks; keep it simple.

## Layout
- `flake.nix`: one `nixpkgs` input (`nixos-26.11`) and a `mkHost` helper. Each host is `mkHost "<name>"`, which loads `modules/common.nix` and `hosts/<name>/`.
- `flake.lock`: pins nixpkgs. Change it only when you mean to upgrade.
- `modules/common.nix`: shared by every host. Covers flakes, `allowUnfree`, base packages, NetworkManager, timezone and locale, keymap, the `nixos` user and OpenSSH (key login only).
- `hosts/<name>/default.nix`: settings for one machine: hardware import, boot loader, `networking.hostName` and `system.stateVersion`.
- `hosts/<name>/hardware-configuration.nix`: created by `nixos-generate-config`. Never edit it by hand.

Hosts: `ceres` (HP EliteDesk 705 G4).

## Commands
Run from `/etc/nixos`. Flakes only see files git tracks, so run `git add` on new files before building.

```sh
nixos-rebuild build --flake .#ceres            # build into ./result (no sudo)
nix flake check                                # evaluate all hosts
nix store diff-closures /run/current-system ./result   # what would change
nix flake update                               # upgrade nixpkgs (only when asked)
```

If flakes aren't enabled on the machine yet, run `export NIX_CONFIG="experimental-features = nix-command flakes"` first.

A refactor should leave the system unchanged. Check by comparing `readlink result` before and after: the store paths should match.

To apply a build, the user runs these. Agents don't:
```sh
sudo nixos-rebuild test --flake /etc/nixos#ceres     # activate without adding a boot entry
sudo nixos-rebuild switch --flake /etc/nixos#ceres   # activate and make it the boot default
```

## Adding a host
1. On the new machine, run `nixos-generate-config` and copy its `hardware-configuration.nix` to `hosts/<name>/`.
2. Create `hosts/<name>/default.nix` with that machine's boot loader, `hostName` and `stateVersion`.
3. Add `<name> = mkHost "<name>";` to `nixosConfigurations` in `flake.nix`, run `git add`, then build.

## Rules
- Never use `sudo`. The user runs `test` and `switch`.
- Never commit or push without the user's explicit signoff. Approving one commit or push doesn't approve the next.
- Never edit `hardware-configuration.nix` or change `system.stateVersion`.
- Never commit secrets.
- Don't upgrade nixpkgs as part of other changes.
