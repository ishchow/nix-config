# Forgejo: git forge (repos, issues, pull mirrors). https://forgejo.org
# Port 3001 stays closed; reach it via https://git.ishaat.party (caddy.nix).
# Git over SSH goes through the host's OpenSSH on port 22:
#   git clone forgejo@git.ishaat.party:ishaat/<repo>.git
# using a key added under Settings → SSH/GPG Keys.
#
# Data (SQLite database, repos) lives in /var/lib/forgejo. The module creates
# its own internal secrets (SECRET_KEY, INTERNAL_TOKEN, JWT) there on first
# start, so they need no sops secrets.
#
# Sign-up is off. The `ishaat` admin account is created from config on every
# start, after migrations: it's created if missing, otherwise its password is
# reset to the sops secret `forgejo_admin_password`. Change the password with
# `just secrets`, not in the web UI. The forgejo CLI only takes the password
# as an argument, so it's briefly visible in the process list while the
# service starts.
{ config, lib, pkgs, ... }:

let
  cfg = config.services.forgejo;
  exe = lib.getExe cfg.package;
  username = "ishaat";
in
{
  sops.secrets.forgejo_admin_password = {
    restartUnits = [ "forgejo.service" ];
  };

  services.forgejo = {
    enable = true;
    database.type = "sqlite3";
    settings = {
      server = {
        DOMAIN = "git.ishaat.party";
        ROOT_URL = "https://git.ishaat.party/";
        HTTP_ADDR = "127.0.0.1";
        HTTP_PORT = 3001; # 3000 is Grafana
        SSH_DOMAIN = "git.ishaat.party";
      };
      service.DISABLE_REGISTRATION = true;
      session.COOKIE_SECURE = true;
      # /metrics, scraped by Prometheus (prometheus.nix). Caddy blocks it
      # from outside.
      metrics.ENABLED = true;
    };
  };

  systemd.services.forgejo = {
    serviceConfig.LoadCredential = [
      "admin_password:${config.sops.secrets.forgejo_admin_password.path}"
    ];
    # Runs after the module's pre-start (config, migrations).
    preStart = lib.mkAfter ''
      pw=$(cat "$CREDENTIALS_DIRECTORY/admin_password")
      if ${exe} admin user list --admin | ${lib.getExe pkgs.gawk} 'NR > 1 { print $2 }' | grep -qx ${username}; then
        ${exe} admin user change-password --username ${username} \
          --password "$pw" --must-change-password=false
      else
        ${exe} admin user create --admin --username ${username} \
          --email ${username}@${cfg.settings.server.DOMAIN} \
          --password "$pw" --must-change-password=false
      fi
    '';
  };
}
