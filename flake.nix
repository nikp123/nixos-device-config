{
  nixConfig = {
    extra-substituters = [
      "https://nikpkgs.cachix.org"
    ];

    extra-trusted-public-keys = [
      "nikpkgs.cachix.org-1:d7+McnBrT0bzs/WEcd9DkjnQ3ov8mNQAzveaCCPGcJc="
    ];
  };

  description = "T95 Max (H616/AXP313) NixOS test configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nikpkgs = {
      url = "github:nikp123/nur-packages";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, nikpkgs }:
    let
      system = "aarch64-linux";
    in
    {
      nixosConfigurations.t95 = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = { inherit nikpkgs; };
        modules = [
          ./configuration.nix
        ];
      };
    };
}
