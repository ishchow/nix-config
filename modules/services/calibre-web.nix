# Calibre-Web: browse, read and download the ebook library (web UI + OPDS).
# https://github.com/janeczku/calibre-web
# Port 8083 stays closed; reach it via https://books.ishaat.party (caddy.nix).
#
# The library is a read-only mirror. Calibre on the Mac (in OneDrive) is the
# source of truth and does the DRM removal; the Mac pushes the whole library
# to /srv/books with rsync (see README.md). Anything changed here, such as
# metadata edits, is overwritten by the next rsync, so uploads are off.
#
# Until the first rsync puts /srv/books/metadata.db in place, the service
# fails to start. That's expected.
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
      enableBookUploading = false;
      # Off: both write into the library, which Calibre-Web can't do here.
      # Conversion saves the new format next to the book, and with calibre's
      # tools configured, every download first embeds metadata through
      # calibredb, which opens the library read-write and fails.
      enableBookConversion = false;
      enableKepubify = false;
    };
  };

  # Runs after the module's own pre-start, which creates app.db.
  systemd.services.calibre-web.serviceConfig.ExecStartPre = lib.mkAfter [
    (pkgs.writeShellScript "calibre-web-settings" ''
      # Serve files as they are. The module only writes the tool paths when
      # conversion is on and never clears them, so clear them here.
      ${pkgs.sqlite}/bin/sqlite3 ${appDir}/app.db "update settings set
        config_embed_metadata = 0, config_converterpath = ''', config_binariesdir = ''', config_kepubifypath = '''"

      # -s sets the password and exits. It only takes the password as an
      # argument, so it's briefly visible in the process list while this
      # runs. That's fine on a host where nixos is the only login user.
      ${cfg.package}/bin/calibre-web -p ${appDir}/app.db -g ${appDir}/gdrive.db \
        -s "admin:$(cat ${config.sops.secrets.calibre_web_admin_password.path})"
    '')
  ];

  # Owned by the nixos user so rsync over SSH works without root. Calibre-Web
  # only reads it, which world-readable permissions allow.
  systemd.tmpfiles.settings.calibreWebDirs.${library}.d = {
    mode = "0755";
    user = "nixos";
    group = "users";
  };
}
