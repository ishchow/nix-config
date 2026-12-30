# Kavita: reading server for PDFs, ebooks, comics and manga. https://www.kavitareader.com
# Port 5000 stays closed; reach it via https://kavita.ishaat.party (caddy.nix).
#
# Content lives in /srv/kavita, with one subfolder per Kavita library (see
# `libraries` below). Files are copied in over SSH as the nixos user and
# Kavita only reads them. Its own state (SQLite database, covers, cache) is
# in /var/lib/kavita.
#
# Kavita groups files into series by parsing filenames, falling back to the
# folder name. If a textbook gets grouped with the wrong one, put it in its
# own folder.
#
# The JWT signing key is the sops secret `kavita_token_key`. A new key only
# logs everyone out.
#
# kavita-setup creates the `admin` account, with the password from the sops
# secret `kavita_admin_password`, and the libraries listed below. Kavita
# only lets the first admin register itself, so the secret takes effect on
# first setup only; change the password in Kavita after that. Each library
# is created once and then left alone (a marker in the unit's state dir
# records it), so libraries edited or deleted in the UI aren't recreated,
# and later runs don't log in at all.
{ config, lib, pkgs, ... }:

let
  cfg = config.services.kavita;
  root = "/srv/kavita";
  api = "http://127.0.0.1:${toString cfg.settings.Port}/api";

  # Libraries created on first setup. To add one (e.g. manga, type 0), add an
  # entry; its folder is created and the library added on the next switch.
  # type: Manga = 0, Comic = 1, Book = 2.
  # fileTypes: Archive = 1, Epub = 2, Pdf = 3, Images = 4.
  # metadataProvider must be one Kavita allows for the type (Book: 2,
  # Hardcover; Manga: 3, Mangabaka). It's only used with Kavita+.
  libraries = [
    {
      name = "Textbooks";
      folder = "textbooks";
      type = 2;
      fileTypes = [ 2 3 ];
      metadataProvider = 2;
    }
  ];

  libraryBody = l: builtins.toJSON {
    id = 0;
    inherit (l) name type metadataProvider;
    folders = [ "${root}/${l.folder}" ];
    folderWatching = true;
    includeInDashboard = true;
    includeInSearch = true;
    manageCollections = true;
    manageReadingLists = true;
    allowScrobbling = false;
    allowMetadataMatching = false;
    enableMetadata = false;
    removePrefixForSortName = false;
    inheritWebLinksFromFirstChapter = false;
    defaultLanguage = "";
    fileGroupTypes = l.fileTypes;
    excludePatterns = [ ];
  };

  curl = "${lib.getExe pkgs.curl} -sS";
  jq = lib.getExe pkgs.jq;

  setup = pkgs.writeShellScript "kavita-setup" ''
    set -euo pipefail
    state=$STATE_DIRECTORY
    auth=$RUNTIME_DIRECTORY/auth

    pending=0
    ${lib.concatMapStrings (l: ''
      [ -e "$state/library-${l.folder}" ] || pending=1
    '') libraries}
    [ "$pending" = 1 ] || exit 0

    for _ in $(seq 60); do
      ${curl} -f -o /dev/null ${api}/health 2>/dev/null && break
      sleep 2
    done

    # Request bodies go through stdin and the auth header through a file, so
    # the password and token never show up in the process list.
    creds() {
      ${jq} -n --rawfile pw "$CREDENTIALS_DIRECTORY/admin_password" \
        '{username: "admin", password: ($pw | rtrimstr("\n"))}'
    }

    # 200 creates the admin; 400 means one already exists.
    code=$(creds | ${curl} -o /dev/null -w '%{http_code}' \
      -H 'Content-Type: application/json' -d @- ${api}/Account/register)
    case $code in
      200) echo "Created admin account" ;;
      400) ;;
      *) echo "Registering admin failed: HTTP $code" >&2; exit 1 ;;
    esac

    token=$(creds | ${curl} -f -H 'Content-Type: application/json' -d @- \
      ${api}/Account/login | ${jq} -r .token)
    printf 'Authorization: Bearer %s\n' "$token" > "$auth"
    unset token

    ${lib.concatMapStrings (l: ''
      if [ ! -e "$state/library-${l.folder}" ]; then
        exists=$(${curl} -f -H @"$auth" -G --data-urlencode ${lib.escapeShellArg "name=${l.name}"} \
          ${api}/Library/name-exists)
        if [ "$exists" != true ]; then
          ${curl} -f -o /dev/null -H @"$auth" -H 'Content-Type: application/json' \
            -d ${lib.escapeShellArg (libraryBody l)} ${api}/Library/create
          echo ${lib.escapeShellArg "Created library ${l.name}"}
        fi
        touch "$state/library-${l.folder}"
      fi
    '') libraries}
  '';
in
{
  sops.secrets.kavita_token_key = {
    restartUnits = [ "kavita.service" ];
  };
  sops.secrets.kavita_admin_password = { };

  services.kavita = {
    enable = true;
    settings = {
      IpAddresses = "127.0.0.1";
      Port = 5000;
      TokenKey = "@token_key@";
    };
    # Read by systemd (as root) and substituted at start.
    credentials.token_key = config.sops.secrets.kavita_token_key.path;
  };

  systemd.services.kavita-setup = {
    description = "Create Kavita's admin account and libraries";
    after = [ "kavita.service" ];
    requires = [ "kavita.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = setup;
      DynamicUser = true;
      StateDirectory = "kavita-setup";
      RuntimeDirectory = "kavita-setup";
      RuntimeDirectoryMode = "0700";
      LoadCredential = "admin_password:${config.sops.secrets.kavita_admin_password.path}";
    };
  };

  # Owned by the nixos user so files can be copied in over SSH without root.
  # Kavita only reads them, which world-readable permissions allow.
  systemd.tmpfiles.settings.kavitaDirs =
    let
      dir = {
        d = {
          mode = "0755";
          user = "nixos";
          group = "users";
        };
      };
    in
    { ${root} = dir; }
    // lib.listToAttrs (map (l: lib.nameValuePair "${root}/${l.folder}" dir) libraries);
}
