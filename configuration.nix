{ config, pkgs, lib, flakes, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./leds.nix
    ./usb-peripheral.nix

    # Tweaking nix so it's pleasant to use
    ./nix

    # Pick one
    ./sessions/android.nix
    #./sessions/plasma-bigscreen.nix
  ];

  # U-Boot reads extlinux.conf from the FAT /boot partition and uses the
  # DTB selected by hardware.deviceTree.name in hardware-configuration.nix.
  boot.loader.grub.enable = false;
  boot.loader.generic-extlinux-compatible.enable = true;
  boot.loader.generic-extlinux-compatible.configurationLimit = 5;
  boot.loader.timeout = 3;

  networking.hostName = "t95";

  # Both end0/eth0 (AC300) and wlan0 use NetworkManager on the Debian setup.
  networking.networkmanager.enable = true;

  services.chrony.enable = true;

  # Serial console on ttyS0 (115200 8N1).
  systemd.services."serial-getty@ttyS0".enable = true;

  services.openssh = {
    enable = true;
    settings.PermitRootLogin = "yes";
  };

  environment.systemPackages = with pkgs; [
    iftop
    nmon
    htop
    iperf3
    fastfetch
    wget
    curl
  ];

  hardware.graphics = {
    enable = true;
    extraPackages = [
      flakes.nikpkgs.packages.${pkgs.stdenv.hostPlatform.system}.libva-v4l2-request
    ];
  };

  environment.sessionVariables.LIBVA_DRIVER_NAME = "v4l2_request";

  # Test login: root / password
  users.users.root.initialPassword = "password";

  # Keep the test closure small.
  documentation.enable = false;
}
