# ntfy: push notifications for alerts from Gatus (gatus.nix) and Grafana
# (grafana.nix). https://ntfy.sh
# Port 2586 stays closed; the phone reaches it via https://ntfy.ishaat.party
# (caddy.nix), on the LAN or over Tailscale.
#
# Everything goes to one topic, `alerts`, at default priority: a normal
# notification, never anything that gets through Do Not Disturb.
#
# Access: nothing is allowed unless listed.
# - Anyone may publish to `alerts` (write-only), so Gatus and Grafana post to
#   127.0.0.1:2586 without a token. Caddy refuses publishing from outside,
#   so in practice only services on this host can post.
# - The user `ishaat` (the phone) may read `alerts`. Its bcrypt hash is the
#   sops secret `ntfy_password_hash`; the password itself is only in
#   Bitwarden.
{ config, ... }:

let
  address = "127.0.0.1:2586";
in
{
  sops.secrets.ntfy_password_hash = { };
  # Read by systemd (as root) before ntfy's dynamic user starts.
  sops.templates."ntfy.env" = {
    content = "NTFY_AUTH_USERS=ishaat:${config.sops.placeholder.ntfy_password_hash}:user";
    restartUnits = [ "ntfy-sh.service" ];
  };

  services.ntfy-sh = {
    enable = true;
    environmentFile = config.sops.templates."ntfy.env".path;
    settings = {
      base-url = "https://ntfy.ishaat.party";
      listen-http = address;
      # Caddy sets X-Forwarded-For; use it for per-client rate limits.
      behind-proxy = true;
      auth-default-access = "deny-all";
      auth-access = [
        "*:alerts:wo"
        "ishaat:alerts:ro"
      ];
      enable-signup = false;
      enable-login = true;
    };
  };
}
