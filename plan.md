# OpenCloud on ceres + one-time copy of OneDrive Documents

## Context
The user wants to try OpenCloud as a home for the documents in `~/Library/CloudStorage/OneDrive-Personal/Documents` on the Mac. The copy is one-time: OneDrive stays as it is for now, and new documents are rare. OpenCloud isn't set up yet, so step 1 adds it. Step 2 copies the files.

OpenCloud 2.0+ (including production 7.2.x) uses the **posix** storage driver by default. Files are stored as a normal tree with their real names, and metadata is kept in xattrs. In the default (non-collaborative) mode, OpenCloud scans the tree at startup and picks up files added while it was stopped. The files must be owned by the `opencloud` user. That makes an rsync-style copy possible: stage, stop, move in, chown, start. Docs: https://docs.opencloud.eu/docs/7.2/admin/configuration/storage/storage-posix

The data stays in `/var/lib/opencloud` (`storage/users/...`), not `/srv`. OpenCloud owns and manages that tree (spaces, xattrs, owned by `opencloud`), so it is service state, as AGENTS.md describes. It's already covered by restic's `/var/lib` path.

## Changes

1. **`modules/services/opencloud.nix`** (new):
   - `services.opencloud`: `enable`, `package = pkgs.opencloud` (rolling, 9.1.0; see "Version choice" below), `url = "https://cloud.ishaat.party"`, `address = "127.0.0.1"`, `port = 9200`.
   - `environment`: keep `OC_INSECURE = "true"` (setting `environment` replaces the module's default, so restate it). Set `PROXY_TLS = "false"` because Caddy terminates TLS. Set `WEB_HTTP_ADDR = "127.0.0.1:9101"`, because OpenCloud's internal web service uses 9100 by default, which node-exporter already holds (`modules/services/prometheus.nix:39`).
   - Admin password: `sops.secrets.opencloud_admin_password`, rendered with `sops.templates."opencloud.env"` (`IDM_ADMIN_PASSWORD=${config.sops.placeholder.opencloud_admin_password}`, `owner = "opencloud"`, `restartUnits = [ "opencloud.service" ]`), then `environmentFile` points at it. This follows the pattern in `modules/services/caddy.nix`. The comments should say it only takes effect on first init, and that the password is changed in the UI after that.
   - Header comments in the style of `kavita.nix`: port closed, reached via Caddy; the posix storage layout; the "stop before editing the tree directly" rule; where `/etc/opencloud/opencloud.yaml` comes from.
2. **`modules/services/caddy.nix`**: add an `@cloud host cloud.ishaat.party` → `reverse_proxy 127.0.0.1:9200` block in the wildcard site.
3. **`modules/services/gatus.nix`**: add an `opencloud` endpoint at `http://127.0.0.1:9200/status.php` with `[STATUS] == 200`. Check it with curl after the switch; if it doesn't return 200, use another unauthenticated path.
4. **`modules/services/homepage-dashboard.nix`**: add an OpenCloud tile (`https://cloud.ishaat.party`, "Files"), next to the others.
5. **`modules/services/restic.nix`**: add `/etc/opencloud` to `paths`. `opencloud-init-config` generates `opencloud.yaml` there, with JWT, machine-auth and IDM secrets. A restore of `/var/lib/opencloud` without that file won't work. Update the "What's backed up" comment.
6. **`hosts/ceres/default.nix`**: import `../../modules/services/opencloud.nix`.
7. **`BOOTSTRAP.md`**: add an "OpenCloud (files)" section. Step 1: make `opencloud_admin_password` (`openssl rand -base64 24`), store it with `just secrets` and keep a copy in Bitwarden. Step 2: log in at https://cloud.ishaat.party as `admin`; the secret only counts on first start, so change the password in the UI after that. Add the secret to the checklist table if the other secrets are listed there.
8. `git add`, `just check`, `just build`. Then grep `./result` and the template to confirm only the `<SOPS:...:PLACEHOLDER>` value shows up.

## One-time copy (in chat only, not in README/BOOTSTRAP, per memory)
After `just switch` and logging in once as `admin` (the first login creates the personal space):
1. On the Mac, set the OneDrive `Documents` folder to **Always Keep on This Device**. Then copy it into a staging folder:
   `rsync -avh --progress --exclude='.DS_Store' ~/Library/CloudStorage/OneDrive-Personal/Documents/ nixos@ceres:/home/nixos/documents-import/`
2. On ceres, find the personal space: `sudo ls /var/lib/opencloud/storage/users/users/` (one folder per user id; check the exact path on the live system).
3. `sudo systemctl stop opencloud`, then `sudo cp -a /home/nixos/documents-import/. <space>/Documents/` and `sudo chown -R opencloud:opencloud <space>/Documents`, then `sudo systemctl start opencloud`. The startup scan indexes the files.
4. Check the files in the web UI, then `rm -rf /home/nixos/documents-import`.

## Verification
- `just check` and `just build` pass, and no secret value is in `./result`.
- After the user runs `just switch`: `systemctl status opencloud` is active, `curl -s -o /dev/null -w '%{http_code}' 127.0.0.1:9200/status.php` returns 200, the Gatus `opencloud` check is green, and https://cloud.ishaat.party shows the login page.
- After the copy: the files show up under Personal → Documents in the web UI, and search finds a known file name.

## Version choice: rolling (`pkgs.opencloud`, 9.1.0), decided
- Upstream Production releases need a paid subscription from April 2027, and the user won't pay for one. nixpkgs' `opencloud-production` (7.2.5) would fall behind, and moving it to 9.1 takes manual upgrade steps.
- 9.x search uses about 10x less memory (about 120 MB instead of 1.1 GB per 100k files), which matters on ceres.
- 9.1.0 is the base of upstream's current Production line (9.1.1), so it's a sound place to start.
- Trade-offs accepted: you can't downgrade, and rolling releases get less QA. Upgrades only happen on `just update`, so read OpenCloud's release notes before updating nixpkgs. The module comment should say this.
