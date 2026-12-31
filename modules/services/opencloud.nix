# OpenCloud: file storage and sharing (a fork of oCIS). https://opencloud.eu
# Port 9200 stays closed; reach it via https://cloud.ishaat.party (caddy.nix).
#
# Version: `pkgs.opencloud` is the rolling channel (9.1.x on nixos-26.11).
# nixpkgs' `opencloud-production` is stuck on 7.2, and upstream Production
# releases need a subscription from April 2027. OpenCloud can't be
# downgraded, so read its release notes before `just update` moves this
# package to a newer version.
#
# Files use the posix storage driver (the default since 2.0): a normal tree
# with real file names under /var/lib/opencloud/storage/users, with metadata
# in extended attributes. OpenCloud only scans that tree at startup. To add
# files directly on disk, stop opencloud first, copy them in, `chown -R
# opencloud:opencloud` them and start it again. Anything else goes through
# the web UI or a client.
#
# opencloud-init-config (from the upstream module) writes
# /etc/opencloud/opencloud.yaml on first start. That file holds the secrets
# its internal services share (JWT, machine auth, IDM passwords), so it's
# backed up with /var/lib (restic.nix). A restore needs both.
#
# The `admin` password comes from the sops secret `opencloud_admin_password`.
# OpenCloud only reads it on first init, so change the password in the web
# UI after that.
{ config, pkgs, ... }:

{
  sops.secrets.opencloud_admin_password = { };
  sops.templates."opencloud.env" = {
    content = "IDM_ADMIN_PASSWORD=${config.sops.placeholder.opencloud_admin_password}";
    owner = "opencloud";
    restartUnits = [ "opencloud.service" ];
  };

  services.opencloud = {
    enable = true;
    package = pkgs.opencloud;
    url = "https://cloud.ishaat.party";
    address = "127.0.0.1";
    port = 9200;
    environment = {
      # The module's default, restated because setting `environment`
      # replaces it. Internal services talk to each other without TLS checks.
      OC_INSECURE = "true";
      # Caddy terminates TLS.
      PROXY_TLS = "false";
      # The internal web service defaults to 9100, which node-exporter holds
      # (prometheus.nix).
      WEB_HTTP_ADDR = "127.0.0.1:9101";
    };
    environmentFile = config.sops.templates."opencloud.env".path;
  };
}
