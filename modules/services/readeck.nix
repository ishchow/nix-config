# Readeck: read-later app. Saves articles (text and images) with a reader
# view, highlights, labels and EPUB/OPDS export. https://readeck.org
# Port 8000 stays closed; reach it via https://later.ishaat.party (caddy.nix).
#
# The module copies a fresh config.toml from the store on every start, so the
# secret key comes from the environment (sops secret `readeck_secret_key`).
# Without it Readeck would make a new key each start and log everyone out.
# Changing it signs everyone out and invalidates app tokens.
#
# The `ishaat` account is created from config: `readeck user` creates the
# user, or updates it if it exists, with the password from the sops secret
# `readeck_password`. It runs on every start, so the password is reset to the
# secret each time; change it with `just secrets`, not in the web UI.
{ config, lib, pkgs, ... }:

let
  cfg = config.services.readeck;
  username = "ishaat";
in
{
  sops.secrets.readeck_secret_key = { };
  sops.secrets.readeck_password = {
    restartUnits = [ "readeck.service" ];
  };
  # systemd reads the env file as root, so root ownership is fine even with
  # the module's DynamicUser.
  sops.templates."readeck.env" = {
    content = "READECK_SECRET_KEY=${config.sops.placeholder.readeck_secret_key}";
    restartUnits = [ "readeck.service" ];
  };

  services.readeck = {
    enable = true;
    environmentFile = config.sops.templates."readeck.env".path;
    settings.server = {
      host = "127.0.0.1";
      port = 8000;
    };
  };

  systemd.services.readeck.serviceConfig = {
    LoadCredential = "password:${config.sops.secrets.readeck_password.path}";
    # Runs after the module's own pre-start, which writes config.toml.
    ExecStartPre = lib.mkAfter [
      (pkgs.writeShellScript "readeck-user" ''
        # `env:` makes readeck read the password from the environment, which
        # keeps it out of the process list.
        READECK_USER_PASSWORD=$(cat "$CREDENTIALS_DIRECTORY/password") \
          ${lib.getExe cfg.package} user -config config.toml \
            -u ${username} -p env:READECK_USER_PASSWORD
      '')
    ];
  };
}
