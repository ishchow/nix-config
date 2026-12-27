# Settings shared by every server in this flake.
{ pkgs, ... }:

{
  # Flakes and the new nix CLI.
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # Allow unfree packages (e.g. claude-code).
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    git
    neovim
  ];

  # SSH: key-based login only.
  services.openssh.enable = true;
  services.openssh.settings.PasswordAuthentication = false;
}
