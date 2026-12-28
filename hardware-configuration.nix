{
  config,
  lib,
  pkgs,
  modulesPath,
  flakes,
  ...
}:

let
  patchedKernel = flakes.nikpkgs.packages.${pkgs.stdenv.hostPlatform.system}.linux-tvbox-sbc-patched;
  linuxPackages = pkgs.linuxPackagesFor patchedKernel;
  kernel = linuxPackages.kernel;
  t95Modules = linuxPackages.callPackage ./modules { };

  # Compile the board DTS against the vendored 7.4-rc7 sun50i-h616.dtsi
  # instead of shipping a prebuilt DTB.
  compiledDtb = pkgs.deviceTree.compileDTS {
    name = "sun50i-h616-t95-axp313.dtb";
    dtsFile = ./dts/sun50i-h616-t95-axp313.dts;
    includePaths = [
      ./dts
      "${kernel.dev}/lib/modules/${kernel.modDirVersion}/source/include"
    ];
  };
  customDtbs = pkgs.runCommand "t95-dtbs" { } ''
    mkdir -p $out
    cp ${compiledDtb} $out/sun50i-h616-t95-axp313.dtb
  '';
in
{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # Matches the reference Debian install's 7.4 series (the testing branch
  # tracks the 7.4 release candidates, currently 7.4-rc7). The patched
  # tvbox/SBC kernel is built and cached by the nur-packages CI.
  boot.kernelPackages = linuxPackages;

  # Board DTS from the working Debian setup, compiled from source:
  # dts/sun50i-h616-t95-axp313.dts
  # (WiFi/mmc1, FD6551, AXP313, mmc2 disabled, EMAC1/AC300/PWM5/SID).
  hardware.deviceTree.enable = true;
  hardware.deviceTree.dtbSource = customDtbs;
  hardware.deviceTree.name = "sun50i-h616-t95-axp313.dtb";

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
    
    # HDMI related
    "sun8i_drm_hdmi"
    "dw_hdmi_cec"
    "dw_hdmi_i2s_audio"
    "snd_soc_hdmi_codec"
  ];
  boot.initrd.kernelModules = [ ];

  # Out-of-tree modules from the Debian setup, in load order.
  # h616_pwmclk must configure PWM5 before xpowers_acx00 / the AC300 probes.
  # brcmfmac is built from the patched kernel (tvbox/SBC kernel includes the
  # BCM43342 support), so no out-of-tree brcmfmac module is needed.
  boot.kernelModules = [
    "h616_pwmclk"
    "xpowers_acx00"
    "fd6551"
    "brcmfmac"
    # Broadcom UART Bluetooth (serdev, BCM43342 on uart1).
    "hci_uart"
    # Provides /dev/dma_heap/system, required by Android Codec2 in Waydroid.
    "system_heap"
    # Allwinner H616 CPU DVFS (reads cpu-speed-grade efuse, registers OPPs).
    "sun50i-cpufreq-nvmem"
  ];
  boot.extraModulePackages = [
    t95Modules.pwmclk
    t95Modules.fd6551
  ];

  # WiFi/Bluetooth firmware from the reference setup. The BCM43342 BT core
  # reports an unlisted subversion, so the kernel falls back to brcm/BCM.hcd.
  hardware.firmware = [
    (pkgs.runCommand "brcmfmac43342-sdio-firmware" { } ''
      install -Dm644 ${./firmware/brcm/brcmfmac43342-sdio.bin} \
        $out/lib/firmware/brcm/brcmfmac43342-sdio.bin
      install -Dm644 ${./firmware/brcm/brcmfmac43342-sdio.txt} \
        $out/lib/firmware/brcm/brcmfmac43342-sdio.txt
      install -Dm644 ${./firmware/brcm/BCM43342.hcd} \
        $out/lib/firmware/brcm/BCM43342.hcd
      install -Dm644 ${./firmware/brcm/BCM43342.hcd} \
        $out/lib/firmware/brcm/BCM.hcd
    '')
  ];

  # This board also has bluetooth on it
  hardware.bluetooth.enable = true;

  # Same kernel command line options as the working Debian boot.
  boot.kernelParams = [
    "earlycon"
    "console=ttyS0,115200"
    "clk_ignore_unused"    # Fix UART init failing
    "iomem=relaxed"        # Allow peek/poke
    "cma=256M"             # This reter defaults to only 32MB of VRAM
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
      "compress_algorithm=zstd"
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

  environment.systemPackages = with pkgs; [
    busybox   # For probing hardware registers
    evtest    # For probing input devices
  ];

  # Allow Vulkan to run on this board
  environment.variables.PAN_I_WANT_A_BROKEN_VULKAN_DRIVER = "1";

  swapDevices = [ ];

  nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";
}
