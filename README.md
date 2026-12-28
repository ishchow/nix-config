# nixos

NixOS flake config for headless homelab servers. Hosts: `ceres`.

## Usage

Run from `/etc/nixos`. The host defaults to `hostname`; to pick one, use `just host=<name> <recipe>`.

```sh
just build    # build into ./result
just diff     # build and show changes vs. the running system
just check    # nix flake check
just test     # activate now, no boot entry (sudo)
just switch   # activate and set as boot default (sudo)
just boot     # set as boot default, applies on reboot (sudo)
just update   # upgrade nixpkgs in flake.lock
just secrets  # edit encrypted secrets
just rekey    # re-encrypt after changing keys in .sops.yaml
```

Flakes only see git-tracked files, so `git add` new files before building.

## Layout

- `flake.nix`: inputs and host list
- `modules/common.nix`: shared by all hosts
- `modules/sops.nix`, `secrets/`, `.sops.yaml`: secrets via sops-nix (edit with `just secrets`)
- `modules/services/<name>.nix`: one service per file; hosts import the ones they run
- `hosts/<name>/`: per-machine config

See `AGENTS.md` for how to add hosts and services.
