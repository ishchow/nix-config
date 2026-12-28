{
  description = "NixOS homelab servers";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  inputs.disko.url = "github:nix-community/disko";
  inputs.disko.inputs.nixpkgs.follows = "nixpkgs";

  outputs = { nixpkgs, disko, ... }:
    let
      mkHost = name: nixpkgs.lib.nixosSystem {
        modules = [
          disko.nixosModules.disko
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
