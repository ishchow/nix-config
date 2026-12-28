# CrossPoint Sync: reading progress, highlights and stats for e-readers
# (KOSync protocol). https://github.com/crosspoint-reader/crosspoint-sync
# The module comes from the crosspoint-sync flake input (flake.nix).
# Port 8090 stays closed; reach it via https://crosspoint.ishaat.party (caddy.nix).
#
# The sync account is created from config: crosspoint-sync-provision below
# registers `username` with the password from the sops secret
# `crosspoint_sync_password`. It only creates the account. Changing the secret
# later doesn't change the password; do that in the web UI.
#
# Registration has to stay on for that local call to work. Caddy blocks the
# sign-up routes from outside, so nobody else can create an account.
{ config, pkgs, ... }:

let
  cfg = config.services.crosspoint-sync;
  username = "ishaat";
  address = "127.0.0.1";
in
{
  # Encrypts logins stored for connectors (Hardcover, Readwise, ...).
  # Changing it makes those stored logins unreadable.
  sops.secrets.crosspoint_token_enc_key = {
    restartUnits = [ "crosspoint-sync.service" ];
  };
  sops.secrets.crosspoint_sync_password = {
    restartUnits = [ "crosspoint-sync-provision.service" ];
  };

  services.crosspoint-sync = {
    enable = true;
    # The default, 8080, is taken by gatus.
    port = 8090;
    registration = true;
    tokenEncryptionKeyFile = config.sops.secrets.crosspoint_token_enc_key.path;
  };

  # The module also opens the port in the firewall, but with this address
  # nothing outside the host can reach it.
  systemd.services.crosspoint-sync.environment = {
    # The default, `localhost`, may bind IPv6 only.
    LISTEN_ADDRESS = address;
    # HTTPS ends at Caddy; trust its X-Forwarded-* headers.
    TRUST_PROXY = "true";
    # The flake's package doesn't build the web app served at /app/, and
    # without it /account and /progress redirect there and 404. This serves
    # the older server-rendered site instead: sign-in, account and progress.
    LEGACY_WEB = "1";
  };

  systemd.services.crosspoint-sync-provision = {
    description = "Create the crosspoint-sync account";
    after = [ "crosspoint-sync.service" ];
    requires = [ "crosspoint-sync.service" ];
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.coreutils pkgs.curl ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      DynamicUser = true;
      LoadCredential = "password:${config.sops.secrets.crosspoint_sync_password.path}";
    };
    script = ''
      url="http://${address}:${toString cfg.port}"
      for _ in $(seq 30); do
        curl -sf "$url/healthz" >/dev/null && break
        sleep 1
      done

      # KOSync clients send MD5(password), so do the same.
      key=$(tr -d '\n' < "$CREDENTIALS_DIRECTORY/password" | md5sum | cut -d' ' -f1)
      # The body goes in on stdin to keep the key out of the process list.
      code=$(curl -s -o /dev/null -w '%{http_code}' \
        -H 'content-type: application/json' --data-binary @- \
        "$url/users/create" <<EOF
      {"username":"${username}","password":"$key"}
      EOF
      )

      case "$code" in
        201) echo "Created account ${username}" ;;
        402) echo "Account ${username} already exists" ;;
        *) echo "Creating account ${username} failed: HTTP $code" >&2; exit 1 ;;
      esac
    '';
  };
}
