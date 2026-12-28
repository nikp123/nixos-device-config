{ ... }: {
  # Required for nix deployment tools to do their thing(tm)
  nix.settings.trusted-users = [ "@wheel" ];
}
