# VictoriaLogs: searchable store for the systemd journal. https://docs.victoriametrics.com/victorialogs/
# Port 9428 stays closed; query it with LogsQL in Grafana's Explore view
# (grafana.nix), e.g. `_SYSTEMD_UNIT:caddy.service error`.
#
# systemd-journal-upload sends every journal entry here, so all services'
# logs arrive without per-service setup. It remembers its position in
# /var/lib/systemd/journal-upload, so a restart doesn't resend old entries.
{ config, ... }:

let
  address = "127.0.0.1:9428";
in
{
  services.victorialogs = {
    enable = true;
    listenAddress = address;
    extraOptions = [ "-retentionPeriod=30d" ];
  };

  services.journald.upload = {
    enable = true;
    # journal-upload appends /upload to this.
    settings.Upload.URL = "http://${address}/insert/journald";
  };

  systemd.services.systemd-journal-upload = {
    after = [ "victorialogs.service" ];
    wants = [ "victorialogs.service" ];
  };
}
