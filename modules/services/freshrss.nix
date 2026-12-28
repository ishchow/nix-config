# FreshRSS: self-hosted RSS reader. https://freshrss.org
# Served by Caddy over php-fpm at https://rss.ishaat.party (TLS set up in caddy.nix).
# The admin login password is the sops secret `freshrss_password`.
{ config, ... }:

{
  sops.secrets.freshrss_password = {
    owner = config.services.freshrss.user;
    restartUnits = [ "freshrss-config.service" ];
  };

  services.freshrss = {
    enable = true;
    webserver = "caddy";
    virtualHost = "rss.ishaat.party";
    baseUrl = "https://rss.ishaat.party";
    defaultUser = "admin";
    passwordFile = config.sops.secrets.freshrss_password.path;
  };
}
