{ ... }: {
  imports = [
    ./administration.nix
    ./flakes.nix
    ./substituters.nix
    ./state-version.nix
    ./optimizations.nix
    ./overlay.nix
    ./platform.nix
    ./substituters.nix
    ./unfree.nix
  ];
}
