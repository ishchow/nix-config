{
  description = "NixOS homelab servers";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { nixpkgs, ... }:
    let
      mkHost = name: nixpkgs.lib.nixosSystem {
        modules = [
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
