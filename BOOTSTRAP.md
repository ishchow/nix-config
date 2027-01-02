# Bootstrap

How to get a machine running from scratch, whether it's a new host or a reinstall of `ceres`. The repo declares almost everything. This file covers what it doesn't: which keys go where, which logins to do by hand, and what to set up in outside accounts.

This is about getting the services running, including nightly backups. It doesn't cover restoring data from a backup.

The examples use `ceres` and its LAN IP `192.168.1.97`. Change them for another host.

## Checklist

| What | Copy or create it at | Comes from | Step |
| --- | --- | --- | --- |
| Host age key | `/var/lib/sops-nix/key.txt` on the host (root-only) | Bitwarden (reinstall), or made with `age-keygen -pq` (new host) | 1 |
| Host age public key (new host only) | `.sops.yaml`, then `just rekey` | Printed by `age-keygen` | 1 |
| Admin age key | `~/.config/sops/age/keys.txt` wherever you run `just secrets` or `just rekey` | Bitwarden | 1, 2 |
| SSH login key | `~nixos/.ssh/authorized_keys` on the host | Your laptop's `~/.ssh/*.pub` | 2 |
| GitHub push key | `~nixos/.ssh/ceres-nixos-gh` + `~/.ssh/config` | Made fresh, added to GitHub | 2 |
| Cloudflare DNS + API token | Cloudflare dashboard; token in `secrets/secrets.yaml` | Already set up | 3 |
| DHCP reservation | Home router | Already set up | 3 |
| Tailscale login + route approval | `sudo tailscale up`, admin console | Tailscale account | 4 |
| App passwords | Nothing to copy; they come from `secrets/secrets.yaml` | `just secrets` to view | 4 |

## Age keys: what goes where

Secrets use two kinds of age key:

- **Admin key**: yours, and the same everywhere. It's backed up in Bitwarden. Any machine where you edit or re-encrypt secrets needs it at `~/.config/sops/age/keys.txt` (`chmod 600`). The host doesn't need it to run.
- **Host key**: one per host, at `/var/lib/sops-nix/key.txt`, and also backed up in Bitwarden. The host decrypts secrets into `/run/secrets` at boot with the copy on its own disk. Bitwarden is only for reinstalls: restore the key and the host decrypts secrets straight away, with no rekey. If the key is lost, make a new one and re-encrypt the secrets to it (`just rekey`). Until one of those is done, the services that need secrets fail to start.

The SSH host key is not used for secrets.

## 1. Install

Boot the NixOS installer on the machine. As root (`sudo -i`):

```sh
nix-shell -p git just age
git clone https://github.com/ishchow/nix-config.git /tmp/nixos
cd /tmp/nixos
```

**New host only:** first follow steps 1 to 3 of "Adding a host" in `AGENTS.md` (hardware config, `disko.nix`, `default.nix`, `flake.nix`).

```sh
# Partition, format and mount. THIS WIPES THE DISK in hosts/<name>/disko.nix.
nix --extra-experimental-features 'nix-command flakes' \
  run github:nix-community/disko -- --mode destroy,format,mount hosts/ceres/disko.nix

mkdir -p /mnt/var/lib/sops-nix
```

Put the host age key in place **before** installing, so secrets decrypt on first boot.

**Reinstall of an existing host:** paste its key from Bitwarden into `/mnt/var/lib/sops-nix/key.txt`, then `chmod 600` it. That's all. `.sops.yaml` already lists this key, so there's nothing to rekey or commit.

**New host, or the old key is lost:**

1. Make a key: `age-keygen -pq -o /mnt/var/lib/sops-nix/key.txt && chmod 600 /mnt/var/lib/sops-nix/key.txt`. It prints the public key (`age1pq1...`).
2. Back up `key.txt` to Bitwarden.
3. In `.sops.yaml`, add a `&<name>` entry with the public key and add it to `creation_rules`. For a lost key, replace the host's old entry instead.
4. Paste the admin key from Bitwarden into `~/.config/sops/age/keys.txt` in the installer (`mkdir -p ~/.config/sops/age` first).
5. Run `just rekey`. You'll commit the `.sops.yaml` and `secrets/secrets.yaml` changes in step 2.

```sh
# Install. It asks for a root password at the end (for console login).
nixos-install --flake .#ceres

# Put the repo in place, owned by the nixos user (uid 1000, group users).
cp -a /tmp/nixos /mnt/etc/nixos
chown -R 1000:100 /mnt/etc/nixos

reboot
```

## 2. First login

SSH only accepts keys, and the `nixos` user doesn't have one yet, so start at the console:

1. Log in as `root` with the password you set during `nixos-install`.
2. `passwd nixos`. `sudo` needs this password.
3. Add your laptop's public key:
   ```sh
   mkdir -p ~nixos/.ssh
   echo '<your public key>' >> ~nixos/.ssh/authorized_keys
   chown -R nixos:users ~nixos/.ssh
   chmod 700 ~nixos/.ssh && chmod 600 ~nixos/.ssh/authorized_keys
   ```
4. From the laptop: `ssh nixos@192.168.1.97`.

Then, as `nixos` on the host:

- **Check that secrets decrypted:** `sudo ls /run/secrets` should list every secret. If it doesn't, the key in `.sops.yaml` doesn't match `/var/lib/sops-nix/key.txt`. Fix the key (restore the right one from Bitwarden, or redo the rekey), then `just switch`.
- **Admin age key** (only if you'll run `just secrets` or `just rekey` here): paste the admin key from Bitwarden into `~/.config/sops/age/keys.txt`, then `chmod 600` it.
- **GitHub push key:**
  ```sh
  ssh-keygen -t ed25519 -f ~/.ssh/ceres-nixos-gh -C ceres-nixos-gh
  printf 'Host github.com\n  IdentityFile ~/.ssh/ceres-nixos-gh\n' >> ~/.ssh/config
  ```
  Add `~/.ssh/ceres-nixos-gh.pub` at https://github.com/settings/keys, and delete the old host's key there.
- **Commit the rekey** from step 1, if you did one, on a branch and open a PR.

## 3. Outside setup

These are already set up. Only touch them if something changes (new IP, new domain, expired token).

- **Router:** a DHCP reservation keeps the host at `192.168.1.97`. If the IP changes, update the Cloudflare DNS records and `lanIp` in `modules/services/tailscale.nix`.
- **Cloudflare DNS** (`ishaat.party` zone): `A ishaat.party` and `A *.ishaat.party` point at `192.168.1.97`, set to **DNS only** (grey cloud).
- **Cloudflare API token** (`cloudflare_api_token`): My Profile, API Tokens, create one from the "Edit zone DNS" template, limited to `ishaat.party`. Store it with `just secrets`. Caddy uses it to get certificates.

## 4. Logins

### Tailscale (remote access)
1. On a reinstall, first remove the old `ceres` at https://login.tailscale.com/admin/machines. Otherwise the new one shows up as `ceres-1`.
2. On the host: `sudo tailscale up --advertise-routes=192.168.1.97/32`. Open the link it prints and log in.
3. In the admin console, use the machine's `…` menu:
   - **Edit route settings…**: approve `192.168.1.97/32`.
   - **Disable key expiry.**

### Calibre-Web (books)
1. Calibre-Web also won't start until the library is there. Restore `/srv/books` from the backup (see "Backups" in `README.md`), then `sudo systemctl restart calibre-web`.

### CrossPoint Sync (e-reader)
1. `crosspoint_token_enc_key` encrypts the logins you save for connectors (Hardcover, Readwise, ...). Make it with `openssl rand -hex 32` and keep a copy in Bitwarden. A new key makes saved connector logins unreadable, so they'd need linking again.
2. On the X4 (CrossPoint firmware), set the sync server to `https://crosspoint.ishaat.party` and log in as `ishaat` with the password from the `crosspoint_sync_password` secret. Optionally, add `https://books.ishaat.party/opds` as an OPDS catalog (Calibre-Web `admin` login).

### Grafana (metrics and logs)
1. `grafana_secret_key` encrypts secrets Grafana stores in its database. Make it with `openssl rand -hex 32` and keep a copy in Bitwarden. A new key makes those stored secrets unreadable.
2. Log in at https://grafana.ishaat.party as `admin` with the password from the `grafana_admin_password` secret. Grafana only reads that secret the first time it starts, so to change the password later, do it in Grafana.

### Immich (photos)
1. Store a password as `immich_admin_password` (make one with `openssl rand -base64 24`) and keep a copy in Bitwarden, then log in at https://photos.ishaat.party as `ishaat@ishaat.party`. Immich only reads that secret on first setup, so to change the password later, do it in Immich.
2. On your phone, install the Immich app, set the server to `https://photos.ishaat.party`, log in, and turn on backup.

### Kavita (textbooks)
1. `kavita_token_key` signs logins. Make it with `head -c 64 /dev/urandom | base64 --wrap=0`. A new key signs everyone out.
2. Store a password as `kavita_admin_password` (at least 6 characters) and keep a copy in Bitwarden, then log in at https://kavita.ishaat.party as `admin`. Kavita only reads that secret on first setup, so to change the password later, do it in Kavita.

### Suwayomi (manga)
1. Store a password as `suwayomi_admin_password` (make one with `openssl rand -base64 24`) and keep a copy in Bitwarden. To change the password, change the secret.
2. On each device, install Tsumiru from https://tsumiru.app. Under Settings → Connection, set the server to `https://manga.ishaat.party`, choose UI Login and log in as `admin`. For offline reading, set keep rules (e.g. "Keep all unread") for the series you want on the device.

### OpenCloud (files)
1. Store a password as `opencloud_admin_password` (make one with `openssl rand -base64 24`) and keep a copy in Bitwarden, then log in at https://cloud.ishaat.party as `admin`. OpenCloud only reads that secret on first start, so to change the password later, do it in the web UI.

### Readeck (read-later)
1. `readeck_secret_key` signs sessions and app tokens. Make it with `openssl rand -base64 48`. A new key signs everyone out and invalidates app tokens.
2. Store a password as `readeck_password`, then log in at https://later.ishaat.party as `ishaat`. To change the password, change the secret; a change made in the web UI is undone on the next restart.
3. Optional: under Settings → API tokens, make a token for the browser extension or the Android app.

### NutriTrace (nutrition)
1. Store a password as `nutritrace_password` (make one with `openssl rand -base64 24`) and keep a copy in Bitwarden, then log in at https://nutrition.ishaat.party as `ishaat`. NutriTrace only reads that secret on first setup, so to change the password later, do it in the web UI.
2. On the phone, install the Fitbit app (needs sandboxed Google Play) and set up the Charge 6 in it. In the Fitbit app's settings, turn on Health Connect sync and automatic time zone.
3. Install the NutriTrace APK from https://github.com/TraceApps/nutritrace/releases. Connect it to `https://nutrition.ishaat.party`, log in as `ishaat` and grant the Health Connect read permissions it asks for.

### Forgejo (git)
1. Store a password as `forgejo_admin_password`, then log in at https://git.ishaat.party as `ishaat`. To change the password, change the secret; a change made in the web UI is undone on the next restart.
2. Under Settings → SSH/GPG Keys, add your laptop's public key. Then clone with `git clone forgejo@git.ishaat.party:ishaat/<repo>.git`.

### Speedtest Tracker (internet speed)
1. `speedtest_tracker_app_key` encrypts sessions and stored settings. Make it with `echo "base64:$(openssl rand -base64 32)"` (keep the `base64:` prefix) and keep a copy in Bitwarden. A new key signs everyone out and makes stored settings, such as notification credentials, unreadable.
2. Store a password as `speedtest_tracker_admin_password`, then log in at https://speed.ishaat.party as `admin@ishaat.party`. The app only reads that secret the first time it starts, so to change the password later, do it in the web UI.

### Restic (backups)
1. `restic_password` encrypts the backups. Make it with `openssl rand -base64 32` and keep a copy in Bitwarden. Without it, the backups can't be read.
2. Backups go to a USB drive formatted as XFS with the label `backup`. The drive already set up is a 2 TB Seagate. To format a new drive, check that `<disk>` is the USB drive (`lsblk -o NAME,SIZE,TRAN,MODEL`), because this wipes it:
   ```sh
   DISK=/dev/disk/by-id/usb-<disk>
   sudo wipefs -a "$DISK"
   echo 'label: gpt
   type=linux' | sudo sfdisk "$DISK"
   sudo mkfs.xfs -L backup "${DISK}-part1"
   ```
3. Plug the drive in. Then, so you don't wait until 03:30, run the first backup now: `sudo systemctl start restic-backups-local`. When it finishes, `sudo restic-local snapshots` lists the snapshot.
4. Offsite backups go to the Backblaze B2 bucket `nixos-ceres` (already set up). For a new bucket: make it Private with Object Lock off, and under Lifecycle Settings choose "Keep only the last version of the file". Then set its name and endpoint in `modules/services/restic.nix`.
5. Under Application Keys, make a key limited to that bucket with Read and Write access. Store its keyID as `b2_key_id` and its applicationKey as `b2_application_key` with `just secrets`.
6. Run the first offsite backup: `sudo systemctl start restic-backups-b2`. Then `sudo restic-b2 snapshots` lists the snapshot.

### Samba (Finder access to /srv)
1. Store a password as `samba_password` (make one with `openssl rand -base64 24`) and keep a copy in Bitwarden. To change the password, change the secret.
2. On the Mac, in Finder, choose Go → Connect to Server (⌘K), enter `smb://192.168.1.97/srv` and click +, to save it as a favorite. Log in as `nixos` with that password and tick "Remember this password in my keychain". Away from home, turn Tailscale on first.

### ntfy (alert notifications)
1. `ntfy_password_hash` is the bcrypt hash of the phone's ntfy password, not the password itself. Choose a password and save it in Bitwarden, then run `nix shell nixpkgs#ntfy-sh -c ntfy user hash`, enter the password, and store the output (`$2a$...`) with `just secrets`. To change the password, store a new hash.
2. On the phone (Android), install ntfy. Add the server `https://ntfy.ishaat.party`, log in as `ishaat`, and subscribe to the topic `alerts`. Alerts arrive while the phone can reach the server, so keep Tailscale on away from home. Ones you missed arrive when it reconnects.

### Shelly plug (wall power)
1. Set up the Shelly Plug US Gen4 in the Shelly app over Bluetooth and join it to Wi-Fi. Plug the server into it.
2. On the router, reserve `192.168.1.3` for it. If it gets a different IP, update `plugIp` in `modules/services/shelly-plug.nix` and the `shelly-plug` check in `modules/services/gatus.nix`.
3. In the plug's web UI at http://192.168.1.3:
   - Update the firmware.
   - Turn off Cloud, Bluetooth and Matter.
   - Set the power-on default to **On**, so the server comes back after a power cut.
   - Turn on authentication with a password made by `openssl rand -base64 24`. Keep a copy in Bitwarden.
4. Store the same password as `shelly_password` with `just secrets`.

## 5. Check it works

- https://health.ishaat.party: every check should be green.
- https://grafana.ishaat.party: the "Homelab overview" dashboard shows data, including recent journal errors.
- On the host, `curl -d "test from ceres" 127.0.0.1:2586/alerts`: the phone should get the notification.
- On your phone with Wi‑Fi off and Tailscale on, open https://health.ishaat.party.
