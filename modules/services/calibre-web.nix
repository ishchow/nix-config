# Calibre-Web: browse, read and download the ebook library (web UI + OPDS).
# https://github.com/janeczku/calibre-web
# Port 8083 stays closed; reach it via https://books.ishaat.party (caddy.nix).
#
# /srv/books is the library itself, not a copy of one elsewhere. Calibre-Web
# owns it and is the only thing that writes to it: books are uploaded,
# edited and converted in its web UI. Calibre on the Mac only removes DRM
# before a book is uploaded (see README.md). Desktop calibre must not open
# this library over Samba; its SQLite database isn't safe on a network share.
#
# Calibre-Web can't create a library, so the service fails to start until
# /srv/books/metadata.db exists (on a reinstall, restore it from backup).
#
# The `admin` password comes from the sops secret `calibre_web_admin_password`
# and is reset to it on every start. It must pass Calibre-Web's default
# password policy (8+ characters with upper and lower case, a number and a
# special character), or the service fails to start.
{ config, lib, pkgs, ... }:

let
  cfg = config.services.calibre-web;
  library = "/srv/books";
  # The module keeps its state in /var/lib/<dataDir>.
  appDir = "/var/lib/${cfg.dataDir}";
in
{
  sops.secrets.calibre_web_admin_password = {
    owner = cfg.user;
    restartUnits = [ "calibre-web.service" ];
  };

  services.calibre-web = {
    enable = true;
    listen = {
      ip = "127.0.0.1";
      port = 8083;
    };
    options = {
      calibreLibrary = library;
      enableBookUploading = true;
      # Points Calibre-Web at calibre's tools: ebook-convert for converting
      # formats (e.g. AZW3 to EPUB for the X4), and calibredb, which writes
      # the current metadata into each book as it's downloaded.
      enableBookConversion = true;
      # Kepub is for Kobo readers only.
      enableKepubify = false;
    };
  };

  # Calibre's tools write their settings to a config folder, by default in
  # the home directory, which the service doesn't have. Keep it with the
  # rest of Calibre-Web's state.
  systemd.services.calibre-web.environment.CALIBRE_CONFIG_DIRECTORY = "${appDir}/calibre";

  # Runs after the module's own pre-start, which creates app.db.
  systemd.services.calibre-web.serviceConfig.ExecStartPre = lib.mkAfter [
    (pkgs.writeShellScript "calibre-web-settings" ''
      # Embed the current metadata into books on download. The module never
      # sets this, so set it here.
      ${pkgs.sqlite}/bin/sqlite3 ${appDir}/app.db "update settings set config_embed_metadata = 1"

      # -s sets the password and exits. It only takes the password as an
      # argument, so it's briefly visible in the process list while this
      # runs. That's fine on a host where nixos is the only login user.
      ${cfg.package}/bin/calibre-web -p ${appDir}/app.db -g ${appDir}/gdrive.db \
        -s "admin:$(cat ${config.sops.secrets.calibre_web_admin_password.path})"
    '')
  ];

  # Owned by Calibre-Web, which writes to it. `Z` also hands over anything
  # inside that's owned by someone else (e.g. files from the old rsync
  # setup) on every activation. Files stay world-readable, so it's still
  # browsable over Samba, but read-only there.
  systemd.tmpfiles.settings.calibreWebDirs.${library} = {
    d = {
      mode = "0755";
      inherit (cfg) user group;
    };
    Z = {
      inherit (cfg) user group;
    };
  };
}
