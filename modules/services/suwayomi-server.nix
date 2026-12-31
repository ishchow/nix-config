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
# `suwayomi_admin_password`, set on every start (a password changed in the
# UI is undone on the next restart). The module writes
# server.conf with envsubst at start, so `$SUWAYOMI_AUTH_PASSWORD` below is
# filled in from the env file then, and only the placeholder is in the store.
# (This relies on that detail of the nixpkgs module.)
{ config, pkgs, ... }:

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
    # nixpkgs has 2.1.1867, which only reads the old `index.min.json` repo
    # format. Extension repos (keiyoushi) now publish only the newer
    # index.pb/index.json format, which needs 2.4. Drop this override once
    # nixpkgs has 2.4 or later.
    package = pkgs.suwayomi-server.overrideAttrs (finalAttrs: _: {
      version = "2.4.2373";
      src = pkgs.fetchurl {
        url = "https://github.com/Suwayomi/Suwayomi-Server/releases/download/v${finalAttrs.version}/Suwayomi-Server-v${finalAttrs.version}.jar";
        hash = "sha256-3QXVI8x4W3rPkMn+rAvITFPV+zr1qyozZTZG4gduUhc=";
      };
    });
    settings.server = {
      ip = "127.0.0.1";
      port = 4567;
      localSourcePath = localSource;
      downloadAsCbz = true;
      # Called `extensionRepos` before 2.4 (the nixpkgs module's option).
      extensionStores = [
        "https://github.com/keiyoushi/extensions/raw/repo/index.pb"
      ];
      # The WebView is a prebuilt Chromium (KCEF) it downloads at runtime,
      # which can't load on NixOS (no FHS libraries) and errors in a loop.
      # It's only needed by sources behind Cloudflare challenges; if one of
      # those is wanted, FlareSolverr (`flareSolverrEnabled`) is the way.
      kcefEnabled = false;
      # The web UI's own sign-in (JWT), which Tsumiru recommends.
      authMode = "UI_LOGIN";
      authUsername = "admin";
      authPassword = "$SUWAYOMI_AUTH_PASSWORD";
    };
  };

  systemd.services.suwayomi-server.serviceConfig = {
    EnvironmentFile = config.sops.templates."suwayomi.env".path;
    # It keeps working files (extension downloads, the served web UI) in
    # /tmp/Tachidesk. A private /tmp keeps that folder its own, so one left
    # by another user can't block it.
    PrivateTmp = true;
  };

  # Owned by the nixos user so files can be added over Samba or SSH;
  # Suwayomi only reads them, which world-readable permissions allow.
  systemd.tmpfiles.settings.suwayomiDirs.${localSource}.d = {
    mode = "0755";
    user = "nixos";
    group = "users";
  };
}
