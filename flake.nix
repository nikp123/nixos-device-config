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
    programsdb = {
      url = "github:wamserma/flake-programs-sqlite";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nikpkgs.url = "github:nikp123/nur-packages";
  };

  outputs =
    { self, nixpkgs, ... }@flakes:
    let
      system = "aarch64-linux";

      # left blank for now
      overlays = [];
    in
    {
      nixosConfigurations.t95 = nixpkgs.lib.nixosSystem {
        inherit system;
        specialArgs = {
	  inherit flakes overlays;
	  arch = system;
	};
        modules = [
          ./configuration.nix
        ];
      };
    };
}
