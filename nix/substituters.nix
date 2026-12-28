{
  # Kernel patch packages are built by the nur-packages GitHub CI.
  nix.settings = {
    extra-substituters = [ "https://nikpkgs.cachix.org" ];
    extra-trusted-public-keys = [
      "nikpkgs.cachix.org-1:d7+McnBrT0bzs/WEcd9DkjnQ3ov8mNQAzveaCCPGcJc="
    ];
  };
}
