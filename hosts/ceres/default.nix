# Edit this configuration file to define what should be installed on
# your system. Help is available in the configuration.nix(5) man page, on
# https://search.nixos.org/options and in the NixOS manual (`nixos-help`).

{ config, pkgs, ... }:

{
  imports =
    [ # Include the results of the hardware scan.
      ./hardware-configuration.nix
      # Disk layout (disko).
      ./disko.nix
      # Services this host runs.
      ../../modules/services/caddy.nix
      ../../modules/services/calibre-web.nix
      ../../modules/services/crosspoint-sync.nix
      ../../modules/services/forgejo.nix
      ../../modules/services/freshrss.nix
      ../../modules/services/gatus.nix
      ../../modules/services/grafana.nix
      ../../modules/services/hd-idle.nix
      ../../modules/services/homepage-dashboard.nix
      ../../modules/services/immich.nix
      ../../modules/services/kavita.nix
      ../../modules/services/navidrome.nix
      ../../modules/services/ntfy.nix
      ../../modules/services/nutritrace.nix
      ../../modules/services/opencloud.nix
      ../../modules/services/prometheus.nix
      ../../modules/services/readeck.nix
      ../../modules/services/restic.nix
      ../../modules/services/samba.nix
      ../../modules/services/shelly-plug.nix
      ../../modules/services/speedtest-tracker.nix
      ../../modules/services/suwayomi-server.nix
      ../../modules/services/tailscale.nix
      ../../modules/services/victorialogs.nix
    ];

  # Kept from the original installer-generated hardware config, which
  # nixos-generate-config no longer detects on the running system.
  boot.initrd.availableKernelModules = [ "usb_storage" "sd_mod" ];

  # The Intel Wireless-AC 9260 (Wi-Fi + Bluetooth) goes unused: the network
  # is on Ethernet and nothing uses Bluetooth. The BIOS can't turn it off,
  # so block both radios at boot. After NetworkManager, so its saved radio
  # state can't turn Wi-Fi back on; `nmcli radio wifi off` also sets that
  # saved state to off, so the two agree. Undo for a session with
  # `rfkill unblock all` and `nmcli radio wifi on`. Blacklisting iwlwifi
  # instead could leave the card without a driver to put it in a low-power
  # state.
  systemd.services.rfkill-block-radios = {
    description = "Turn off the unused Wi-Fi and Bluetooth radios";
    wantedBy = [ "multi-user.target" ];
    after = [ "NetworkManager.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = [
        "${pkgs.util-linux}/bin/rfkill block wlan bluetooth"
        "${pkgs.networkmanager}/bin/nmcli radio wifi off"
      ];
    };
  };

  # Use the systemd-boot EFI boot loader.
  boot.loader.systemd-boot.enable = true;
  # Show at most 10 generations in the boot menu (keeps /boot from filling).
  boot.loader.systemd-boot.configurationLimit = 10;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "ceres"; # Define your hostname.
  # networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Shared settings live in modules/common.nix.

  # Per-user packages for the nixos user on this host (not system-wide).
  users.users."nixos".packages = with pkgs; [
    claude-code
  ];

  # List packages installed in system profile.
  # You can use https://search.nixos.org/ to find more packages (and options).
  # environment.systemPackages = with pkgs; [
  #   vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
  #   wget
  # ];

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # List services that you want to enable:

  # Open ports in the firewall.
  # networking.firewall.allowedTCPPorts = [ ... ];
  # networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  # networking.firewall.enable = false;

  # Copy the NixOS configuration file and link it from the resulting system
  # (/run/current-system/configuration.nix). This is useful in case you
  # accidentally delete configuration.nix.
  # system.copySystemConfiguration = true;

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "26.11"; # Did you read the comment?

}
