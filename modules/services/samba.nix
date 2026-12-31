# Samba: SMB file sharing, so /srv can be browsed and edited in Finder on the
# Mac. https://www.samba.org
# One share, `srv`, at smb://192.168.1.97/srv. That address works at home and,
# through the Tailscale subnet route (tailscale.nix), away from home too.
# The share accepts only the `nixos` user, and only from the LAN, the tailnet
# and localhost. Files written through it are owned by nixos:users with the
# same 0755/0644 permissions as files copied in over SSH, so services can
# still read them.
#
# Samba keeps its own password database, separate from the system's.
# `samba-password` below sets the nixos user's Samba password from the sops
# secret `samba_password` on every boot and whenever the secret changes.
#
# Avahi announces the share over mDNS, so `ceres` shows up in the Finder
# sidebar under Locations on the LAN.
{ config, ... }:

let
  smbUser = "nixos";
in
{
  sops.secrets.samba_password.restartUnits = [ "samba-password.service" ];

  services.samba = {
    enable = true;
    openFirewall = true; # TCP 139/445, UDP 137/138
    # NetBIOS name lookup is for old Windows clients; macOS finds the host
    # over mDNS (Avahi below) instead.
    nmbd.enable = false;
    settings = {
      global = {
        "server string" = config.networking.hostName;
        "server min protocol" = "SMB3";
        # LAN, tailnet (Tailscale's 100.64.0.0/10), localhost.
        "hosts allow" = "192.168.1.0/255.255.255.0 100.64.0.0/255.192.0.0 127.0.0.1";
        "hosts deny" = "0.0.0.0/0";
        # Only known users with the right password; no guest access.
        "map to guest" = "never";
        # No printers to share.
        "load printers" = "no";
        "printing" = "bsd";
        "printcap name" = "/dev/null";
        "disable spoolss" = "yes";
        # macOS support: keep Finder metadata and resource forks in extended
        # attributes instead of littering the share with ._ files, and allow
        # the characters macOS permits in filenames.
        "vfs objects" = "catia fruit streams_xattr";
        "fruit:aapl" = "yes";
        "fruit:metadata" = "stream";
        "fruit:model" = "MacSamba";
        "fruit:posix_rename" = "yes";
        "fruit:veto_appledouble" = "no";
        "fruit:nfs_aces" = "no";
        "fruit:wipe_intentionally_left_blank_rfork" = "yes";
        "fruit:delete_empty_adfiles" = "yes";
      };
      srv = {
        path = "/srv";
        browseable = "yes";
        "read only" = "no";
        "valid users" = smbUser;
        "force user" = smbUser;
        "force group" = "users";
        "create mask" = "0644";
        "directory mask" = "0755";
      };
    };
  };

  # Set the Samba password for the nixos user from the sops secret.
  systemd.services.samba-password = {
    description = "Set the Samba password for ${smbUser}";
    wantedBy = [ "samba-smbd.service" ];
    before = [ "samba-smbd.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      pw=$(< ${config.sops.secrets.samba_password.path})
      printf '%s\n%s\n' "$pw" "$pw" \
        | ${config.services.samba.package}/bin/smbpasswd -s -a ${smbUser} > /dev/null
    '';
  };

  services.avahi = {
    enable = true;
    openFirewall = true; # UDP 5353
    publish = {
      enable = true;
      userServices = true;
    };
    # Advertise the SMB share, with a Mac mini icon in Finder.
    extraServiceFiles.smb = ''
      <?xml version="1.0" standalone='no'?>
      <!DOCTYPE service-group SYSTEM "avahi-service.dtd">
      <service-group>
        <name replace-wildcards="yes">%h</name>
        <service>
          <type>_smb._tcp</type>
          <port>445</port>
        </service>
        <service>
          <type>_device-info._tcp</type>
          <port>0</port>
          <txt-record>model=Macmini</txt-record>
        </service>
      </service-group>
    '';
  };
}
