# NutriTrace: fitness and nutrition tracker. Food diary, plus steps, sleep,
# heart rate and weight that its Android app reads from Health Connect (where
# the Fitbit app writes them) and pushes here. https://traceapps.github.io/docs/
# Port 3010 stays closed; reach it via https://nutrition.ishaat.party (caddy.nix).
#
# Runs upstream's container under Podman, as the unprivileged `nutritrace`
# user (uid/gid 3010). The image is fetched into the Nix store at build time
# (pinned by digest), so nothing is pulled when the service starts. Upstream
# only tags `latest`, so the version lives in finalImageTag. To update, find
# the new digest and hash with:
#   nix run nixpkgs#nix-prefetch-docker -- --image-name ghcr.io/traceapps/nutritrace \
#     --image-tag latest --os linux --arch amd64
# and set imageDigest, hash and finalImageTag (the release it is) below.
#
# State lives in /var/lib/nutritrace: the SQLite database in db/ and photos in
# uploads/. NutriTrace makes its own session secret (db/session-secret.key),
# which also encrypts stored tokens, so it's backed up with the database.
#
# The `ishaat` account is created from config: nutritrace-account registers it
# with the password from the sops secret `nutritrace_password` while the app
# has no users yet (the first account is the admin). After that, registering
# needs an admin, and Caddy blocks it from outside anyway. The secret is only
# read on first setup, so change the password in the web UI later.
{ config, lib, pkgs, ... }:

let
  id = 3010;
  port = 3010;
  dataDir = "/var/lib/nutritrace";
  url = "http://127.0.0.1:${toString port}";
  username = "ishaat";
in
{
  users.users.nutritrace = {
    uid = id;
    group = "nutritrace";
    isSystemUser = true;
  };
  users.groups.nutritrace.gid = id;

  systemd.tmpfiles.settings.nutritrace = lib.genAttrs
    [ dataDir "${dataDir}/db" "${dataDir}/uploads" ]
    (_: {
      d = {
        mode = "0700";
        user = "nutritrace";
        group = "nutritrace";
      };
    });

  virtualisation.oci-containers.backend = "podman";
  virtualisation.oci-containers.containers.nutritrace = rec {
    imageFile = pkgs.dockerTools.pullImage {
      imageName = "ghcr.io/traceapps/nutritrace";
      imageDigest = "sha256:23f7541ef20a6ff83b8a3dc7ca3715821635e9a0c5c7ba92c5a931e5d17c2e2c";
      hash = "sha256-eZ6iQHhoaCHcNS5Km0FskuxjTVyiXYgrFzufKSMxG/M=";
      finalImageTag = "v1.5.1";
      os = "linux";
      arch = "amd64";
    };
    image = "${imageFile.imageName}:${imageFile.imageTag}";
    user = "${toString id}:${toString id}";
    ports = [ "127.0.0.1:${toString port}:3001" ];
    volumes = [
      "${dataDir}/db:/data/db"
      "${dataDir}/uploads:/data/uploads"
    ];
    environment = {
      DB_PATH = "/data/db/nutritrace.db";
      UPLOADS_PATH = "/data/uploads";
      PUBLIC_URL = "https://nutrition.ishaat.party";
      TZ = config.time.timeZone;
    };
  };

  sops.secrets.nutritrace_password = { };

  systemd.services.nutritrace-account = {
    description = "Create the NutriTrace account";
    after = [ "podman-nutritrace.service" ];
    requires = [ "podman-nutritrace.service" ];
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.curl pkgs.jq ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      DynamicUser = true;
      LoadCredential = "password:${config.sops.secrets.nutritrace_password.path}";
    };
    script = ''
      # Wait up to 2 minutes for the app to answer.
      for _ in $(seq 60); do
        health=$(curl -sf ${url}/api/health) && break
        sleep 2
      done
      if [ -z "''${health:-}" ]; then
        echo "NutriTrace didn't answer on ${url}" >&2
        exit 1
      fi
      if [ "$(echo "$health" | jq -r '.setup_required // false')" != true ]; then
        echo "NutriTrace already has an account"
        exit 0
      fi
      # The JSON goes on stdin, which keeps the password out of the process list.
      jq -n --arg u ${username} --rawfile p "$CREDENTIALS_DIRECTORY/password" \
        '{username: $u, password: ($p | rtrimstr("\n"))}' \
        | curl -sf -o /dev/null -H 'Content-Type: application/json' \
            --data @- ${url}/api/auth/register
      echo "Created NutriTrace account ${username}"
    '';
  };
}
