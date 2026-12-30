# Speedtest Tracker: scheduled internet speed tests with history.
# https://github.com/alexjustesen/speedtest-tracker
# Served by Caddy over php-fpm at https://speed.ishaat.party (TLS set up in
# caddy.nix). Tests use Ookla's speedtest CLI (unfree, allowed in common.nix).
#
# Secrets (sops):
# - `speedtest_tracker_app_key`: Laravel's APP_KEY, which encrypts sessions
#   and stored settings.
# - `speedtest_tracker_admin_password`: on first start (empty database) the
#   app creates the admin `admin@ishaat.party` with this password. It's only
#   read then; change the password later in the web UI.
#
# Data lives in SQLite under /var/lib/speedtest-tracker. restic.nix stops the
# app during backups.
{ config, ... }:

let
  cfg = config.services.speedtest-tracker;
  host = "speed.ishaat.party";
in
{
  sops.secrets.speedtest_tracker_app_key = {
    owner = cfg.user;
    restartUnits = [ "speedtest-tracker-setup.service" ];
  };
  sops.secrets.speedtest_tracker_admin_password = {
    owner = cfg.user;
  };

  services.speedtest-tracker = {
    enable = true;
    virtualHost = host; # APP_URL becomes https://speed.ishaat.party
    # The php-fpm socket is owned by this group, so Caddy can connect to it.
    group = config.services.caddy.group;
    settings = {
      APP_KEY_FILE = config.sops.secrets.speedtest_tracker_app_key.path;
      APP_TIMEZONE = config.time.timeZone;
      DISPLAY_TIMEZONE = config.time.timeZone;
      ADMIN_EMAIL = "admin@ishaat.party";
      ADMIN_PASSWORD_FILE = config.sops.secrets.speedtest_tracker_admin_password.path;
      # Run a test every 6 hours, at :15 so it stays clear of the nightly
      # backups (03:30, 04:30), which stop the app.
      SPEEDTEST_SCHEDULE = "15 */6 * * *";
    };
  };

  services.caddy.virtualHosts.${host}.extraConfig = ''
    root * ${cfg.package}/public
    php_fastcgi unix/${config.services.phpfpm.pools.speedtest-tracker.socket}
    file_server
  '';
}
