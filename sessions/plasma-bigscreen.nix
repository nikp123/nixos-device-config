{ pkgs, lib, ... }: {
  security.rtkit.enable = true;

  services = {
    dbus = {
      enable = true;
      implementation = "broker";
    };

    flatpak.enable = true;

    # Required for greetd to work
    seatd.enable = true;
  };

  security.polkit.enable = true;

  users = {
    groups.kiosk = {};
    users.kiosk = {
      # Contain home folder within the waydroid base folder
      home = "/home/kiosk";

      group = "kiosk";

      isNormalUser = true;

      # Permissions that the user might need
      extraGroups = [
        "audio" # Allow user to access PulseAudio
        "seat"  # Allow to user to be part of a seat

        "input" # The service needs access to input devices
        "video" # Required for libVA m2m request driver to work
      ];
    };
  };

  environment.systemPackages = with pkgs; [
    kdePackages.plasma-bigscreen
    kdePackages.kdeconnect-kde
  ];

  networking.firewall = {
    enable = true;
    allowedTCPPortRanges = [
      { from = 1714; to = 1764; } # KDE Connect
    ];
    allowedUDPPortRanges = [
      { from = 1714; to = 1764; } # KDE Connect
    ];
  };


  # Enable the KDE Plasma Desktop Environment.
  services.desktopManager.plasma6.enable = true;
  services.displayManager = {
    autoLogin = {
      enable = true;
      user = "kiosk";
    };
    sddm = {
      enable = true;
      wayland.enable = true;
    };
    sessionPackages = [ pkgs.kdePackages.plasma-bigscreen ];
    defaultSession = "plasma-bigscreen-wayland";
  };

  # Set up the initial flatpak repo automatically
  systemd.services.flatpak-repo = {
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.flatpak ];
    script = ''
      flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    '';

    # Optionally, wait for an Internet connection before running this service
    # Otherwise rebuilds may fail if the network connection is restarted by the update
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
  };

  xdg.portal = {
    # Enable portals at random if the correct session is not found
    config.common.default = "*";

    enable = true;
    wlr.enable = true;
    extraPortals = with pkgs; [
      kdePackages.xdg-desktop-portal-kde
      xdg-desktop-portal-gtk
    ];
  };

  # IPtables fucking sucks, dont use it
  networking.nftables.enable = true;
}
