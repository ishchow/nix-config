# Prometheus: metrics database, scraped every 15s. https://prometheus.io
# Port 9090 stays closed; query it through Grafana (grafana.nix).
#
# Targets:
# - node: host CPU, memory, disk, network, and systemd unit states (the
#   systemd collector), via node_exporter. Its textfile collector also
#   serves the *.prom files in /var/lib/node-exporter-textfile (restic.nix
#   writes backup metrics there).
# - caddy: requests, latency and errors per site, from Caddy's admin endpoint
#   (`metrics` is turned on in caddy.nix).
# - gatus: results and latency of each uptime check (gatus.nix).
# - navidrome: its built-in /metrics (navidrome.nix).
# - forgejo: its built-in /metrics (forgejo.nix).
# - smartctl: NVMe health (warnings, spare blocks, media errors, wear,
#   temperature) via smartctl_exporter, read at most once a minute. Only the
#   NVMe is listed: the USB backup drive's enclosure doesn't pass SMART
#   through.
{ config, pkgs, ... }:

let
  local = port: [ { targets = [ "127.0.0.1:${toString port}" ]; } ];
  node = config.services.prometheus.exporters.node;
  smartctl = config.services.prometheus.exporters.smartctl;
in
{
  # `sudo smartctl -a /dev/nvme0n1` for a closer look when a drive alert fires.
  environment.systemPackages = [ pkgs.smartmontools ];

  services.prometheus = {
    enable = true;
    listenAddress = "127.0.0.1";
    port = 9090;
    retentionTime = "30d";
    globalConfig.scrape_interval = "15s";

    exporters.node = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9100;
      enabledCollectors = [ "systemd" ];
      extraFlags = [ "--collector.textfile.directory=/var/lib/node-exporter-textfile" ];
    };

    exporters.smartctl = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9633;
      devices = [ "/dev/nvme0n1" ];
    };

    scrapeConfigs = [
      { job_name = "node"; static_configs = local node.port; }
      { job_name = "prometheus"; static_configs = local config.services.prometheus.port; }
      # Caddy's admin API; 2019 is its default and only listens on localhost.
      { job_name = "caddy"; static_configs = local 2019; }
      { job_name = "gatus"; static_configs = local config.services.gatus.settings.web.port; }
      { job_name = "navidrome"; static_configs = local config.services.navidrome.settings.Port; }
      { job_name = "forgejo"; static_configs = local config.services.forgejo.settings.server.HTTP_PORT; }
      { job_name = "smartctl"; static_configs = local smartctl.port; }
    ];
  };
}
