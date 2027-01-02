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
#
# Alerts also come from config: the rules below notify the `alerts` topic on
# ntfy (ntfy.nix) through ntfy's built-in Grafana template. A problem that
# lasts repeats once a day. Gatus (gatus.nix) covers services being down;
# these cover the host.
{ config, pkgs, ... }:

let
  secret = name: "$__file{${config.sops.secrets.${name}.path}}";

  # https://grafana.com/grafana/dashboards/1860-node-exporter-full/
  nodeExporterFull = pkgs.fetchurl {
    name = "node-exporter-full.json";
    url = "https://grafana.com/api/dashboards/1860/revisions/46/download";
    sha256 = "18yfc6cji2yfbcc8xsbqdxxsxmg3qf5n9aadz40wkm1mqmfxr3g5";
  };

  # Per-process metrics from process-exporter (prometheus.nix).
  # https://grafana.com/grafana/dashboards/13882
  # Its two treemap panels need a plugin that isn't packaged in nixpkgs, so
  # they're dropped (Grafana moves the panels below up into the gap). Its
  # datasource picker defaults to the author's Grafana Cloud source, so it's
  # pointed at ours. Prometheus scrapes process-exporter only once a minute,
  # but Grafana sizes $__rate_interval for the datasource's 15 s, so a
  # rate() window could hold just one sample and the graphs would have
  # gaps. A 2-minute minimum interval per panel keeps two or more samples in
  # every window.
  processExporter = pkgs.runCommand "process-exporter.json"
    {
      src = pkgs.fetchurl {
        name = "process-exporter-13882.json";
        url = "https://grafana.com/api/dashboards/13882/revisions/10/download";
        hash = "sha256-W1vhd51DpCJzWVUNRHY/duWrInme5Opyw2d40Sfx4ZQ=";
      };
      nativeBuildInputs = [ pkgs.jq ];
    } ''
    jq '
      .panels |= map(select(.type != "marcusolsson-treemap-panel") | .interval = "2m")
      | .templating.list |= map(
          if .type == "datasource"
          then .current = { text: "Prometheus", value: "prometheus" }
          else . end)
    ' "$src" > "$out"
  '';

  dashboards = pkgs.linkFarm "grafana-dashboards" {
    "node-exporter-full.json" = nodeExporterFull;
    "process-exporter.json" = processExporter;
    "homelab.json" = ./grafana/homelab.json;
  };

  # An alert rule: fires when the Prometheus query `expr` compares `op`
  # (gt/lt) to `threshold` for at least `for`. Missing data or a failed
  # query (e.g. Prometheus restarting) counts as OK, not as an alert.
  rule = { uid, title, expr, op, threshold, for, summary }: {
    inherit uid title for;
    condition = "B";
    data = [
      {
        refId = "A";
        datasourceUid = "prometheus";
        relativeTimeRange = { from = 600; to = 0; };
        model = {
          refId = "A";
          inherit expr;
          instant = true;
        };
      }
      {
        refId = "B";
        datasourceUid = "__expr__";
        model = {
          refId = "B";
          type = "threshold";
          expression = "A";
          conditions = [ { evaluator = { type = op; params = [ threshold ]; }; } ];
        };
      }
    ];
    noDataState = "OK";
    execErrState = "OK";
    annotations.summary = summary;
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

      alerting.contactPoints.settings = {
        apiVersion = 1;
        contactPoints = [
          {
            orgId = 1;
            name = "ntfy";
            receivers = [
              {
                uid = "ntfy";
                type = "webhook";
                settings.url = "http://127.0.0.1:2586/alerts?template=grafana";
              }
            ];
          }
        ];
      };

      alerting.policies.settings = {
        apiVersion = 1;
        policies = [
          {
            orgId = 1;
            receiver = "ntfy";
            group_by = [ "alertname" ];
            group_wait = "30s";
            group_interval = "5m";
            repeat_interval = "24h";
          }
        ];
      };

      alerting.rules.settings = {
        apiVersion = 1;
        groups = [
          {
            orgId = 1;
            name = "host";
            folder = "Homelab";
            interval = "1m";
            rules = [
              (rule {
                uid = "unit-failed";
                title = "Unit failed";
                expr = ''node_systemd_unit_state{state="failed"}'';
                op = "gt";
                threshold = 0;
                for = "5m";
                summary = "{{ $labels.name }} has failed. Check `systemctl status {{ $labels.name }}`.";
              })
              # The root disk and the backup drive (restic.nix).
              (rule {
                uid = "disk-full";
                title = "Disk almost full";
                expr = ''100 * (1 - node_filesystem_avail_bytes{mountpoint=~"/|/mnt/backup"} / node_filesystem_size_bytes{mountpoint=~"/|/mnt/backup"})'';
                op = "gt";
                threshold = 85;
                for = "15m";
                summary = "{{ $labels.mountpoint }} is {{ humanize $values.A.Value }}% full.";
              })
              # A failed backup is caught by "Unit failed" above. These two
              # read the metrics restic.nix writes after each successful run.
              (rule {
                uid = "backup-stale";
                title = "Backup overdue";
                expr = "time() - restic_backup_last_success_timestamp_seconds";
                op = "gt";
                threshold = 36 * 3600;
                for = "5m";
                summary = "No successful {{ $labels.repo }} backup for {{ humanizeDuration $values.A.Value }}. Check `systemctl status restic-backups-{{ $labels.repo }}`.";
              })
              # A failed restore test is caught by "Unit failed"; this
              # catches one that stops running.
              (rule {
                uid = "restore-test-stale";
                title = "Restore test overdue";
                expr = "time() - restic_restore_test_last_success_timestamp_seconds";
                op = "gt";
                threshold = 36 * 3600;
                for = "5m";
                summary = "No successful {{ $labels.repo }} restore test for {{ humanizeDuration $values.A.Value }}. Check `systemctl status restic-restore-test-{{ $labels.repo }}`.";
              })
              (rule {
                uid = "backup-too-big";
                title = "Backup outgrowing drive";
                expr = ''100 * restic_backup_source_bytes{repo="local"} / scalar(node_filesystem_size_bytes{mountpoint="/mnt/backup"})'';
                op = "gt";
                threshold = 85;
                for = "15m";
                summary = "The data being backed up is {{ humanize $values.A.Value }}% of the backup drive's size. Soon it won't fit: get a bigger drive or back up less.";
              })
              (rule {
                uid = "memory-high";
                title = "Memory high";
                expr = "100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)";
                op = "gt";
                threshold = 90;
                for = "15m";
                summary = "Memory is {{ humanize $values.A.Value }}% used.";
              })
              (rule {
                uid = "metrics-down";
                title = "Metrics source down";
                expr = "up";
                op = "lt";
                threshold = 1;
                for = "5m";
                summary = "Prometheus can't scrape {{ $labels.job }}.";
              })
              # Gatus catches the plug going offline; this also catches
              # reads failing while it's online, e.g. a wrong password.
              (rule {
                uid = "wall-plug-down";
                title = "Wall power plug unreadable";
                expr = "wall_plug_up";
                op = "lt";
                threshold = 1;
                for = "15m";
                summary = "shelly-power can't read the Shelly plug. Check `journalctl -u shelly-power` and that `shelly_password` matches the plug's password.";
              })
              # NVMe health, from smartctl_exporter (prometheus.nix).
              (rule {
                uid = "drive-problem";
                title = "Drive reports a problem";
                # Non-zero if the drive sets any critical warning bit or
                # fails its SMART health check.
                expr = "max by (device) (smartctl_device_critical_warning) + max by (device) (1 - smartctl_device_smart_status)";
                op = "gt";
                threshold = 0;
                for = "5m";
                summary = "{{ $labels.device }} reports a health problem. Check `sudo smartctl -a /dev/{{ $labels.device }}` and make sure backups are current.";
              })
              (rule {
                uid = "drive-spare-low";
                title = "Drive spare blocks low";
                # Points (percent) of spare left above the drive's own
                # threshold, where it sets a critical warning.
                expr = "max by (device) (smartctl_device_available_spare) - max by (device) (smartctl_device_available_spare_threshold)";
                op = "lt";
                threshold = 10;
                for = "15m";
                summary = "{{ $labels.device }} is within {{ humanize $values.A.Value }} points of its spare-block threshold. Plan to replace it.";
              })
              (rule {
                uid = "drive-media-errors";
                title = "Drive media errors";
                expr = "smartctl_device_media_errors";
                op = "gt";
                threshold = 0;
                for = "5m";
                summary = "{{ $labels.device }} has logged {{ humanize $values.A.Value }} media errors (data it couldn't read or write). Check `sudo smartctl -a /dev/{{ $labels.device }}`.";
              })
              (rule {
                uid = "drive-worn";
                title = "Drive wearing out";
                expr = "smartctl_device_percentage_used";
                op = "gt";
                threshold = 80;
                for = "15m";
                summary = "{{ $labels.device }} has used {{ humanize $values.A.Value }}% of its rated life.";
              })
              (rule {
                uid = "drive-hot";
                title = "Drive running hot";
                expr = ''smartctl_device_temperature{temperature_type="current"}'';
                op = "gt";
                threshold = 70;
                for = "15m";
                summary = "{{ $labels.device }} is at {{ humanize $values.A.Value }}°C. Check airflow.";
              })
            ];
          }
        ];
      };
    };
  };
}
