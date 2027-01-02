# Gatus: status page and uptime checks. https://gatus.io
# Port 8080 stays closed; reach it via https://health.ishaat.party (caddy.nix).
#
# Every check notifies the `alerts` topic on ntfy (ntfy.nix) after 2 failures
# in a row (about 10 minutes at a 5-minute interval), and again once it
# passes twice.
{ ... }:

let
  withAlert = endpoint: endpoint // { alerts = [ { type = "ntfy"; } ]; };
in
{
  services.gatus = {
    enable = true;
    settings = {
      web.port = 8080;
      # Check results at /metrics, scraped by Prometheus (prometheus.nix).
      metrics = true;
      alerting.ntfy = {
        url = "http://127.0.0.1:2586";
        topic = "alerts";
        # Default priority: a normal notification.
        priority = 3;
        default-alert = {
          failure-threshold = 2;
          success-threshold = 2;
          send-on-resolved = true;
        };
      };
      endpoints = map withAlert [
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
          name = "speedtest-tracker";
          # Served by Caddy over php-fpm, so there's no local port to check.
          url = "https://speed.ishaat.party/api/healthcheck";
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
          name = "nutritrace";
          url = "http://127.0.0.1:3010/api/health";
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
          name = "kavita";
          url = "http://127.0.0.1:5000/api/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "suwayomi";
          # No health endpoint; the web UI loads without a session.
          url = "http://127.0.0.1:4567/";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "opencloud";
          url = "http://127.0.0.1:9200/status.php";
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
          name = "readeck";
          # No health endpoint; /api/info answers without a session.
          url = "http://127.0.0.1:8000/api/info";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "immich";
          url = "http://127.0.0.1:2283/api/server/ping";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "forgejo";
          url = "http://127.0.0.1:3001/api/healthz";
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
        {
          name = "shelly-plug";
          # The wall-power plug (shelly-plug.nix). /shelly needs no auth.
          # Fails on a Wi-Fi drop or if the plug's IP changes.
          url = "http://192.168.1.3/shelly";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
        {
          name = "ntfy";
          url = "http://127.0.0.1:2586/v1/health";
          interval = "5m";
          conditions = [ "[STATUS] == 200" ];
        }
      ];
    };
  };
}
