{ ... }: {
  nix = {
    # Save some disk space
    settings.auto-optimise-store = true;

    # Make nix rebuilds not painful to be going through
    daemonIOSchedPriority = 7;
    daemonIOSchedClass = "idle";
    daemonCPUSchedPolicy = "idle";

    # Again, clean up in order to save space.
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };

    # Keep built packages
    extraOptions = ''
      keep-outputs = true
      #keep-derivations = true
    '';
  };
}
