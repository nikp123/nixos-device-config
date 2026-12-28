{ ... }: {
  nixpkgs.config.allowUnfreePredicate = (pkg: true);
  nixpkgs.config.allowInsecurePredicate = (pkg: true);
}
