# T95 Max (H616/AXP313) — Consolidated Handoff

Last updated: 2026-12-23

This document consolidates the earlier notes in `/tmp/opencode/HANDOFF-NIXOS.md`,
`/tmp/opencode/HANDOFF-4GB-RAM.md`, the Debian driver/device-tree work, and the
current NixOS flake work. It is intended for an agent taking over much later.

---

## 1. Current state at a glance

- Board: T95 Max TV box, Allwinner **H616**, PMIC **AXP313A**, 4 GiB RAM.
- Mainline-style DT model: `T95 (AXP313)`, compatible
  `mbox,t95-axp313`, `allwinner,sun50i-h616`.
- Two separate SD cards exist:
  - **Debian reference/development SD** — working reference setup; do not
    modify unless the user explicitly asks.
  - **NixOS test SD** — the current goal; the flake lives in
    `/home/nikp123/t95max-nixos`.
- Android eMMC must never be probed or touched from Linux. `mmc2` is disabled
  in the DT. Only touch the root SD card (`/dev/mmcblk0*` when it is the root
  device); device numbering can vary.
- Working reference hardware:
  - Ethernet: **EMAC1 + internal AC300 EPHY** (`end0`), needs the PWM5 bypass
    clock module `h616_pwmclk` loaded before the MAC/PHY probe.
  - WiFi: **BCM43342/1** on SDIO `mmc1` (`wlan0`), needs the patched
    `brcmfmac` chip ID/firmware support.
  - Front display: **FD6551** 7-segment display (out-of-tree `fd6551` module).
  - Serial console: `ttyS0`, 115200 8N1.
  - NTP: chrony on Debian, chrony enabled on NixOS.
- 4 GiB RAM fix is already applied to the U-Boot image on the working SD
  setup. Both reference Debian and current NixOS boots show 4 GiB
  (`MemTotal: 3998880 kB`, `Memory: 3899544K/4194304K available`, U-Boot
  `DRAM: 4 GiB`).
- Current NixOS network addresses observed during testing:
  - Ethernet DHCP: `192.168.0.121/24`
  - Debian WiFi was `192.168.18.60/24` on SSID `Cilindar` (5 GHz).
- Board root login on the NixOS test system: `root` / `password`
  (`users.users.root.initialPassword = "password"`).
- Host working dir: `/home/nikp123`; flake dir:
  `/home/nikp123/t95max-nixos`.

---

## 2. Host and serial/SSH tooling

Host is an x86_64 NixOS machine with Nix/determinate Nix and binfmt QEMU for
aarch64. No host python3 was assumed in the original notes; `perl` is
available.

### Serial

- Device: `/dev/ttyUSB0`, 115200 8N1.
- Serial console login: `root` / `password`.
- Log capture:
  ```sh
  setsid sh -c 'exec cat /dev/ttyUSB0 >> /tmp/opencode/h616-boot.log' </dev/null >/dev/null 2>&1 &
  ```
- The user often watches `tail -f /tmp/opencode/h616-boot.log` or has
  `screen /dev/ttyUSB0 115200` open. Do not steal a live `screen` session
  without coordinating; if it is stale, kill the specific screen PID.
- Safe capture stop (avoid `pkill -f` matching your own shell command line):
  ```sh
  pid=$(pgrep -f '^cat /dev/ttyUSB0$' || true)
  [ -n "$pid" ] && kill $pid
  ```
- Command runner:
  ```sh
  perl /tmp/opencode/serial_run.pl 'cmd1' 'cmd2' ...
  ```
  It logs in if needed and waits for a sentinel. The script logs to
  `/tmp/opencode/h616-boot.log`. Note: on NixOS the root prompt includes ANSI
  color codes, so `serial_run.pl`'s login detection may not recognize the
  prompt but still sends commands if already logged in.
- File transfer:
  ```sh
  perl /tmp/opencode/serial_xfer2.pl LOCAL.gz REMOTE
  ```
  `LOCAL.gz` must really be gzip; it gunzips the payload on the board to
  `REMOTE`. To transfer a `.ko.xz`, wrap it with `gzip -c foo.ko.xz > foo.ko.xz.gz`.
- **Never** run `blkid`, probe non-root block devices, or touch Android eMMC.

### SSH

- Once Ethernet is up, the NixOS test device is reachable at
  `192.168.0.121` as `root` (password `password` in the example config).
- Host has `/tmp/opencode/askpass.sh` which prints `password`, and an agent
  socket was used in the earlier 4 GiB work. SSH key/agent state may change
  over time; password login works with the example config.
- Example: `ssh root@192.168.0.121 'uname -a'`.

---

## 3. Debian reference SD (do not modify unless asked)

- Debian forky/sid, kernel **`7.4-arm64`** from experimental
  (`7.4~rc6-1~exp1`); older 7.3.9 kernel files remain in `/boot`.
- Root: f2fs `LABEL=ROOT` on `/dev/mmcblk0p2`.
- Boot: vfat `LABEL=BOOT` on `/dev/mmcblk0p1`, mounted at `/boot`.
- Boot flow: U-Boot 2026.01-rc5 reads `/boot/extlinux/extlinux.conf`.
  Working cmdline:
  `root=LABEL=ROOT rw earlycon console=ttyS0,115200 clk_ignore_unused`.
- Working DTB on Debian: `/boot/sun50i-h616-t95max-axp313.dtb`, built from
  `/tmp/opencode/h616-build/sun50i-h616-t95max-axp313.dts` (compiled final:
  `/tmp/opencode/h616-build/sun50i-h616-t95max-axp313-ac300.dtb`).
- Out-of-tree modules on Debian 7.4:
  - `/lib/modules/7.4-arm64/extra/h616_pwmclk.ko.xz`
  - `/lib/modules/7.4-arm64/extra/xpowers-acx00.ko.xz` (Debian lacked
    `CONFIG_XPOWERS_ACX00_PHY`; NixOS kernel 7.4-rc7 already builds it in-tree)
  - `/lib/modules/7.4-arm64/extra/fd6551.ko.xz`
  - Patched brcmfmac at `.../kernel/drivers/net/wireless/broadcom/.../brcmfmac.ko.xz`
- Load order via `/etc/modules-load.d/ac300.conf`:
  `h616_pwmclk`, then `xpowers_acx00`; `/etc/modules-load.d/fd6551.conf`: `fd6551`.
- Firmware installed on board `/lib/firmware/brcm/`:
  - `brcmfmac43342-sdio.bin` (361772 bytes)
  - `brcmfmac43342-sdio.txt` (2430 bytes, full Android vendor NVRAM)
  Host copies: `/tmp/opencode/fw43342.bin`, `/tmp/opencode/fw43342.txt`.
- Debian WiFi connected to SSID `Cilindar` at 5 GHz, 40 MHz, 150 Mbps PHY;
  NetworkManager profile had `802-11-wireless.band a` and
  `/etc/NetworkManager/conf.d/99-wifi-powersave-off.conf` with
  `wifi.powersave = 2`. The WiFi password is in the Debian SD's
  `/etc/NetworkManager/system-connections/Cilindar.nmconnection` (mode 600);
  it was not copied into the NixOS repo.
- BCM43342 is single-stream 802.11n, max 150 Mbps PHY; ~64 Mbps up / ~86 Mbps
  down measured with iperf3, near hardware/SDIO limit. Do not enable SDIO UHS
  modes without solving sample delay tuning.
- Earlier artifacts under `/tmp/opencode/`: `kroot74` (Debian 7.4 headers),
  `src74`, `linux_7.4.orig.tar.xz`, `brcm-src`, `fd-src`, `pwmclk`, `xp74`,
  `stage5`, etc. These are historical; the canonical NixOS sources are now in
  the flake directory.

---

## 4. 4 GiB RAM / U-Boot fix

- Problem was U-Boot proper seeing only 2 GiB because it could not read SPL's
  4096 MiB detection. Fix patch: `/tmp/opencode/u-boot-probe-full-dram.patch`
  (modifies `board/sunxi/board.c` `dram_init()` to probe up to
  `CONFIG_SUNXI_DRAM_MAX_SIZE` on ARM64).
- Patched U-Boot image:
  - `/tmp/opencode/uboot-src-4g/u-boot-sunxi-with-spl.bin`
  - copy: `/tmp/opencode/u-boot-sunxi-with-spl-4g.bin`
  - size 815901, starts `TOC0.GLH`, sha256
    `e9400e676d57235d38b5eaeb0c6bc74748246e8809781b0f8b9a50e122f188f3`.
  - Flashed at offset 8 KiB on the SD card (`dd` at 8192 bytes) and verified.
- Backups:
  - `/tmp/opencode/u-boot-sunxi-with-spl.orig.bin`
  - `/tmp/opencode/sd-boot-1m.orig.img`
  - on board: `/root/sd-boot-1m.img`, `/root/extlinux-backup-*`
- Full details: `/tmp/opencode/HANDOFF-4GB-RAM.md` and
  `/tmp/opencode/RESULT-4GB-RAM.md`.
- Any new NixOS SD bootloader must use this patched U-Boot image if all 4 GiB
  is required. U-Boot log should show `DRAM: 4096 MiB` / `DRAM: 4 GiB`.
- Memory test `memtest4g` passed 3 passes across physical memory up to
  ~0x13afc0000 with no corruption (`/tmp/opencode/memtest4g.c`,
  `/tmp/opencode/memtest4g`).

---

## 5. Device-tree facts

Canonical board DTS in the NixOS flake:
`/home/nikp123/t95max-nixos/dts/sun50i-h616-t95max-axp313.dts`.

The flake also vendors `sun50i-h616.dtsi` from the **7.4-rc7 kernel source**
(next to the board DTS) so the DTB is compiled from source against the kernel's
own dtsi and `dt-bindings` headers, rather than shipping a binary DTB. The DTS
also still matches the older working copy at
`/tmp/opencode/h616-build/sun50i-h616-t95max-axp313.dts`, which was built
against the U-Boot tree's dtsi.

Key DT contents that must be preserved:

- Root model `T95 (AXP313)`, compatible `mbox,t95-axp313`,
  `allwinner,sun50i-h616`.
- `aliases`: `ethernet0 = &emac1;`, `serial0 = &uart0;`.
- `chosen { stdout-path = "serial0:115200n8"; }`.
- `reg_vcc5v` fixed 5 V always-on.
- `reg_wifi_power` fixed 3.3 V, `enable-active-high`,
  `gpio = <&pio 6 18 GPIO_ACTIVE_HIGH>` (PG18 WL_REG_ON),
  `startup-delay-us = <200000>`.
- `wifi_pwrseq`: `mmc-pwrseq-simple`, RTC `CLK_OSC32K_FANOUT`,
  `x32clk_fanout_pin`.
- FD6551 node:
  ```dts
  fd6551: fd6551 {
      compatible = "allwinner,fd655_dev";
      clk-gpios = <&pio 8 11 GPIO_ACTIVE_HIGH>; /* PI11 */
      dat-gpios = <&pio 8 12 GPIO_ACTIVE_HIGH>; /* PI12 */
      status = "okay";
  };
  ```
- `ac300_clk`: fixed 24 MHz clock used by the AC300 package node; actual
  hardware clock is generated by the PWM5 bypass shim.
- `&codec` okay with `allwinner,audio-routing = "Line Out", "LINEOUT"`.
- `&emac0`: defined but **disabled** (RGMII PI pins collide with FD6551
  PI11/PI12); do not enable.
- EMAC1 at `0x05030000`, PA0–PA9 RMII (`rmii_pins`, function `emac1`,
  drive-strength 40), internal AC300 EPHY package:
  - `ethernet-phy-package@0` compatible
    `x-powers,ac300-ephy-package`, `clocks = <&ac300_clk>`,
    `vcc-supply = <&reg_dldo1>`, nvmem cell `ephy_configuration`.
  - child PHY compatible `ethernet-phy-id0044.1400`.
  - `&emac1 { phy-handle = <&ac300_ephy>; }`.
- `pwm_ac300` node at `0x0300a000`, compatible
  `allwinner,h616-ac300-ephy-clk`, `pclk`/`bus` clocks, reset, `pwm5_pin`
  on PA12.
- `&sid` nvmem cell `ephy_configuration: ethernet-phy-configuration@2c`
  `reg = <0x2c 2>`; actual SID bytes `03 01` (0x0103).
- `&mmc0` (SD): `cd-gpios = <&pio 8 16 GPIO_ACTIVE_LOW>` (PI16),
  `vmmc-supply = <&reg_dldo1>`; board only does 1-bit SD bus (kernel warns).
- `&mmc1` (SDIO WiFi): vmmc `reg_wifi_power`, vqmmc `reg_aldo1`,
  `mmc-pwrseq = <&wifi_pwrseq>`, `bus-width = <4>`, `non-removable`;
  child `sdio_wifi: wifi@1` with PG15 host-wake interrupt.
- `&mmc2` **disabled** (unreliable Android eMMC).
- `&r_i2c` AXP313 at `0x36`, compatible `x-powers,axp313a`, interrupt
  controller but **no `interrupts` property** (IRQ not wired; PC9 is eMMC D4).
  Regulators all `regulator-always-on`:
  - `aldo1` 1.8 V (`vcc1v8`)
  - `dldo1` 3.3 V (`vcc3v3`)
  - `dcdc1` 810–990 mV (`vdd-gpu-sys`)
  - `dcdc2` 810–1100 mV (`vdd-cpu`)
  - `dcdc3` 1360 mV (`vdd-dram`)
- `&pio` supplies: PA/PD/PH/PI via `reg_dldo1`, PC via `reg_aldo1`.
- `&ehci0/1`, `&ohci0/1`, `&gpu` (`mali-supply = <&reg_dcdc1>`), `&ir`,
  `&usbotg` (`dr_mode = "host"`), `&usbphy` okay.
- `&uart0` uses `uart0_ph_pins`.
- Do not add SDIO UHS properties (`sd-uhs-*`) to mmc1 without solving H616
  sample delay tuning; earlier tests caused brcmfmac MMIO errors/timeouts.

---

## 6. NixOS flake — current layout and behavior

Directory: `/home/nikp123/t95max-nixos`

```
flake.nix
flake.lock                  # nixpkgs nixos-unstable pinned to rev 23bf3288d87f...
configuration.nix
hardware-configuration.nix
dts/
  sun50i-h616-t95max-axp313.dts
  sun50i-h616.dtsi          # vendored from kernel 7.4-rc7
firmware/brcm/
  brcmfmac43342-sdio.bin
  brcmfmac43342-sdio.txt
modules/
  default.nix
  pwmclk/{h616_pwmclk.c,Makefile}
  fd6551/{fd6551.c,Makefile}
  brcmfmac/brcmfmac/...     # 7.4-rc7 brcmfmac sources, 43342 patched
  brcmfmac/include/...
```

### Flake / kernel

- `flake.nix` defines `nixosConfigurations.t95max` with
  `system = "aarch64-linux"`, nixpkgs `github:NixOS/nixpkgs/nixos-unstable`.
- `hardware-configuration.nix` sets
  `boot.kernelPackages = pkgs.linuxPackages_testing;` — at the pinned rev this
  is Linux **7.4-rc7**. The Debian reference is 7.4-rc6.
- Do **not** reintroduce the earlier x86_64→aarch64 `pkgsCross` specialArgs.
  The user's rebuild/Nix runs as aarch64 and failed to build an x86_64
  derivation ("platform mismatch"). Modules are built natively with the
  aarch64 stdenv now. If building on the x86_64 host via binfmt, it works but
  is slower.
- Kernel config in `linuxPackages_testing` already has:
  - `CONFIG_PHY_PACKAGE=y`
  - `CONFIG_XPOWERS_ACX00_PHY=m`
  - `CONFIG_STMMAC_ETH=m`, `CONFIG_DWMAC_SUN8I=m`
  - `CONFIG_BRCMFMAC=m` (unpatched for 43342 in-tree, but our extra module wins)
  - `CONFIG_MODULE_SIG=y` but `CONFIG_MODULE_SIG_FORCE` is not set;
    `CONFIG_MODVERSIONS` not set.
- The kernel's own `xpowers_acx00` module exists and auto-loads; it does not
  need to be packaged out-of-tree on NixOS. It needs `h616_pwmclk` loaded early
  so the PHY works when `dwmac_sun8i` probes.

### DTB compilation

`hardware-configuration.nix` compiles the board DTS at build time:

```nix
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
```

Then:

```nix
hardware.deviceTree.enable = true;
hardware.deviceTree.dtbSource = customDtbs;
hardware.deviceTree.name = "sun50i-h616-t95max-axp313.dtb";
```

- The board DTS includes `"sun50i-h616.dtsi"`; the vendored copy sits in
  `dts/` and uses `<dt-bindings/...>` from `kernel.dev/.../source/include`.
- The compiled DTB was verified to contain FD6551, mmc1/WiFi, AXP313,
  mmc2 disabled, EMAC1/AC300 package, SID ephy config, PWM5, SD cd-gpios.
- If the kernel is bumped beyond 7.4-rc7, refresh `dts/sun50i-h616.dtsi` from
  that kernel's source and re-check that all referenced labels/properties still
  exist.
- `pkgs.deviceTree.compileDTS` adds `-@` symbol info; normal.

### Out-of-tree modules

`modules/default.nix` builds three module packages with the kernel's kbuild:

- `pwmclk` → `h616_pwmclk.ko.xz`:
  - platform driver compatible `allwinner,h616-ac300-ephy-clk`.
  - maps PWM `0x0300a000`, enables bus clock/reset, sets PA12 `pwm5` pinmux via
    pinctrl, programs PCCR pair 2 source OSC24M, `/div_m=1`, gate on, bypass
    channel 5 on, PER bit 5, producing 24 MHz on PA12 for the AC300 PHY.
  - **Must load before `dwmac_sun8i` probes**, otherwise the MAC fails with
    `validation of rmii ... failed: -EINVAL` / `cannot attach to PHY`.
- `fd6551` → `fd6551.ko.xz`:
  - platform driver compatible `allwinner,fd655_dev`, bit-banged FD6551
    protocol using PI11/PI12 GPIOs, 180° segment rotation.
  - sysfs: `/sys/devices/platform/fd6551/{chars,brightness,icons}`;
    LEDs `/sys/class/leds/fd6551::{alarm,usb,play,pause,colon,ethernet,wifi}`.
  - defaults text `----`, brightness 8, icons 0.
- `brcmfmac` → `extra/brcmfmac.ko.xz` (plus optional `brcmfmac-wcc/cyw/bca`):
  - source copied from 7.4-rc7 kernel, patched with `BRCM_CC_43342_CHIP_ID
    43342`, `BRCMF_FW_DEF(43342, "brcmfmac43342-sdio")`, and
    `BRCMF_FW_ENTRY(BRCM_CC_43342_CHIP_ID, 0xFFFFFFFF, 43342)`.
  - installed under `extra/`; NixOS `aggregateModules` + depmod resolves
    `extra/brcmfmac.ko.xz` as the brcmfmac module (verified
    `/nix/store/...-linux-7.4-rc7-modules/.../modules.dep`), overriding the
    in-tree one for the SDIO alias.
  - `modules/default.nix` was previously tested to build all modules with
    kbuild `modules` / `modules_install` into
    `$out/lib/modules/${modDirVersion}/extra`.

### hardware-configuration.nix

Key settings:

- `boot.initrd.availableKernelModules`:
  `sunxi_mmc`, `mmc_block`, `f2fs`, `lz4hc_compress`, `axp20x`, `axp20x_i2c`,
  `axp20x_regulator`, `fixed`, `nvmem_sunxi_sid`, `sunxi_wdt`.
- `boot.kernelModules` in order:
  `h616_pwmclk`, `xpowers_acx00`, `fd6551`, `brcmfmac`.
- `boot.extraModulePackages = [ t95maxModules.pwmclk t95maxModules.fd6551
  t95maxModules.brcmfmac ];`
- `hardware.firmware` installs the two BCM43342 files from
  `firmware/brcm/`. NixOS compresses firmware with zstd; on board they appear
  under `/run/current-system/firmware/brcm/brcmfmac43342-sdio.{bin,txt}.zst`,
  which the kernel handles.
- `boot.kernelParams = [ "earlycon" "console=ttyS0,115200" "clk_ignore_unused" ]`.
- Filesystems (current NixOS test SD values in the file):
  - `/`: `device = "/dev/disk/by-label/ROOT"`, `fsType = "f2fs"`, options include
    `noatime`, `discard`, `inline_data`, `inline_dentry`, `compress_algorithm=lz4`,
    `compress_log_size=2`, `compress_mode=fs`, etc.
  - `/boot`: currently **`fsType = "ext2"`**, `device = "/dev/disk/by-label/BOOT"`,
    options `[ "rw" "noatime" ]` on the NixOS test SD.
  - Note: the original Debian reference `/boot` was **vfat**
    (`LABEL=BOOT`, options `fmask=0022`, `dmask=0022`, `codepage=437`,
    `iocharset=iso8859-1`, `shortname=mixed`, `utf8`, `errors=remount-ro`).
    The user changed the NixOS hardware config to ext2 for their test SD; check
    the actual partition format before merging into a different SD.
- `swapDevices = [ ];`
- `nixpkgs.hostPlatform = lib.mkDefault "aarch64-linux";`
- `imports = [ (modulesPath + "/installer/scan/not-detected.nix") ];`

### configuration.nix (example test config)

- Imports `./hardware-configuration.nix`.
- `boot.loader.grub.enable = false;`
- `boot.loader.generic-extlinux-compatible.enable = true;`
  (`configurationLimit = 5`, `boot.loader.timeout = 3`).
- `networking.hostName = "t95max";`
- `networking.networkmanager.enable = true;`
- `services.chrony.enable = true;`
- `systemd.services."serial-getty@ttyS0".enable = true;`
- OpenSSH enabled with `PermitRootLogin = "yes"`.
- `users.users.root.initialPassword = "password";`
- `environment.systemPackages`: `iftop`, `nmon`, `htop`, `iperf3`,
  `fastfetch`, `wget`, `curl` (user added some/all of these).
- `documentation.enable = false;`
- `system.stateVersion = "26.11";`
- No WiFi connection profile is configured declaratively yet. Use `nmtui` /
  `nmcli` on the board or add a NetworkManager profile (SSID `Cilindar`; copy
  the Debian `.nmconnection` or obtain the PSK from the user/Debian SD).
  Optional WiFi tuning: `802-11-wireless.band a` and
  `wifi.powersave = 2` in NetworkManager config.

### Build / deploy workflow

User runs rebuilds themselves (do not start long rebuilds without asking).
Working cycle is roughly:

```sh
# from the host or wherever the user's aarch64 Nix build runs
cd /home/nikp123/t95max-nixos
nixos-rebuild switch --flake .#t95max --target-host root@192.168.0.121
```

- The user noted their Nix is running/building as **aarch64**; avoid
  x86_64-only derivations (the earlier cross attempt failed platform mismatch).
- To test a new NixOS SD, the bootloader partition must contain the patched
  U-Boot (4 GiB fix) and extlinux config runs from `/boot/extlinux/`.
- After switching, **reboot** is required to verify boot-time module order
  (`h616_pwmclk` before `dwmac_sun8i`) and auto-load of the patched `brcmfmac`.

---

## 7. Verified debugging results (2026-12-22/23)

### Ethernet

- Initially NixOS boot showed:
  ```
  dwmac-sun8i 5030000.ethernet end0: validation of rmii with support 00000000,... failed: -EINVAL
  dwmac-sun8i 5030000.ethernet end0: cannot attach to PHY (error: -EINVAL)
  ```
  `xpowers_acx00` was present/bound to `stmmac-0:00` (`phy_id 0x00441400`) but
  `h616_pwmclk` was not present in the NixOS modules tree yet.
- Manually transferring/loading the NixOS-built `h616_pwmclk.ko.xz` produced:
  ```
  h616-ac300-ephy-clk 300a000.pwm: PWM5 bypass 24MHz clock enabled for AC300 PHY
  ```
- After unbinding/rebinding `dwmac-sun8i` (`5030000.ethernet`) post-pwmclk:
  ```
  dwmac-sun8i 5030000.ethernet end0: PHY [stmmac-0:00] driver [X-Powers AC200/AC300 EPHY] (irq=POLL)
  ... configuring for phy/rmii link mode
  ```
  `end0` went UP with carrier 1, DHCP `192.168.0.121/24`; SSH works.
- Therefore boot-time load order matters: `h616_pwmclk` must be available and
  loaded before the MAC/PHY probe. `boot.kernelModules` order is set accordingly.

### WiFi

- Initially:
  ```
  brcmfmac: brcmf_fw_alloc_request: Unknown chip BCM43342/1
  brcmf_ops_sdio_probe: F2 error, probe failed -12
  ```
  because in-tree 7.4-rc7 brcmfmac lacks chip ID 43342.
- Manually loading our out-of-tree patched `brcmfmac.ko.xz` (after
  `rmmod brcmfmac`) produced:
  ```
  brcmfmac: brcmf_fw_alloc_request: using brcm/brcmfmac43342-sdio for chip BCM43342/1
  brcmfmac: brcmf_c_preinit_dcmds: Firmware: BCM43342/1 wl0: Oct 18 2016 ... version 6.25.134.25 (r662387)
  ```
  `wlan0` appeared and `brcmfmac`, `brcmfmac_wcc`, `brcmutil`, `cfg80211`
  loaded. (`clm_blob`/`txcap_blob` missing warnings are harmless as on Debian.)
- The flake's module package builds this patched module; the generated
  modules tree's depmod maps `brcmfmac` to `extra/brcmfmac.ko.xz` and aliases
  work for SDIO hotplug/auto-load.
- No WiFi connection configured on NixOS yet; driver/firmware verified only.

### DTB source compilation

- `nix build ...hardware.deviceTree.package` succeeded from DTS with the
  vendored 7.4-rc7 `sun50i-h616.dtsi` and kernel-dev `dt-bindings`.
- Compared against the old working Debian DTB: new DTB has extra harmless
  mainline nodes (video codec, SRAM, labels) from the newer dtsi, and contains
  all board-specific nodes/properties listed in section 5.
- This was compile/contents verified; verify actual boot with the new DTB after
  the user's next rebuild/reboot.

### FD6551

- Module source compiled/tested on Debian 7.4; packaged in NixOS flake.
- Not yet explicitly verified on the NixOS boot after rebuild. Check:
  `dmesg | grep fd6551`, `/sys/devices/platform/fd6551/{chars,brightness,icons}`,
  `/sys/class/leds/fd6551::*/brightness`, display default `----`.

---

## 8. Open TODOs / next steps

1. Rebuild/deploy current flake on the NixOS SD and reboot. Verify over serial:
   - `uname -a` shows 7.4.x (testing; currently 7.4-rc7).
   - `cat /proc/device-tree/model` = `T95 (AXP313)`.
   - DTB nodes present: `fd6551`, `mmc1`/`wifi@1`, `mmc2` disabled,
     `ethernet@5030000` / `ethernet-phy-package`, `pwm@300a000`,
     `ethernet-phy-configuration@2c`.
   - `dmesg | grep -E 'h616|pwm|dwmac|stmmac|xpowers|brcm|fd6551|mmc'`.
   - `ip -br link` shows `end0` UP (Ethernet DHCP) and `wlan0`.
   - `free -h`/kernel log show ~4 GiB; U-Boot says `DRAM: 4 GiB`.
   - `timedatectl` reports chrony synchronized (needs network).
   - Display shows `----`; FD6551 sysfs/LEDs work.
2. Configure WiFi on NixOS (NetworkManager profile for `Cilindar`, or have the
   user connect via `nmtui`). If desired, mirror Debian tuning:
   5 GHz-only (`802-11-wireless.band a`) and powersave off
   (`wifi.powersave = 2`). Copy the Debian `.nmconnection` from the reference SD
   only when booted from Debian, with user permission.
3. Confirm NixOS SD bootloader has the patched 4 GiB U-Boot (current NixOS
   boot already showed 4 GiB, but keep this in mind if recreating the SD).
4. If kernel/lockfile is updated:
   - update `dts/sun50i-h616.dtsi` from the new kernel source,
   - recheck `CONFIG_XPOWERS_ACX00_PHY`, `CONFIG_PHY_PACKAGE`,
     `CONFIG_DWMAC_SUN8I`, `CONFIG_STMMAC_ETH`,
   - check whether mainline `brcmfmac` has gained 43342 support (if so the
     out-of-tree brcmfmac patch may be dropped),
   - check whether mainline H616 PWM support/`emac-25m` clock makes
     `h616_pwmclk` unnecessary (do not mix both approaches).
5. Do not modify the Debian reference SD unless requested; keep it as the
   recovery/reference card. Never probe the Android eMMC.

---

## 9. Important safety notes

- **Never** touch/probe Android eMMC. On Linux it may appear as `mmcblk1` or
  similar depending on boot; checking `/proc/mounts` is safe, `blkid`/probing
  non-root devices is forbidden. `mmc2` stays disabled in DT.
- Always know which SD card is booted before writing to `/boot`,
  bootloader sectors, or block devices. The user swaps cards between Debian,
  NixOS, and Android.
- When killing serial capture/screen, avoid `pkill -f` patterns that also
  match your own shell command line; kill specific PIDs.
- Keep generated NixOS artifacts in `/home/nikp123/t95max-nixos`; write to the
  NixOS SD only after the user coordinates a swap.
