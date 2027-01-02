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
| [hd-idle](https://github.com/adelolmo/hd-idle) | Spins the USB backup drive down when idle |
| [Homepage](https://gethomepage.dev) | Dashboard linking the services |
| [Immich](https://immich.app) | Photos and videos |
| [Kavita](https://www.kavitareader.com) | Reading library (PDFs, ebooks, comics) |
| [Navidrome](https://www.navidrome.org) | Music streaming |
| [ntfy](https://ntfy.sh) | Push notifications (for phone alerts) |
| [NutriTrace](https://traceapps.github.io/docs/) | Fitness and nutrition tracking (Fitbit data via Health Connect) |
| [OpenCloud](https://opencloud.eu) | File storage and sharing |
| [Prometheus](https://prometheus.io) | Metrics database |
| [Readeck](https://readeck.org) | Read-later articles |
| [Restic](https://restic.net) | Nightly backups to USB HDD and Backblaze B2 |
| [Samba](https://www.samba.org) | Finder access to `/srv` from the Mac (SMB) |
| [Shelly plug](https://shelly-api-docs.shelly.cloud/gen2/) | Wall power metering (local API, no cloud) |
| [Speedtest Tracker](https://github.com/alexjustesen/speedtest-tracker) | Internet speed history |
| [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) | Manga library and reader server (Mihon extensions) |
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

# Managing /srv

`/srv` holds the libraries the services serve, and the server keeps the main copy of them. Manage them from the Mac in Finder over Samba:

1. In Finder, press **⌘K** (Go → Connect to Server) and enter `smb://192.168.1.97/srv`. On the home network, `ceres` also shows up in the sidebar under **Locations**. Away from home, connect to the same address over Tailscale.
2. Log in as `nixos` with the Samba password from Bitwarden. Tick **Remember this password in my keychain**.
3. Add, rename or delete files as usual.

| Folder | Served by | Notes |
|---|---|---|
| `music` | Navidrome | Run a Quick Scan (the activity icon in the top-right) to pick up changes straight away |
| `kavita/<library>` (e.g. `textbooks`) | Kavita | Scan the library from its menu if Kavita hasn't picked up changes |
| `manga` | Suwayomi | Its Local source: a folder per series with `.cbz`/`.zip` volumes and an optional `cover.jpg`. Refresh the series' chapter list after adding volumes |
| `books` | Calibre-Web | Read-only here. It's the calibre library itself, owned by Calibre-Web; manage it in the web UI (see below) |

Files written over Samba get the right permissions automatically, so the services can read them.

# Adding books

The calibre library lives on the server at `/srv/books`, and Calibre-Web is the only thing that changes it. Don't open it in desktop calibre over Samba, since calibre's database isn't safe on a network share.

1. On the Mac, add the book to calibre, so DeDRM removes the DRM. Calibre there only needs a small local library for this, outside OneDrive.
2. Get the DRM-free file with **Save to disk**, or right-click the book and choose **Open containing folder**.
3. Upload it at https://books.ishaat.party (**Upload** in the top bar), logged in as `admin`.
4. Fix metadata on the book's page under **Edit metadata**, and convert formats (e.g. AZW3 to EPUB) under **Convert**. Downloads carry the current metadata.

You can then remove the book from calibre on the Mac.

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
