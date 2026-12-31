# Immich: photo and video library with phone backup, face recognition and
# search by content. https://immich.app
# Port 2283 stays closed; reach it via https://photos.ishaat.party (caddy.nix).
#
# All photos live in Immich's own storage, /var/lib/immich: phone backups
# from the app and the old collection bulk-uploaded with the Immich CLI.
# There's no external library, so everything can be deleted from the app;
# deleted items sit in Immich's trash for 30 days first. The storage template
# saves originals as library/admin/YYYY/MM/<filename> ("admin" is the admin
# account's storage label), so the files stay readable without Immich. Don't
# add or delete files there by hand.
#
# The module also runs PostgreSQL (with the vector extensions), Redis, and
# immich-machine-learning, which does face detection and CLIP search on the
# CPU. Its models are downloaded into /var/cache/immich on first use. The
# first import is slow: faces, CLIP and video transcoding for a big library
# can take hours. New photos are handled as they arrive.
#
# Backups (restic.nix): /var/lib/immich holds the originals and Immich's own
# nightly database dumps (backups/, at 02:00, last 14 kept). restic also
# stops Immich and PostgreSQL during each run, so the database files it
# copies are consistent. Thumbnails and transcoded videos are left out;
# Immich regenerates them.
#
# Because `settings` is set, Immich writes them to a config file and the
# admin UI's system settings become read-only. Change them here instead.
#
# immich-setup creates the admin account `ishaat@ishaat.party` (a login
# name, not a real mailbox) with the password from the sops secret
# `immich_admin_password`. It does nothing once an admin exists, so the
# secret only counts on first setup; change the password in Immich after
# that.
{ config, lib, pkgs, ... }:

let
  cfg = config.services.immich;
  api = "http://127.0.0.1:${toString cfg.port}/api";
  curl = "${lib.getExe pkgs.curl} -sS";
  jq = lib.getExe pkgs.jq;

  setup = pkgs.writeShellScript "immich-setup" ''
    set -euo pipefail

    for _ in $(seq 90); do
      ${curl} -f -o /dev/null ${api}/server/ping 2>/dev/null && break
      sleep 2
    done

    # isInitialized is true once an admin exists.
    initialized=$(${curl} -f ${api}/server/config | ${jq} -r .isInitialized)
    [ "$initialized" = false ] || exit 0

    # The body goes through stdin, so the password never shows up in the
    # process list.
    ${jq} -n --rawfile pw "$CREDENTIALS_DIRECTORY/admin_password" \
      '{email: "ishaat@ishaat.party", name: "ishaat", password: ($pw | rtrimstr("\n"))}' \
      | ${curl} -f -o /dev/null -H 'Content-Type: application/json' -d @- \
          ${api}/auth/admin-sign-up
    echo "Created admin account"
  '';
in
{
  sops.secrets.immich_admin_password = { };

  services.immich = {
    enable = true;
    host = "127.0.0.1";
    port = 2283;
    settings = {
      server.externalDomain = "https://photos.ishaat.party";
      storageTemplate = {
        enabled = true;
        template = "{{y}}/{{MM}}/{{filename}}";
      };
    };
  };

  systemd.services.immich-setup = {
    description = "Create Immich's admin account";
    after = [ "immich-server.service" ];
    requires = [ "immich-server.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = setup;
      DynamicUser = true;
      LoadCredential = "admin_password:${config.sops.secrets.immich_admin_password.path}";
    };
  };
}
