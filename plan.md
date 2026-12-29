# Plan: add Actual Budget to ceres (replace YNAB)

Status: not started. Kept here for later.

## Context
The goal is to drop the YNAB subscription and self-host Actual Budget (https://actualbudget.org). Usage is a weekly or monthly review with no manual entry, so bank import matters. The disk is not encrypted, so budget data shouldn't sit on it as plaintext. Actual's built-in end-to-end encryption (set up in the app, not in Nix) solves this: budget files on the server are encrypted, and the key never reaches the server. The host is reachable only from the LAN and the tailnet: DNS points to 192.168.1.97, and no ports are forwarded.

Known gaps to keep in mind:
- The SimpleFIN access token is stored in `server-files/account.sqlite` without encryption. It gives read-only bank access and can be revoked at SimpleFIN.
- The browser's local copy of the budget is not encrypted. Its safety depends on the client device's disk encryption.
- Nothing backs up `/var/lib` yet.
- Before cancelling YNAB, confirm SimpleFIN supports your banks and run both apps side by side for a month.

## Changes
1. **New `modules/services/actual.nix`**, using the upstream `services.actual` module (nixpkgs `nixos/modules/services/web-apps/actual.nix`):
   - `settings.hostname = "127.0.0.1"` and `settings.port = 5006`. The default port is 3000, which Grafana already uses.
   - Keep `openFirewall = false`. Caddy handles access.
   - The upstream module already sets DynamicUser, state in `/var/lib/actual` with mode 0700, and UMask 0077.
   - Header comment covering: what it is, the URL, the fact that budget files are E2E-encrypted client-side, and the fact that the SimpleFIN token is not encrypted.
   - Server password: check whether actual-server can bootstrap a password from env or config (follow the readeck/sops pattern if it can). If it can't, the password is set on first visit, and that step goes in BOOTSTRAP.md.
2. **`modules/services/caddy.nix`**: add an `@budget host budget.ishaat.party` handler that does `reverse_proxy 127.0.0.1:5006`.
3. **`hosts/ceres/default.nix`**: import `../../modules/services/actual.nix`.
4. **`modules/services/gatus.nix`**: add an endpoint for `http://127.0.0.1:5006/health` with `[STATUS] == 200`. Confirm the path exists first.
5. **`BOOTSTRAP.md`**: add only the manual steps:
   - Set the server password, if config can't.
   - Import from YNAB: Actual's nYNAB importer, using a YNAB export.
   - Turn on E2E encryption in Settings and store the encryption password in Bitwarden.
   - Bank sync: create a SimpleFIN Bridge account (about $15/yr), then paste the setup token into Actual.

## Verification
- `git add modules/services/actual.nix`, then `just check` and `just build`.
- Check `./result` for any plaintext secret. Only placeholders should appear.
- After `just switch`: open https://budget.ishaat.party, check that the gatus endpoint is green, enable encryption, and confirm the files in `/var/lib/actual/user-files` are encrypted blobs. With sudo, `strings` on them should show no payee names.
