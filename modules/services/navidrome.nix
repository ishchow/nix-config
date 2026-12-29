# Navidrome: music streaming server (Subsonic API). https://www.navidrome.org
# Port 4533 stays closed; reach it via https://music.ishaat.party (caddy.nix).
# On first start (empty database) it creates the user `admin` with the
# password from the sops secret `navidrome_admin_password`.
{ config, lib, ... }:

let
  musicFolder = "/srv/music";
in
{
  sops.secrets.navidrome_admin_password = { };
  sops.templates."navidrome.env" = {
    content = "ND_DEVAUTOCREATEADMINPASSWORD=${config.sops.placeholder.navidrome_admin_password}";
    owner = config.services.navidrome.user;
    restartUnits = [ "navidrome.service" ];
  };

  services.navidrome = {
    enable = true;
    environmentFile = config.sops.templates."navidrome.env".path;
    settings = {
      Address = "127.0.0.1";
      Port = 4533;
      MusicFolder = musicFolder;
      # Folders searched for .m3u playlists to import. Navidrome requires
      # these to be relative to MusicFolder, so this is /srv/music/playlists.
      PlaylistsPath = "playlists";
      # Serve /metrics for Prometheus (prometheus.nix).
      Prometheus.Enabled = true;
    };
  };

  # The module would create the music folder as navidrome-only (700). Make it
  # owned by the nixos user so music can be copied in over SSH; navidrome only
  # needs to read it, which world-readable permissions allow.
  systemd.tmpfiles.settings.navidromeDirs = {
    ${musicFolder}.d = lib.mkForce {
      mode = "0755";
      user = "nixos";
      group = "users";
    };
    "${musicFolder}/playlists".d = {
      mode = "0755";
      user = "nixos";
      group = "users";
    };
  };
}
