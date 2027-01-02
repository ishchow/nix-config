# Caddy: HTTPS reverse proxy for *.ishaat.party. https://caddyserver.com
# Certs come from Let's Encrypt via the Cloudflare DNS-01 challenge.
# The API token is the sops secret `cloudflare_api_token` (secrets/secrets.yaml),
# rendered into an env file that only caddy can read.
{ config, pkgs, ... }:

{
  sops.secrets.cloudflare_api_token = { };
  sops.templates."caddy.env" = {
    content = "CLOUDFLARE_API_TOKEN=${config.sops.placeholder.cloudflare_api_token}";
    owner = "caddy";
    restartUnits = [ "caddy.service" ];
  };

  services.caddy = {
    enable = true;
    package = pkgs.caddy.withPlugins {
      plugins = [ "github.com/caddy-dns/cloudflare@v0.2.4" ];
      hash = "sha256-rpvV/CHi6aqTqJbMtoSDuOUIENkhOdXwbOiXtOkJEmw=";
    };
    openFirewall = true; # 80 and 443
    environmentFile = config.sops.templates."caddy.env".path;

    # Per-site HTTP metrics, served on the admin endpoint (localhost:2019)
    # and scraped by Prometheus (prometheus.nix).
    globalConfig = ''
      metrics {
        per_host
      }
    '';

    virtualHosts."ishaat.party".extraConfig = ''
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }

      handle /ping {
        respond "pong"
      }

      # Homepage dashboard (homepage-dashboard.nix)
      handle {
        reverse_proxy localhost:8082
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

      # Grafana (grafana.nix)
      @grafana host grafana.ishaat.party
      handle @grafana {
        reverse_proxy 127.0.0.1:3000
      }

      # Navidrome (navidrome.nix)
      @music host music.ishaat.party
      handle @music {
        reverse_proxy localhost:4533
      }

      # Readeck (readeck.nix)
      @later host later.ishaat.party
      handle @later {
        reverse_proxy 127.0.0.1:8000
      }

      # NutriTrace (nutritrace.nix). The account comes from config, so block
      # sign-up from outside.
      @nutrition host nutrition.ishaat.party
      handle @nutrition {
        respond /api/auth/register 403
        reverse_proxy 127.0.0.1:3010
      }

      # Forgejo (forgejo.nix). Metrics are for Prometheus on this host only.
      @git host git.ishaat.party
      handle @git {
        respond /metrics 403
        reverse_proxy 127.0.0.1:3001
      }

      # Calibre-Web (calibre-web.nix)
      @books host books.ishaat.party
      handle @books {
        reverse_proxy 127.0.0.1:8083
      }

      # Kavita (kavita.nix)
      @kavita host kavita.ishaat.party
      handle @kavita {
        reverse_proxy 127.0.0.1:5000
      }

      # Suwayomi (suwayomi-server.nix)
      @manga host manga.ishaat.party
      handle @manga {
        reverse_proxy 127.0.0.1:4567
      }

      # OpenCloud (opencloud.nix)
      @cloud host cloud.ishaat.party
      handle @cloud {
        reverse_proxy 127.0.0.1:9200
      }

      # CrossPoint Sync (crosspoint-sync.nix). The account comes from config,
      # so block sign-up from outside.
      @crosspoint host crosspoint.ishaat.party
      handle @crosspoint {
        respond /users/create 403
        respond /auth/signup 403
        reverse_proxy 127.0.0.1:8090
      }

      # ntfy (ntfy.nix). Only services on this host may publish, so refuse
      # publishing from outside: POST/PUT to a topic, and the GET publish
      # paths. The account API under /v1/ stays open; the web app logs in
      # with a POST there.
      @ntfy host ntfy.ishaat.party
      handle @ntfy {
        @publish {
          not method GET HEAD OPTIONS
          not path /v1/*
        }
        respond @publish 403
        respond /*/publish 403
        respond /*/send 403
        respond /*/trigger 403
        reverse_proxy 127.0.0.1:2586
      }

      # Immich (immich.nix). The admin account comes from config, so block
      # admin sign-up from outside.
      @photos host photos.ishaat.party
      handle @photos {
        respond /api/auth/admin-sign-up 403
        reverse_proxy 127.0.0.1:2283
      }

      # Fallback for otherwise unhandled domains
      handle {
        abort
      }
    '';

    # FreshRSS (freshrss.nix) defines this site's routing; add TLS here.
    # Caddy (2.10+) serves it with the wildcard cert above.
    virtualHosts."rss.ishaat.party".extraConfig = ''
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }
    '';

    # Speedtest Tracker (speedtest-tracker.nix) defines this site's routing,
    # like FreshRSS above; add TLS here.
    virtualHosts."speed.ishaat.party".extraConfig = ''
      tls {
        dns cloudflare {env.CLOUDFLARE_API_TOKEN}
      }
    '';
  };
}
