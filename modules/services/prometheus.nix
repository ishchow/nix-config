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
# - process: CPU, memory, disk I/O, threads and open files per process
#   name, via process-exporter. Grouped by the kernel's process name (comm,
#   up to 15 characters), so a service with several processes of the same
#   name (e.g. postgres) is one group. Kernel threads have no command line
#   and are left out. It runs as its own user, which the kernel won't let
#   read other users' /proc/<pid>/smaps_rollup (proportional memory: shared
#   pages split between their users), io (disk reads and writes) or fd
#   (open files). So it gets CAP_SYS_PTRACE for the first two (read access
#   only, as with ps or top run by root) and CAP_DAC_READ_SEARCH because io
#   and fd are readable by their owner only. Without these, those panels
#   show only the exporter's own processes. Grafana's
#   "process exporter" dashboard (grafana.nix) shows it. For a live view,
#   run btop over SSH (common.nix).
#
# Power (the dashboard's "Power" row):
# - CPU package energy from RAPL, via node_exporter's rapl collector
#   (node_rapl_package_joules_total; its "core" counter covers only one
#   core on Zen 1, so the dashboard skips it). The kernel makes energy_uj
#   root-only, because fine-grained power readings can leak secrets from
#   other processes (the "Platypus" attack). A udev rule lets only the
#   node-exporter group read it. RAPL is the CPU's own estimate of its
#   package (cores, iGPU, memory controller), not wall power: RAM, the NVMe,
#   fans and PSU losses come on top.
# - Idle states (C-states): node_exporter has no collector for them, so
#   cpuidle-metrics copies each CPU's /sys/.../cpuidle counters into the
#   textfile directory every 15s, as cpuidle_state_time_seconds_total and
#   cpuidle_state_entries_total{cpu, state}.
# - Frequency (cpufreq collector) and the k10temp temperature (hwmon) are
#   node_exporter defaults.
# - Wall power: shelly-plug.nix writes wall.prom into the textfile
#   directory from the Shelly plug the server is plugged into.
{ config, pkgs, ... }:

let
  local = port: [ { targets = [ "127.0.0.1:${toString port}" ]; } ];
  node = config.services.prometheus.exporters.node;
  smartctl = config.services.prometheus.exporters.smartctl;
  textfileDir = "/var/lib/node-exporter-textfile";

  # sysfs reports idle time in microseconds; printed here as seconds.
  writeCpuidle = pkgs.writeShellScript "cpuidle-metrics" ''
    set -euo pipefail
    out=${textfileDir}/cpuidle.prom
    while :; do
      {
        echo "# HELP cpuidle_state_time_seconds_total Time a CPU spent in an idle state."
        echo "# TYPE cpuidle_state_time_seconds_total counter"
        echo "# HELP cpuidle_state_entries_total Times a CPU entered an idle state."
        echo "# TYPE cpuidle_state_entries_total counter"
        for d in /sys/devices/system/cpu/cpu[0-9]*/cpuidle/state[0-9]*; do
          cpu=''${d#/sys/devices/system/cpu/cpu}; cpu=''${cpu%%/*}
          read -r name < "$d/name"; read -r us < "$d/time"; read -r n < "$d/usage"
          printf 'cpuidle_state_time_seconds_total{cpu="%s",state="%s"} %d.%06d\n' "$cpu" "$name" $((us / 1000000)) $((us % 1000000))
          printf 'cpuidle_state_entries_total{cpu="%s",state="%s"} %s\n' "$cpu" "$name" "$n"
        done
      } > "$out.tmp"
      mv "$out.tmp" "$out"
      sleep 15
    done
  '';
in
{
  # Re-run on a live system with `sudo udevadm trigger -s powercap`.
  services.udev.extraRules = ''
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl:*", RUN+="${pkgs.coreutils}/bin/chgrp node-exporter /sys%p/energy_uj", RUN+="${pkgs.coreutils}/bin/chmod g+r /sys%p/energy_uj"
  '';

  systemd.services.cpuidle-metrics = {
    description = "Export CPU idle-state counters for node_exporter";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = writeCpuidle;
      Restart = "always";
      Nice = 19;
      ProtectSystem = "strict";
      ReadWritePaths = [ textfileDir ];
    };
  };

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
      extraFlags = [ "--collector.textfile.directory=${textfileDir}" ];
    };

    exporters.smartctl = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9633;
      devices = [ "/dev/nvme0n1" ];
    };

    exporters.process = {
      enable = true;
      listenAddress = "127.0.0.1";
      port = 9256;
      settings.process_names = [
        { name = "{{.Comm}}"; cmdline = [ ".+" ]; }
      ];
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
      # Every minute, not every 15 s: each scrape reads all of /proc, which
      # cost about 2.7% of a thread at 15 s. The dashboard looks at trends
      # over hours and days, so a minute is fine.
      {
        job_name = "process";
        scrape_interval = "60s";
        static_configs = local config.services.prometheus.exporters.process.port;
      }
    ];
  };

  # Overrides the exporter framework's empty default; see the header.
  systemd.services.prometheus-process-exporter.serviceConfig = {
    CapabilityBoundingSet = [ "CAP_SYS_PTRACE" "CAP_DAC_READ_SEARCH" ];
    AmbientCapabilities = [ "CAP_SYS_PTRACE" "CAP_DAC_READ_SEARCH" ];
  };
}
