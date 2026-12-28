{ pkgs, lib, flakes, ... }: {
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Use same flake for nix commands as the nixOS host
  # https://dataswamp.org/~solene/2022-07-20-nixos-flakes-command-sync-with-system.html
  nix.nixPath = (lib.attrsets.mapAttrsToList (
    name: value: "${name}=/etc/channels/${name}"
  ) flakes) ++ [
    "nixos-config=/etc/nixos/configuration.nix"
  ];
  environment.etc = lib.attrsets.concatMapAttrs (name: value:
    { "channels/${name}".source = value.outPath; }
  ) flakes;

  # Register all inputs in nix so you don't have to download them *again*
  nix.registry = let
    register = (name: value: { flake = value; });
  in builtins.mapAttrs register flakes;

  # Make command-not-found work with flakes
  programs.command-not-found.dbPath = flakes.programsdb.packages.${pkgs.stdenv.hostPlatform.system}.programs-sqlite;
}
