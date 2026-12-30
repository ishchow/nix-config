# Restic: nightly backups to the USB drive and to Backblaze B2.
# https://restic.net
#
# Two independent repositories, with the same paths and retention:
# - local: /mnt/backup/restic on the USB drive, at 03:30.
# - b2: the `nixos-ceres` bucket on Backblaze B2 (S3 API), at 04:30.
# Neither copies from the other, so an unplugged or dead drive doesn't stop
# the offsite backup. Both are created on their first run and encrypted with
# the sops secret `restic_password`. Without it the backups can't be read.
#
# The drive is XFS, labelled `backup`, and mounted at /mnt/backup. `nofail`
# lets the host boot without it. The local unit needs the mount
# (RequiresMountsFor), so with the drive unplugged it doesn't run, and
# nothing gets written to /mnt/backup on the root disk.
#
# B2 access comes from the sops secrets `b2_key_id` and `b2_application_key`
# (a key limited to the bucket). The bucket keeps only the latest version of
# each file, so data restic prunes is really deleted.
#
# What's backed up: /var/lib (service state), /srv (books, music) and /home.
# Prometheus and VictoriaLogs data is left out: it's large, short-lived and
# rebuilds itself. Services that keep SQLite databases are stopped during
# each backup, so the copies are consistent. A nightly incremental run takes
# about a minute, and Gatus only alerts after 10 minutes down. The b2 unit
# is ordered after the local one, so if both are due at once (catching up
# at boot), they take turns instead of stopping and starting the same
# services at the same time.
#
# Alerts (grafana.nix, all via ntfy):
# - A backup fails: "Unit failed" on restic-backups-<name>.service.
# - A repository has had no successful backup in 36 hours (e.g. the drive is
#   unplugged, or the internet is down).
# - The drive is over 85% full ("Disk almost full").
# - The data being backed up is over 85% of the drive's size, so soon it
#   won't fit. The NVMe disk is larger than the backup drive.
# The last two read metrics that each unit writes for node_exporter's
# textfile collector (prometheus.nix) after a successful run, labelled
# repo="<name>".
{ config, lib, pkgs, ... }:

let
  mount = "/mnt/backup";
  b2 = {
    endpoint = "s3.us-west-004.backblazeb2.com";
    region = "us-west-004";
    bucket = "nixos-ceres";
  };
  textfileDir = "/var/lib/node-exporter-textfile";

  # Stopped before a backup and started again after it, even if it fails.
  sqliteServices = lib.concatStringsSep " " [
    "calibre-web.service"
    "crosspoint-sync.service"
    "forgejo.service"
    "grafana.service"
    "navidrome.service"
    "phpfpm-freshrss.service"
    "readeck.service"
  ];

  # Settings both repositories share.
  common = {
    passwordFile = config.sops.secrets.restic_password.path;
    initialize = true;
    paths = [ "/var/lib" "/srv" "/home" ];
    exclude = [
      "/var/lib/prometheus2"
      "/var/lib/victorialogs"
      "/var/lib/private/victorialogs"
    ];
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 12"
    ];
    # Checks the repository's structure (not every data blob) after pruning.
    runCheck = true;
    backupPrepareCommand = "${pkgs.systemd}/bin/systemctl stop ${sqliteServices}";
    backupCleanupCommand = "${pkgs.systemd}/bin/systemctl start ${sqliteServices}";
  };

  # Runs at the next boot if the host was off at the scheduled time.
  daily = time: { OnCalendar = time; Persistent = true; };

  # Runs only after the backup, prune and check all succeed. The snapshot
  # summary's total_bytes_processed is the size of everything backed up.
  # The unit's environment already points restic at the repository.
  writeMetrics = name: pkgs.writeShellScript "restic-metrics-${name}" ''
    set -euo pipefail
    bytes=$(${lib.getExe config.services.restic.backups.${name}.package} snapshots latest --no-lock --json \
      | ${lib.getExe pkgs.jq} '.[0].summary.total_bytes_processed')
    cat > ${textfileDir}/restic-${name}.prom.tmp <<EOF
    restic_backup_last_success_timestamp_seconds{repo="${name}"} $(date +%s)
    restic_backup_source_bytes{repo="${name}"} $bytes
    EOF
    mv ${textfileDir}/restic-${name}.prom.tmp ${textfileDir}/restic-${name}.prom
  '';
in
{
  fileSystems.${mount} = {
    device = "/dev/disk/by-label/backup";
    fsType = "xfs";
    options = [ "nofail" "x-systemd.device-timeout=10s" ];
  };

  sops.secrets.restic_password = { };
  sops.secrets.b2_key_id = { };
  sops.secrets.b2_application_key = { };
  # Read by systemd (as root) when the b2 unit starts.
  sops.templates."restic-b2.env".content = ''
    AWS_ACCESS_KEY_ID=${config.sops.placeholder.b2_key_id}
    AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.b2_application_key}
  '';

  services.restic.backups.local = common // {
    repository = "${mount}/restic";
    timerConfig = daily "03:30";
  };

  services.restic.backups.b2 = common // {
    repository = "s3:https://${b2.endpoint}/${b2.bucket}";
    environmentFile = config.sops.templates."restic-b2.env".path;
    extraOptions = [ "s3.region=${b2.region}" ];
    timerConfig = daily "04:30";
  };

  systemd.services.restic-backups-local = {
    unitConfig.RequiresMountsFor = mount;
    serviceConfig.ExecStartPost = "${writeMetrics "local"}";
  };

  systemd.services.restic-backups-b2 = {
    after = [ "restic-backups-local.service" ];
    serviceConfig.ExecStartPost = "${writeMetrics "b2"}";
  };

  systemd.tmpfiles.settings.resticMetrics.${textfileDir}.d = {
    mode = "0755";
    user = "root";
    group = "root";
  };
}
