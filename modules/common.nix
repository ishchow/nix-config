# Settings shared by every server in this flake.
{ config, pkgs, ... }:

{
  imports = [ ./sops.nix ];

  # Flakes and the new nix CLI.
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Everything builds from the flake, so drop legacy channels and NIX_PATH.
  # `nix-shell -p` / `<nixpkgs>` stop working; use `nix shell nixpkgs#foo`.
  nix.channel.enable = false;

  # Weekly GC: keep the 10 newest system generations (matches the boot menu's
  # configurationLimit), however old they are, so a rollback target is always
  # there even after months without changes. nix-collect-garbage can only
  # prune by age, so trim the profile by count first, then let GC free the
  # store paths nothing references anymore. Also dedupe the store weekly.
  nix.gc = {
    automatic = true;
    dates = "weekly";
  };
  systemd.services.nix-gc.preStart = ''
    ${config.nix.package}/bin/nix-env --profile /nix/var/nix/profiles/system --delete-generations +10
  '';
  nix.optimise.automatic = true;

  # Allow unfree packages (e.g. claude-code).
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    btop
    git
    just
  ];

  # Neovim, also set as $EDITOR (used by `just secrets`, git, etc.).
  programs.neovim = {
    enable = true;
    defaultEditor = true;
  };

  networking.networkmanager.enable = true;

  time.timeZone = "America/Los_Angeles";

  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "en_US.UTF-8";
    LC_IDENTIFICATION = "en_US.UTF-8";
    LC_MEASUREMENT = "en_US.UTF-8";
    LC_MONETARY = "en_US.UTF-8";
    LC_NAME = "en_US.UTF-8";
    LC_NUMERIC = "en_US.UTF-8";
    LC_PAPER = "en_US.UTF-8";
    LC_TELEPHONE = "en_US.UTF-8";
    LC_TIME = "en_US.UTF-8";
  };

  # Keymap (US).
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # Same admin user on every machine.
  users.users."nixos" = {
    isNormalUser = true;
    description = "NixOs";
    extraGroups = [ "networkmanager" "wheel" ];
  };

  # SSH: key-based login only.
  services.openssh.enable = true;
  services.openssh.settings.PasswordAuthentication = false;
}
