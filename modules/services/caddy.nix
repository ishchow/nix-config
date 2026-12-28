# Caddy: HTTPS reverse proxy for *.ishaat.party. https://caddyserver.com
# Certs come from Let's Encrypt via the Cloudflare DNS-01 challenge.
# The API token lives outside the repo in /var/lib/caddy/cloudflare.env
# (CLOUDFLARE_API_TOKEN=..., mode 600, owner caddy).
{ pkgs, ... }:

{
  # Create the data dir at activation, so the token file can be put there
  # before caddy has ever started (caddy won't start without it).
  # 0755 matches what caddy's StateDirectory sets; the token file itself is 600.
  systemd.tmpfiles.rules = [ "d /var/lib/caddy 0755 caddy caddy -" ];

  services.caddy = {
    enable = true;
    package = pkgs.caddy.withPlugins {
      plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
      hash = "sha256-rpvV/CHi6aqTqJbMtoSDuOUIENkhOdXwbOiXtOkJEmw=";
    };
    openFirewall = true; # 80 and 443
    environmentFile = "/var/lib/caddy/cloudflare.env";

    virtualHosts."ishaat.party".extraConfig = ''
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }

      handle /ping {
        respond "pong"
      }

      handle {
        abort
      }
    '';

    # One wildcard cert; route each subdomain with a host matcher.
    virtualHosts."*.ishaat.party".extraConfig = ''
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }

      @health host health.ishaat.party
      handle @health {
        reverse_proxy localhost:8080
      }

      # Fallback for otherwise unhandled domains
      handle {
        abort
      }
    '';
  };
}
