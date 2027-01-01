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
# What's backed up: /var/lib (service state, including Immich's photos), /srv
# (books, music, manga, Kavita libraries), /home and /etc/opencloud (secrets
# OpenCloud generated, needed with its state). Prometheus and VictoriaLogs
# data is left out: it's large, short-lived and rebuilds itself. So are
# Immich's thumbnails and transcoded videos, which it regenerates. Services
# that keep databases (SQLite, and PostgreSQL for Immich) are stopped during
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
# - A restore test fails ("Unit failed"), or none has passed in 36 hours.
# The "36 hours" and "data over 85%" alerts read metrics that the units
# write for node_exporter's textfile collector (prometheus.nix) after a
# successful run, labelled repo="<name>".
#
# Restore tests: before every backup, a canary (1 MiB of fresh random data
# plus its sha256) is written to /var/lib/restic-canary, so each snapshot
# holds one nobody else has. At 05:30, after both backups,
# restic-restore-test-<name> restores the canary from that repository's
# latest snapshot into a private /tmp and checks the sha256. That proves the
# data can be downloaded, decrypted and reassembled, not just that the
# repository's structure is intact (which `restic check` covers).
#
# Completeness: backup-source-size (hourly) writes the on-disk size of each
# backed-up path, minus the excludes, as backup_source_disk_bytes{path=...}.
# The dashboard graphs it against each repository's backed-up size, over
# its time range (up to Prometheus's 30 days); a widening gap means files
# are being missed. It also writes each path's top-level entries (e.g.
# /srv/music, /var/lib/immich) as backup_source_entry_disk_bytes, so the
# dashboard can show what's growing.
{ config, lib, pkgs, ... }:

let
  mount = "/mnt/backup";
  b2 = {
    endpoint = "s3.us-west-004.backblazeb2.com";
    region = "us-west-004";
    bucket = "nixos-ceres";
  };
  textfileDir = "/var/lib/node-exporter-textfile";
  canaryDir = "/var/lib/restic-canary";

  # Fresh random data each run, so restoring it reads newly stored blobs
  # rather than ones deduplicated from an older snapshot.
  writeCanary = pkgs.writeShellScript "restic-canary" ''
    set -euo pipefail
    cd ${canaryDir}
    ${pkgs.coreutils}/bin/head -c 1M /dev/urandom > canary.bin
    ${pkgs.coreutils}/bin/sha256sum canary.bin > canary.sha256
  '';

  # Stopped before a backup and started again after it, even if it fails.
  stoppedServices = lib.concatStringsSep " " [
    "calibre-web.service"
    "crosspoint-sync.service"
    "forgejo.service"
    "grafana.service"
    # PostgreSQL's only user is Immich. Stopping it stops immich-server too
    # (it requires postgresql.target), but starting it doesn't start Immich
    # again, so immich-server is listed as well.
    "immich-server.service"
    "kavita.service"
    "navidrome.service"
    # OpenCloud keeps bolt and NATS stores, and search indexes.
    "opencloud.service"
    "phpfpm-freshrss.service"
    # NutriTrace's container (SQLite).
    "podman-nutritrace.service"
    "postgresql.service"
    "readeck.service"
    # Speedtest Tracker's scheduler (timer) and queue worker also write its
    # database.
    "phpfpm-speedtest-tracker.service"
    "speedtest-tracker-queue-worker.service"
    "speedtest-tracker-scheduler.timer"
    # H2 database.
    "suwayomi-server.service"
  ];

  # Settings both repositories share.
  common = {
    passwordFile = config.sops.secrets.restic_password.path;
    initialize = true;
    paths = [ "/var/lib" "/srv" "/home" "/etc/opencloud" ];
    exclude = [
      "/var/lib/prometheus2"
      "/var/lib/victorialogs"
      "/var/lib/private/victorialogs"
      "/var/lib/immich/thumbs"
      "/var/lib/immich/encoded-video"
    ];
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 12"
    ];
    # Checks the repository's structure (not every data blob) after pruning.
    runCheck = true;
    backupPrepareCommand = ''
      ${writeCanary}
      ${pkgs.systemd}/bin/systemctl stop ${stoppedServices}
    '';
    backupCleanupCommand = "${pkgs.systemd}/bin/systemctl start ${stoppedServices}";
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

  # Restores the canary from the latest snapshot and checks its sha256.
  # Uses the backup unit's repository settings (RESTIC_* variables, the B2
  # keys' env file and extra options such as the S3 region). Ordered after
  # the backup unit so it never overlaps the prune, which locks the
  # repository.
  restoreTest = name:
    let
      backup = config.services.restic.backups.${name};
      backupUnit = config.systemd.services."restic-backups-${name}";
      restic = "${lib.getExe backup.package}${lib.concatMapStrings (o: " -o ${o}") backup.extraOptions} --no-cache";
    in
    {
      description = "Restore test for restic repository ${name}";
      after = [ "network-online.target" "restic-backups-${name}.service" ];
      wants = [ "network-online.target" ];
      environment = lib.filterAttrs
        (n: v: lib.hasPrefix "RESTIC_" n && n != "RESTIC_CACHE_DIR" && v != null)
        backupUnit.environment;
      serviceConfig = {
        Type = "oneshot";
        PrivateTmp = true;
      } // lib.optionalAttrs (backup.environmentFile != null) {
        EnvironmentFile = backup.environmentFile;
      };
      script = ''
        tmp=$(mktemp -d)
        ${restic} restore latest --include ${canaryDir} --target "$tmp"
        (cd "$tmp${canaryDir}" && sha256sum -c canary.sha256)
        cat > ${textfileDir}/restic-restore-${name}.prom.tmp <<EOF
        restic_restore_test_last_success_timestamp_seconds{repo="${name}"} $(date +%s)
        EOF
        mv ${textfileDir}/restic-restore-${name}.prom.tmp ${textfileDir}/restic-restore-${name}.prom
      '';
    };

  restoreTimer = {
    wantedBy = [ "timers.target" ];
    timerConfig = daily "05:30";
  };

  # Size on the NVMe of each backed-up path, minus the excludes, so the
  # dashboard can compare it with what the backups report. Counts regular
  # files' sizes, as restic's total_bytes_processed does (directories and
  # symlinks add nothing), so a complete backup should match it closely.
  #
  # The same pass also splits each path by its top-level entries (e.g.
  # /srv/music, /var/lib/immich) as backup_source_entry_disk_bytes{parent,
  # path}, so the dashboard can show which one a jump came from. DynamicUser
  # services keep their state in /var/lib/private/<name> (/var/lib/<name> is
  # just a symlink, which find doesn't follow), so those count as
  # /var/lib/<name>. Quotes and backslashes in names are escaped, since one
  # malformed line makes node_exporter drop the whole file.
  sizeByEntry = pkgs.writeText "backup-source-size.awk" ''
    BEGIN { RS = "\0" }
    {
      tab = index($0, "\t")
      size = substr($0, 1, tab - 1) + 0
      n = split(substr($0, tab + length(root) + 2), part, "/")
      entry = part[1]
      if (root == "/var/lib" && entry == "private" && n > 2) entry = part[2]
      total += size
      bytes[entry] += size
    }
    END {
      printf "backup_source_disk_bytes{path=\"%s\"} %d\n", root, total
      for (e in bytes) {
        path = root "/" e
        gsub(/["\\]/, "\\\\&", path)
        printf "backup_source_entry_disk_bytes{parent=\"%s\",path=\"%s\"} %d\n", root, path, bytes[e]
      }
    }
  '';
  writeSourceSize = pkgs.writeShellScript "backup-source-size" ''
    set -euo pipefail
    out=${textfileDir}/backup-source.prom
    : > "$out.tmp"
    for path in ${lib.escapeShellArgs common.paths}; do
      ${pkgs.findutils}/bin/find "$path" \
        \( ${lib.concatMapStringsSep " -o " (e: "-path ${lib.escapeShellArg e}") common.exclude} \) -prune \
        -o -type f -printf '%s\t%p\0' \
        | ${lib.getExe pkgs.gawk} -v root="$path" -f ${sizeByEntry} >> "$out.tmp"
    done
    mv "$out.tmp" "$out"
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

  systemd.services.restic-restore-test-local = restoreTest "local" // {
    unitConfig.RequiresMountsFor = mount;
  };
  systemd.services.restic-restore-test-b2 = restoreTest "b2";
  systemd.timers.restic-restore-test-local = restoreTimer;
  systemd.timers.restic-restore-test-b2 = restoreTimer;

  systemd.services.backup-source-size = {
    description = "Measure the size of backed-up paths on disk";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = writeSourceSize;
      Nice = 19;
      IOSchedulingClass = "idle";
      ProtectSystem = "strict";
      ReadWritePaths = [ textfileDir ];
    };
  };
  systemd.timers.backup-source-size = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnCalendar = "hourly"; Persistent = true; };
  };

  systemd.tmpfiles.settings.resticMetrics.${textfileDir}.d = {
    mode = "0755";
    user = "root";
    group = "root";
  };
  systemd.tmpfiles.settings.resticCanary.${canaryDir}.d = {
    mode = "0700";
    user = "root";
    group = "root";
  };
}
