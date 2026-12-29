# Manga on ceres: Komga + rsync of Tachiyomi/local

> **Status: shelved (2026-12-28).** Reviewed and found sound, but not executed:
> - **Offline reading gets worse.** Mihon's local source keeps everything readable offline (e.g. on a plane). With Komga, anything not explicitly downloaded ahead of time isn't. Mihon can auto-download new chapters, but the existing library would need a one-time bulk download. At that point the tablet holds the same files as now, with a server in the middle.
> - **The library is small.** For one reading device and a small collection, the payoff (no manual copying, progress sync across devices, web reader) doesn't justify another service: a JVM app, a secret, a provision script and a gatus check.
> - **The real pain doesn't need Komga.** Manga bloating `/srv/books` is fixed on the Mac alone: keep manga out of the main calibre library (a separate DeDRM-only library, or delete it after conversion), and the next `--delete` rsync shrinks `/srv/books`.
>
> Revisit if the manga library grows a lot, a second reading device comes into play, or copying to the tablet becomes a chore. The plan below is still valid as written; recheck the Komga API details (step 3 of provisioning) against the current version.

> For the agent that picks this up: follow `AGENTS.md`. When you're done, delete this file (see Verification, step 4).

## Context
Right now manga sits in the main calibre library next to the books. Calibre is only used there for DeDRM and conversion to zip, but every rsync of `/srv/books` still drags along ~150–190 MB volumes. On top of that, the converted zips get copied to the tablet by hand for Mihon's local source.

Decided with the user:
- **Komga** serves manga from `/srv/manga`. Mihon reads it through the Komga extension, which streams pages or downloads them for offline reading, and Komga doubles as a Mihon tracker that syncs reading progress. No more copying to the tablet.
- **rsync from the Mac**: push only `OneDrive-Personal/Tachiyomi/local` to `/srv/manga`. Manga leaves the main calibre library, either by moving to a separate calibre library used only for DeDRM or by deleting it once converted. `/srv/books` shrinks on the next `--delete` rsync.
- The existing `Series/Volume N.zip` + `cover.jpg` layout works in Komga as-is. Komga reads `cover.jpg` as the series poster and ignores the series-level `ComicInfo.xml`, which does no harm.

## Changes

### New: `modules/services/komga.nix`
Follow `navidrome.nix` (for `/srv`) and `crosspoint-sync.nix` (for provisioning).
- `services.komga.enable = true`. `settings.server.port = 25600`, because 8080 is gatus's. `settings.server.address = "127.0.0.1"`. No `openFirewall`.
- `systemd.tmpfiles.settings.komgaDirs."/srv/manga".d`, with mode `0755`, user `nixos` and group `users`.
- `sops.secrets.komga_admin_password` with `restartUnits = [ "komga-provision.service" ]`.
- `systemd.services.komga-provision`, a oneshot with the same shape as `crosspoint-sync-provision` (`DynamicUser`, `LoadCredential`, curl, wait for health):
  1. Wait for `GET /actuator/health` to return 200.
  2. Claim the server with `POST /api/v1/claim`, sending the `X-Komga-Email` and `X-Komga-Password` headers. A 200 means claimed and a 400 means already claimed; both count as OK. The email is a fixed login such as `ishaat@ishaat.party`, set in a `let` binding. Komga needs an email-shaped login.
  3. Create the library if it's missing. With basic auth, `GET /api/v1/libraries`. If no library has root `/srv/manga`, `POST /api/v1/libraries` with `{"name":"Manga","root":"/srv/manga","scanInterval":"HOURLY", "importLocalArtwork": true}` plus any fields the DTO requires; check these against the Komga 1.30 API when implementing. Send the password through curl's `--config`/stdin rather than argv, so it stays out of the process list, as crosspoint does.
  - Comment that, like crosspoint, it only creates the account. Changing the secret later doesn't change the password.

### `hosts/ceres/default.nix`
Add `../../modules/services/komga.nix` to `imports`.

### `modules/services/caddy.nix`
In the `*.ishaat.party` block, add `@manga host manga.ishaat.party` that does `reverse_proxy 127.0.0.1:25600`. The wildcard DNS and cert already cover it.

### `modules/services/gatus.nix`
Add a `komga` endpoint: `http://127.0.0.1:25600/actuator/health` with `[STATUS] == 200`.

### `modules/services/homepage-dashboard.nix`
Add a `Komga` entry: icon `komga.png`, `https://manga.ishaat.party`, description "Manga library".

### Docs
- `README.md`: add a "Copying manga" section modelled on "Copying books". It covers rsync of `~/Library/CloudStorage/OneDrive-Personal/Tachiyomi/local/` to `nixos@ceres:/srv/manga/` (with `--delete` and `--exclude='.DS_Store'`), the same ssh `chmod` step, and setting that folder to "Always Keep on This Device". It also says Komga rescans hourly, or use "Scan library files" in the web UI to see new volumes right away. Add a short note on keeping manga out of the main calibre library: a separate calibre library for DeDRM, then remove the manga from it. It's fine to leave the existing `Books` rsync as is, since `--delete` then drops the manga from `/srv/books`.
- `BOOTSTRAP.md`:
  - Add Komga to the list of services that need secrets.
  - Under secrets, note that `komga_admin_password` is set with `just secrets`, in the same style as the other admin passwords.
  - Add a "Komga (manga)" section under Logins: run the manga rsync from README. In Mihon, add the keiyoushi extension repo, install the Komga extension, and set the address to `https://manga.ishaat.party` with the email and the secret password. Optionally enable Komga under Settings → Tracking.
  - Don't describe the claiming or library creation that config does.

## Verification
1. `git add modules/services/komga.nix`, then `just check` and `just build`.
2. `grep -r` in `./result` for the secret placeholder: only `<SOPS:...:PLACEHOLDER>` may appear and no plaintext. The provision script reads the credential at runtime.
3. Check `result/etc/...` for the generated `application.yml` and the caddy config to confirm port 25600 and the 127.0.0.1 bind.
4. Once steps 1–3 pass, delete this plan with `git rm plan.md`, and say so in the summary. Don't commit without the user's signoff.
5. After the user runs `just switch`: `systemctl status komga komga-provision`. The gatus check for komga turns green, and `https://manga.ishaat.party` lets you log in and shows the Manga library. After the rsync and a scan, Yona of the Dawn appears with its cover, and Mihon's Komga source lists it.
