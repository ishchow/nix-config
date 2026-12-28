{
  description = "NixOS homelab servers";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  inputs.disko.url = "github:nix-community/disko";
  inputs.disko.inputs.nixpkgs.follows = "nixpkgs";

  inputs.sops-nix.url = "github:Mic92/sops-nix";
  inputs.sops-nix.inputs.nixpkgs.follows = "nixpkgs";

  # KOSync reading-progress server for the e-reader (modules/services/crosspoint-sync.nix).
  inputs.crosspoint-sync.url = "github:crosspoint-reader/crosspoint-sync";
  inputs.crosspoint-sync.inputs.nixpkgs.follows = "nixpkgs";

  outputs = { nixpkgs, disko, sops-nix, crosspoint-sync, ... }:
    let
      mkHost = name: nixpkgs.lib.nixosSystem {
        modules = [
          disko.nixosModules.disko
          sops-nix.nixosModules.sops
          crosspoint-sync.nixosModules.crosspoint-sync
          ./modules/common.nix
          ./hosts/${name}
        ];
      };
    in {
      nixosConfigurations = {
        ceres = mkHost "ceres";
      };
    };
}
