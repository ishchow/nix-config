# Settings shared by every server in this flake.
{ pkgs, ... }:

{
  imports = [ ./sops.nix ];

  # Flakes and the new nix CLI.
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Weekly GC: drop generations older than 30 days (recent ones stay for
  # rollback), then free their store paths. Also dedupe the store weekly.
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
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
