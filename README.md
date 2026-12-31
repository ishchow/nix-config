# Overview

NixOS flake config for headless homelab servers. Hosts: `ceres`.

Mainly inspired by this [nix config repo](https://git.notthebe.ee/notthebee/nix-config) and Wolfgang's YT [channel](https://www.youtube.com/@WolfgangsChannel) in general.

# Services

## ceres

| Service | Description |
|---|---|
| [Caddy](https://caddyserver.com) | HTTPS reverse proxy for the services |
| [Calibre-Web](https://github.com/janeczku/calibre-web) | Ebook library (web UI + OPDS) |
| [CrossPoint Sync](https://github.com/crosspoint-reader/crosspoint-sync) | E-reader progress sync (KOSync) |
| [Forgejo](https://forgejo.org) | Git forge |
| [FreshRSS](https://freshrss.org) | RSS reader |
| [Gatus](https://gatus.io) | Status page and uptime checks |
| [Grafana](https://grafana.com) | Dashboards for metrics and logs |
| [Homepage](https://gethomepage.dev) | Dashboard linking the services |
| [Immich](https://immich.app) | Photos and videos |
| [Kavita](https://www.kavitareader.com) | Reading library (PDFs, ebooks, comics) |
| [Navidrome](https://www.navidrome.org) | Music streaming |
| [ntfy](https://ntfy.sh) | Push notifications (for phone alerts) |
| [OpenCloud](https://opencloud.eu) | File storage and sharing |
| [Prometheus](https://prometheus.io) | Metrics database |
| [Readeck](https://readeck.org) | Read-later articles |
| [Restic](https://restic.net) | Nightly backups to USB HDD and Backblaze B2 |
| [Samba](https://www.samba.org) | Finder access to `/srv` from the Mac (SMB) |
| [Speedtest Tracker](https://github.com/alexjustesen/speedtest-tracker) | Internet speed history |
| [Tailscale](https://tailscale.com) | VPN for reaching services away from home |
| [VictoriaLogs](https://docs.victoriametrics.com/victorialogs/) | Searchable systemd journal |

# Usage

Run from `/etc/nixos`. The host defaults to `hostname`; to pick one, use `just host=<name> <recipe>`.

```sh
just build    # build into ./result
just diff     # build and show changes vs. the running system
just check    # nix flake check
just test     # activate now, no boot entry (sudo)
just switch   # activate and set as boot default (sudo)
just boot     # set as boot default, applies on reboot (sudo)
just backup   # run the local and B2 backups now (sudo)
just update   # upgrade nixpkgs in flake.lock
just secrets  # edit encrypted secrets
just rekey    # re-encrypt after changing keys in .sops.yaml
```

Flakes only see git-tracked files, so `git add` new files before building.

# Copying music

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

# Copying books

Calibre-Web serves `/srv/books`, a mirror of the calibre library on the Mac. Calibre on the Mac stays the main copy (and is where DeDRM runs), so add and edit books there, then push the whole library from the Mac:

```sh
rsync -avh --progress --delete --exclude='.DS_Store' ~/Library/CloudStorage/OneDrive-Personal/Books/ nixos@ceres:/srv/books/ \
  && ssh nixos@ceres 'find /srv/books -type d -exec chmod 755 {} + && find /srv/books -type f -exec chmod 644 {} +'
```

OneDrive files on the Mac are `700` (owner only), and rsync carries that over, even with `--no-perms`. Calibre-Web runs as its own user, so it can't read them. The `ssh ... chmod` step makes everything world-readable. macOS's built-in rsync (openrsync) doesn't support `--chmod`. With GNU rsync (`brew install rsync`), you can add `--chmod=D755,F644` to the rsync and drop the ssh step.

- Quit calibre first, so `metadata.db` isn't copied halfway through a write.
- In Finder, set the OneDrive `Books` folder to **Always Keep on This Device**. Otherwise rsync has to download online-only files as it goes, which is slow and can fail.
- `--delete` makes the server an exact copy, removing books you've deleted on the Mac. Add `-n` to dry-run first.
- Anything changed in Calibre-Web (metadata edits and the like) is overwritten by the next rsync. Uploads are turned off for that reason.
- Keep the trailing `/` on the source, as with music.
- Calibre-Web picks up the new library by itself. To force it, use **Admin → Reconnect to Calibre DB**, or `sudo systemctl restart calibre-web`. If it started while the files were unreadable, it needs that restart.

# Layout

- `flake.nix`: inputs and host list
- `modules/common.nix`: shared by all hosts
- `modules/sops.nix`, `secrets/`, `.sops.yaml`: secrets via sops-nix (edit with `just secrets`)
- `modules/services/<name>.nix`: one service per file; hosts import the ones they run
- `hosts/<name>/`: per-machine config

See `AGENTS.md` for how to add hosts and services, and `BOOTSTRAP.md` for setting up a machine from scratch (keys, logins, outside accounts).

# Backups

Backups run nightly (see `modules/services/restic.nix`). To run one now, for both repositories (one after the other):

```sh
sudo systemctl start restic-backups-local restic-backups-b2
```

Look around with `restic-local` or `restic-b2` (wrappers already set up with the repository and password):

```sh
sudo restic-local snapshots                              # list snapshots
sudo restic-local ls --recursive latest /srv/kavita      # files in the latest snapshot (without --recursive, only the top level)
sudo restic-local restore latest --include /srv/kavita --target /tmp/restore   # restore into /tmp/restore
```
