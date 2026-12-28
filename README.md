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

## Copying music

Navidrome serves `/srv/music`. To copy music in from a Mac, run one of these on the Mac:

```sh
rsync -avh --progress --exclude='.DS_Store' --chmod=D755,F644 ~/Library/CloudStorage/OneDrive-Personal/Music/ nixos@ceres:/srv/music/
rsync -avh --progress --exclude='.DS_Store' --no-perms ~/Library/CloudStorage/OneDrive-Personal/Music/ nixos@ceres:/srv/music/ # in case the above doesn't work
```

- Navidrome needs the files to be world-readable. Plain `-a` copies the Mac's permissions, and OneDrive folders are `700`, so Navidrome can't read anything and its scans find nothing. `--chmod` forces folders to `755` and files to `644`. If your rsync doesn't support `--chmod`, use the `--no-perms` version: files then get the server's default permissions, which are readable.
- Keep the trailing `/` on the source. With it, the contents of `Music` go into `/srv/music`. Without it, you get `/srv/music/Music/`.
- Add `-n` to do a dry run. Add `--delete` to also remove files on the server that you've deleted locally (dry-run that first).
- To fix files that were already copied with the wrong permissions, run this on the server: `chmod -R u=rwX,go=rX /srv/music && find /srv/music -type f -exec chmod 644 {} +`
- Then run a Quick Scan in Navidrome's web UI (the activity icon in the top-right).

## Layout

- `flake.nix`: inputs and host list
- `modules/common.nix`: shared by all hosts
- `modules/sops.nix`, `secrets/`, `.sops.yaml`: secrets via sops-nix (edit with `just secrets`)
- `modules/services/<name>.nix`: one service per file; hosts import the ones they run
- `hosts/<name>/`: per-machine config

See `AGENTS.md` for how to add hosts and services, and `BOOTSTRAP.md` for setting up a machine from scratch (keys, logins, outside accounts).
