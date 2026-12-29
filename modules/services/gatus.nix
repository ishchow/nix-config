# Gatus: status page and uptime checks. https://gatus.io
# Port 8080 stays closed; reach it via https://health.ishaat.party (caddy.nix).
{ ... }:

{
  services.gatus = {
    enable = true;
    settings = {
      web.port = 8080;
      # Check results at /metrics, scraped by Prometheus (prometheus.nix).
      metrics = true;
      endpoints = [
        {
          name = "gatus";
          url = "http://localhost:8080/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "freshrss";
          # Served by Caddy over php-fpm, so there's no local port to check.
          url = "https://rss.ishaat.party/i/";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "navidrome";
          url = "http://localhost:4533/ping";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "calibre-web";
          # No health endpoint; the login page loads without a session.
          url = "http://127.0.0.1:8083/login";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "crosspoint-sync";
          url = "http://127.0.0.1:8090/healthz";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "grafana";
          url = "http://127.0.0.1:3000/api/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "prometheus";
          url = "http://127.0.0.1:9090/-/healthy";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "victorialogs";
          url = "http://127.0.0.1:9428/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
      ];
    };
  };
}
