# Grafana: dashboards for metrics (prometheus.nix) and logs (victorialogs.nix).
# https://grafana.com
# Port 3000 stays closed; reach it via https://grafana.ishaat.party (caddy.nix).
#
# The `admin` password comes from the sops secret `grafana_admin_password`.
# Grafana only reads it when it creates its database on first start; after
# that, change the password in the UI.
#
# `grafana_secret_key` encrypts secrets Grafana stores in its database.
# Changing it makes them unreadable. The datasources below have no secrets,
# so nothing depends on it yet.
#
# Datasources and dashboards come from config. Dashboards edited in the UI
# can't be saved over the provisioned ones; export the JSON and put it in
# ./grafana instead.
{ config, pkgs, ... }:

let
  secret = name: "$__file{${config.sops.secrets.${name}.path}}";

  # https://grafana.com/grafana/dashboards/1860-node-exporter-full/
  nodeExporterFull = pkgs.fetchurl {
    name = "node-exporter-full.json";
    url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
    sha256 = "18yfc6cji2yfbcc8xsbqdxxsxmg3qf5n9aadz40wkm1mqmfxr3g5";
  };

  dashboards = pkgs.linkFarm "grafana-dashboards" {
    "node-exporter-full.json" = nodeExporterFull;
    "homelab.json" = ./grafana/homelab.json;
  };
in
{
  sops.secrets.grafana_admin_password = {
    owner = "grafana";
    restartUnits = [ "grafana.service" ];
  };
  sops.secrets.grafana_secret_key = {
    owner = "grafana";
    restartUnits = [ "grafana.service" ];
  };

  services.grafana = {
    enable = true;
    # Setting this replaces the plugins Grafana would otherwise download on
    # first start, which include the Prometheus datasource. So list
    # Prometheus too, or its panels have no data.
    declarativePlugins = with pkgs.grafanaPlugins; [
      prometheus
      victoriametrics-logs-datasource
    ];

    settings = {
      server = {
        http_addr = "127.0.0.1";
        http_port = 3000;
        domain = "grafana.ishaat.party";
        root_url = "https://grafana.ishaat.party";
      };
      security = {
        admin_user = "admin";
        admin_password = secret "grafana_admin_password";
        secret_key = secret "grafana_secret_key";
        cookie_secure = true;
      };
      users.allow_sign_up = false;
      "auth.anonymous".enabled = false;
      analytics = {
        reporting_enabled = false;
        check_for_updates = false;
        check_for_plugin_updates = false;
      };
      # Home page after login.
      dashboards.default_home_dashboard_path = "${dashboards}/homelab.json";
    };

    provision = {
      enable = true;
      datasources.settings = {
        apiVersion = 1;
        datasources = [
          {
            name = "Prometheus";
            type = "prometheus";
            uid = "prometheus";
            url = "http://127.0.0.1:${toString config.services.prometheus.port}";
            isDefault = true;
          }
          {
            name = "VictoriaLogs";
            type = "victoriametrics-logs-datasource";
            uid = "victorialogs";
            url = "http://${config.services.victorialogs.listenAddress}";
          }
        ];
      };
      dashboards.settings = {
        apiVersion = 1;
        providers = [
          {
            name = "homelab";
            options.path = dashboards;
          }
        ];
      };
    };
  };
}
