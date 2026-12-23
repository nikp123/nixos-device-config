{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:

let
  kernel = pkgs.linuxPackages_testing.kernel;
  t95maxModules = pkgs.linuxPackages_testing.callPackage ./modules { };

  # Compile the board DTS against the vendored 7.4-rc7 sun50i-h616.dtsi
  # instead of shipping a prebuilt DTB.
  compiledDtb = pkgs.deviceTree.compileDTS {
    name = "sun50i-h616-t95max-axp313.dtb";
    dtsFile = ./dts/sun50i-h616-t95max-axp313.dts;
    includePaths = [
      ./dts
      "${kernel.dev}/lib/modules/${kernel.modDirVersion}/source/include"
    ];
  };
  customDtbs = pkgs.runCommand "t95max-dtbs" { } ''
    mkdir -p $out
    cp ${compiledDtb} $out/sun50i-h616-t95max-axp313.dtb
  '';
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # Matches the reference Debian install's 7.4 series (the testing branch
  # tracks the 7.4 release candidates, currently 7.4-rc7).
  boot.kernelPackages = pkgs.linuxPackages_testing;

  # Board DTS from the working Debian setup, compiled from source:
  # dts/sun50i-h616-t95max-axp313.dts
  # (WiFi/mmc1, FD6551, AXP313, mmc2 disabled, EMAC1/AC300/PWM5/SID).
  hardware.deviceTree.enable = true;
  hardware.deviceTree.dtbSource = customDtbs;
  hardware.deviceTree.name = "sun50i-h616-t95max-axp313.dtb";

  # Root is f2fs on the SD card behind sunxi_mmc; PMIC supplies must be
  # present in the initrd for the card/regulators to probe.
  boot.initrd.availableKernelModules = [
    "sunxi_mmc"
    "mmc_block"
    "f2fs"
    "lz4hc_compress"
    "axp20x"
    "axp20x_i2c"
    "axp20x_regulator"
    "fixed"
    "nvmem_sunxi_sid"
    "sunxi_wdt"
  ];
  boot.initrd.kernelModules = [ ];

  # Out-of-tree modules from the Debian setup, in load order.
  # h616_pwmclk must configure PWM5 before xpowers_acx00 / the AC300 probes.
  # These currently need to be built against the NixOS kernel and supplied
  # through boot.extraModulePackages (and the brcmfmac 43342 patch applied
  # to the kernel) before networking/FD6551 will work on NixOS.
  boot.kernelModules = [
    "h616_pwmclk"
    "xpowers_acx00"
    "fd6551"
    "brcmfmac"
  ];
  boot.extraModulePackages = [
    t95maxModules.pwmclk
    t95maxModules.fd6551
    t95maxModules.brcmfmac
  ];

  # WiFi firmware from the reference setup.
  hardware.firmware = [
    (pkgs.runCommand "brcmfmac43342-sdio-firmware" { } ''
      install -Dm644 ${./firmware/brcm/brcmfmac43342-sdio.bin} \
        $out/lib/firmware/brcm/brcmfmac43342-sdio.bin
      install -Dm644 ${./firmware/brcm/brcmfmac43342-sdio.txt} \
        $out/lib/firmware/brcm/brcmfmac43342-sdio.txt
    '')
  ];

  # Same kernel command line options as the working Debian boot.
  boot.kernelParams = [
    "earlycon"
    "console=ttyS0,115200"
    "clk_ignore_unused"
  ];

  # Partition layout/labels from the reference Debian SD card:
  #   p1 vfat LABEL=BOOT -> /boot
  #   p2 f2fs LABEL=ROOT -> /
  fileSystems."/" = {
    device = "/dev/disk/by-label/ROOT";
    fsType = "f2fs";
    options = [
      "noatime"
      "background_gc=on"
      "nogc_merge"
      "discard"
      "discard_unit=block"
      "inline_xattr"
      "inline_data"
      "inline_dentry"
      "flush_merge"
      "barrier"
      "extent_cache"
      "mode=adaptive"
      "active_logs=6"
      "alloc_mode=reuse"
      "checkpoint_merge"
      "fsync_mode=posix"
      "compress_algorithm=lz4"
      "compress_log_size=2"
      "compress_mode=fs"
      "memory=normal"
      "errors=continue"
      "lookup_mode=perf"
      "user_xattr"
      "acl"
    ];
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT";
    fsType = "ext2";
    options = [
      "rw"
      "noatime"
    ];
  };

  swapDevices = [ ];

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
