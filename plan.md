# Plan: Immich photo library on ceres

## Context
The user has a large photo and video collection on OneDrive and wants it self-hosted. OpenCloud (already running) is a file store and keeps uploads in its own internal format. Immich is a proper photo library: timeline, map, face recognition, CLIP search ("dog on beach"), duplicate review, video transcoding, and a phone app that backs up the camera roll automatically (replacing OneDrive camera upload). Photos go to Immich. OpenCloud stays for documents and other files.

OneDrive is only temporary, a holding area while the user culls. Once everything is in Immich and backed up, ceres and the restic backups are the only copies.

ceres: Ryzen 5 PRO 2400GE (4 cores/8 threads, Vega iGPU), 30 GB RAM, 3.7 TB NVMe with about 3.6 TB free. The backup USB drive is 2 TB. Pinned nixpkgs has `services.immich` (Immich 3.4.3, default port 2283, which is free here). PostgreSQL isn't running yet; the Immich module sets it up, including the vector extension.

## Storage: one Immich-managed library
All photos and videos live in Immich's own storage under `/var/lib/immich`. There's no `/srv/photos` and no external library.
- The old collection is bulk-imported from the Mac with the Immich CLI (`immich upload --recursive`), which skips files Immich already has.
- Phone backups from the app land in the same place.
- Everything can be deleted from the web UI or app. Deleted items go to Immich's trash first, which empties after 30 days by default.
- The storage template is on, so files are saved as `library/<user>/YYYY/MM/<filename>`, readable folders rather than random names. They stay easy to browse or move elsewhere later. Nobody adds or deletes files there by hand; Immich owns the folder.
- This follows the `/var/lib/<service>` rule in AGENTS.md: the content is tied to Immich, not shared between services.

## Curating the collection first (on the Mac, by hand; not part of the repo)
1. Download everything from OneDrive to the Mac, ideally onto an external SSD. In Finder, set the folder to "Always Keep on This Device" so the files are real, not cloud placeholders.
2. Remove exact duplicates with Czkawka/Krokiet (or `fclones`).
3. Cull: either in digiKam first (pick/reject flags, ratings, "Find Duplicates" by how photos look; set metadata to write to XMP sidecars, not the originals), or after upload in Immich using its duplicate review screen and trash.
4. Watch for Live Photos (`.HEIC` + `.MOV` pairs with the same name). Don't delete the `.MOV` half as a "duplicate". Immich pairs them itself on upload.
5. Delete from OneDrive only after the upload is done, a nightly backup has run to both repositories, and its restore test has passed.

## Changes

### 1. `modules/services/immich.nix` (new)
- `services.immich`: `enable = true`, `host = "127.0.0.1"`, `port = 2283`, and the firewall stays closed. Keep the default `mediaLocation` (`/var/lib/immich`). Machine learning stays on (the default) and runs on the CPU.
- `services.immich.settings`:
  - `server.externalDomain = "https://photos.ishaat.party"` so share links are correct.
  - `storageTemplate.enabled = true` and `storageTemplate.template = "{{y}}/{{MM}}/{{filename}}"`.
  - Leave the rest at the defaults. Note in a comment that once `settings` is set, the admin UI can't change those options any more. Check the key names against the 3.4.3 config schema.
- Admin account from config, using a oneshot `immich-setup` (after `immich-server`, waiting until `/api/server/ping` answers):
  - Sops secret `immich_admin_password`.
  - `POST /api/auth/admin-sign-up` with a placeholder email such as `ishaat@ishaat.party` (only a login name; never the user's real email). This only works while no admin exists, so it's a no-op after the first run.
  - Before building on it, check the endpoint and request body against the 3.4.3 API (the package's OpenAPI spec). If it gets fragile, fall back to creating the admin by hand in the web UI and document that in BOOTSTRAP.md.
  - Comment: the password is only applied when the account is created, so changing it later is done in the UI.
- Header comment in the existing style: what it is, the port stays closed, the single library and storage template, and that the first import is slow (face detection, CLIP and video transcoding on the CPU can take hours or days for a big library, after which new photos are handled as they arrive).
- Later, optional: VAAPI transcoding on the Vega iGPU (`accelerationDevices = [ "/dev/dri/renderD128" ]` plus the setting in Immich). Leave it out of the first version.

### 2. `modules/services/caddy.nix`
Add to the `*.ishaat.party` block:
```
# Immich (immich.nix)
@photos host photos.ishaat.party
handle @photos {
  reverse_proxy 127.0.0.1:2283
}
```
Caddy has no request body limit by default, so large video uploads work.

### 3. `modules/services/gatus.nix`
Add an endpoint `immich` → `http://localhost:2283/api/server/ping`, matching `[STATUS] == 200`.

### 4. `modules/services/homepage-dashboard.nix`
Add an "Immich" tile (`icon = "immich.png"`, href `https://photos.ishaat.party`, "Photos and videos").

### 5. `hosts/ceres/default.nix`
Add `../../modules/services/immich.nix` to `imports`, keeping alphabetical order.

### 6. `modules/services/restic.nix`: backups
These are the only copies once OneDrive is cleared, so this part matters most.
- `/var/lib/immich` is already covered by the `/var/lib` path.
- Postgres: the database files under `/var/lib/postgresql` change while it runs, so a file copy isn't consistent. Add `"postgresql.service"` and the Immich units to the list stopped during a backup (rename `sqliteServices` to something like `stoppedServices` and update its comment). Stopping the whole thing fits the existing pattern and avoids a separate `pg_dump` step. The database holds albums, faces, favorites and the trash; the files alone don't.
- Exclude what Immich regenerates: `/var/lib/immich/thumbs` and `/var/lib/immich/encoded-video`. Check where the machine-learning model cache lives (probably `/var/cache/immich`, outside the backed-up paths; if it's under `/var/lib`, exclude it too). Keep `library`, `upload` and `profile`: the photos themselves live there.
- Update the header comment ("What's backed up") to mention Immich and that its thumbnails and transcodes are left out.
- Capacity: the backup drive is 2 TB. The existing "data over 85% of the drive" alert warns if the photo library pushes it past that. Check the curated library's size before the bulk upload. B2 costs scale with the library size.

### 7. `BOOTSTRAP.md`
Only the manual steps:
- `just secrets`: add `immich_admin_password`, made with `openssl rand -base64 24`, and keep a copy in Bitwarden.
- Bulk upload from the Mac: in the web UI, create an API key (Account Settings → API Keys). Then run `npx @immich/cli login https://photos.ishaat.party <key>` and `npx @immich/cli upload --recursive <folder>` (or `brew install immich-cli` if available). Check the CLI's exact package and command names when writing this.
- On the phone: install the Immich app, set the server to `https://photos.ishaat.party`, log in, and turn on backup. Then turn off OneDrive camera upload.
- If the oneshot fallback is needed: create the admin account in the web UI.

Leave the "delete from OneDrive" step out of BOOTSTRAP.md. It's a one-time migration, so it goes in chat.

## Verification
1. `git add` the new file, then `just check` and `just build`.
2. Confirm in `./result` that only `<SOPS:...:PLACEHOLDER>` appears for the admin password.
3. Confirm the restic excludes and stop list in the generated units.
4. Tell the user to: add the secret, run `just switch`, check `systemctl status immich-setup`, log in at https://photos.ishaat.party, upload a small test folder with the CLI, and check that the files land under `/var/lib/immich/library/<user>/YYYY/MM/`.
5. Check that Gatus shows `immich` green.
6. After the next nightly backup, check that it finished, that the restore test passed, and that the backed-up size in Grafana matches the source size.
