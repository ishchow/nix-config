# Suwayomi-Server: manga server that runs Mihon (Tachiyomi) extensions.
# https://github.com/Suwayomi/Suwayomi-Server
# Port 4567 stays closed; reach it via https://manga.ishaat.party (caddy.nix).
# Read it with Tsumiru (any device) or the bundled web UI.
#
# The server is the source of truth for the manga library: installed
# extensions, library, categories, read progress, trackers and chapter
# downloads all live in /var/lib/suwayomi-server. It writes a Mihon-compatible
# backup (.tachibk) there every night (kept 14 days), which restic picks up
# with the rest of /var/lib.
#
# Manga you own as files (e.g. DeDRM'd volumes) go in /srv/manga, which
# Suwayomi serves as its Local source. Layout: one folder per series holding
# the chapter or volume archives (.cbz/.zip), plus an optional cover.jpg and
# details.json. After adding files, refresh the series' chapter list.
#
# Login: `admin`, with the password from the sops secret
# `suwayomi_admin_password`, set on every start. The module writes
# server.conf with envsubst at start, so `$SUWAYOMI_AUTH_PASSWORD` below is
# filled in from the env file then, and only the placeholder is in the store.
# (This relies on that detail of the nixpkgs module.)
{ config, ... }:

let
  localSource = "/srv/manga";
in
{
  sops.secrets.suwayomi_admin_password = { };
  sops.templates."suwayomi.env" = {
    content = "SUWAYOMI_AUTH_PASSWORD=${config.sops.placeholder.suwayomi_admin_password}";
    owner = config.services.suwayomi-server.user;
    restartUnits = [ "suwayomi-server.service" ];
  };

  services.suwayomi-server = {
    enable = true;
    settings.server = {
      ip = "127.0.0.1";
      port = 4567;
      localSourcePath = localSource;
      downloadAsCbz = true;
      extensionRepos = [
        "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json"
      ];
      # A login form in the web UI, and a session cookie for clients. This
      # version has no multi-user `ui_login` yet.
      authMode = "simple_login";
      authUsername = "admin";
      authPassword = "$SUWAYOMI_AUTH_PASSWORD";
    };
  };

  systemd.services.suwayomi-server.serviceConfig.EnvironmentFile =
    config.sops.templates."suwayomi.env".path;

  # Owned by the nixos user so files can be added over Samba or SSH;
  # Suwayomi only reads them, which world-readable permissions allow.
  systemd.tmpfiles.settings.suwayomiDirs.${localSource}.d = {
    mode = "0755";
    user = "nixos";
    group = "users";
  };
}
