# Restic: nightly backups to the USB drive. https://restic.net
#
# The drive is XFS, labelled `backup`, and mounted at /mnt/backup. `nofail`
# lets the host boot without it. The backup unit needs the mount
# (RequiresMountsFor), so with the drive unplugged it doesn't run, and
# nothing gets written to /mnt/backup on the root disk.
#
# The repository at /mnt/backup/restic is created on the first run and
# encrypted with the sops secret `restic_password`. Without that password
# the backups can't be read.
#
# What's backed up: /var/lib (service state), /srv (books, music) and /home.
# Prometheus and VictoriaLogs data is left out: it's large, short-lived and
# rebuilds itself. Services that keep SQLite databases are stopped during
# the backup, so the copies are consistent. A nightly incremental run takes
# about a minute, and Gatus only alerts after 10 minutes down.
#
# Alerts (grafana.nix, all via ntfy):
# - The backup fails: "Unit failed" on restic-backups-local.service.
# - No successful backup in 36 hours (e.g. the drive is unplugged).
# - The drive is over 85% full ("Disk almost full").
# - The data being backed up is over 85% of the drive's size, so soon it
#   won't fit. The NVMe disk is larger than the backup drive.
# The last two read metrics that the unit writes for node_exporter's
# textfile collector (prometheus.nix) after each successful run.
{ config, lib, pkgs, ... }:

let
  mount = "/mnt/backup";
  backup = config.services.restic.backups.local;
  textfileDir = "/var/lib/node-exporter-textfile";

  # Stopped before the backup and started again after it, even if it fails.
  sqliteServices = [
    "calibre-web.service"
    "crosspoint-sync.service"
    "forgejo.service"
    "grafana.service"
    "navidrome.service"
    "phpfpm-freshrss.service"
    "readeck.service"
  ];

  # Runs only after the backup, prune and check all succeed. The snapshot
  # summary's total_bytes_processed is the size of everything backed up.
  writeMetrics = pkgs.writeShellScript "restic-metrics" ''
    set -euo pipefail
    bytes=$(${lib.getExe backup.package} snapshots latest --no-lock --json \
      | ${lib.getExe pkgs.jq} '.[0].summary.total_bytes_processed')
    cat > ${textfileDir}/restic.prom.tmp <<EOF
    restic_backup_last_success_timestamp_seconds $(date +%s)
    restic_backup_source_bytes $bytes
    EOF
    mv ${textfileDir}/restic.prom.tmp ${textfileDir}/restic.prom
  '';
in
{
  fileSystems.${mount} = {
    device = "/dev/disk/by-label/backup";
    fsType = "xfs";
    options = [ "nofail" "x-systemd.device-timeout=10s" ];
  };

  sops.secrets.restic_password = { };

  services.restic.backups.local = {
    repository = "${mount}/restic";
    passwordFile = config.sops.secrets.restic_password.path;
    initialize = true;
    paths = [ "/var/lib" "/srv" "/home" ];
    exclude = [
      "/var/lib/prometheus2"
      "/var/lib/victorialogs"
      "/var/lib/private/victorialogs"
    ];
    timerConfig = {
      OnCalendar = "03:30";
      # Run at the next boot if the host was off at 03:30.
      Persistent = true;
    };
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 12"
    ];
    # Checks the repository's structure (not every data blob) after pruning.
    runCheck = true;
    backupPrepareCommand = "${pkgs.systemd}/bin/systemctl stop ${lib.concatStringsSep " " sqliteServices}";
    backupCleanupCommand = "${pkgs.systemd}/bin/systemctl start ${lib.concatStringsSep " " sqliteServices}";
  };

  systemd.services.restic-backups-local = {
    unitConfig.RequiresMountsFor = mount;
    serviceConfig.ExecStartPost = "${writeMetrics}";
  };

  systemd.tmpfiles.settings.resticMetrics.${textfileDir}.d = {
    mode = "0755";
    user = "root";
    group = "root";
  };
}
