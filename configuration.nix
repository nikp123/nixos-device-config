{ config, pkgs, lib, ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./leds.nix
    ./smb-speed-test.nix # Not relevant to this device but I wanted to test the SMB copying speed
    ./usb-peripheral.nix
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

  # Test login: root / password
  users.users.root.initialPassword = "password";

  # Keep the test closure small.
  documentation.enable = false;

  # Kernel patch packages are built by the nur-packages GitHub CI.
  nix.settings = {
    extra-substituters = [ "https://nikpkgs.cachix.org" ];
    extra-trusted-public-keys = [
      "nikpkgs.cachix.org-1:d7+McnBrT0bzs/WEcd9DkjnQ3ov8mNQAzveaCCPGcJc="
    ];
  };

  system.stateVersion = "26.11";
}
