# T95 Max (H616) — USB OTG DMA Glue Handoff (SUPERSEDED)

Date: 2026-12-24 (final update: 2026-12-24)

> **FINAL STATUS: DMA glue patch was dropped.** The Sunxi MUSB DMA glue
> was debugged and made functional (notifier leak and RX double-buffer
> bugs fixed), but it did not improve TX throughput over PIO and made RX
> slower. It has been removed from `nikpkgs`; the patched kernel now only
> carries the BCM43342 `brcmfmac` patch. See section 11 for final results
> and cleanup state. This document is retained as debugging history.

---

## 1. TL;DR current state

- Board: T95 Max TV box, Allwinner **H616**, AXP313A PMIC, 4 GiB RAM, NixOS,
  Linux **7.4-rc7** from `nikpkgs` (`linux-tvbox-sbc-patched`).
- USB device port: H616 USB2.0 OTG / MUSB at physical **`0x05100000`**,
  used in **peripheral/gadget** mode (`drivers/usb/musb/sunxi.c`).
- Gadget configuration: **CDC-NCM + ACM** (`usb-peripheral.nix`), normally
  reachable from the host at `root@192.168.7.1` (password `password`).
- Ethernet fallback: AC300 EPHY on EMAC1, usually `end0` /
  `192.168.0.121`. Requires `h616_pwmclk` loaded before `dwmac_sun8i` probes.
- Serial console: `/dev/ttyUSB0`, 115200 8N1.
- **Final decision:** DMA glue dropped; kernel uses standard PIO MUSB path.
  `nikpkgs` commit `f0f0acf` removed `sunxi-musb-dma.patch`; the kernel
  package applies only `bcm43342.patch`. Device repo `flake.lock` points at
  `f0f0acf`. DMA-related DTS `dmas` and initrd `sun6i-dma` changes were
  removed from the device repo.
- The custom test kernel was removed from `/boot/nixos/custom-fix-Image`
  and extlinux was restored from backup; the board will use the rebuilt
  PIO kernel after the next local `nixos-rebuild` with the updated flake.

---

## 2. Repositories and exact commits

### Device configuration repo

Path: `/home/nikp123/nixos-device-config`

Important: this repo already had several uncommitted changes before this work
(network config experiments, brcmfmac module removal, board DTS edits, etc.).
Do not discard unrelated working-tree changes.

Relevant working-tree changes from this DMA work:

- `dts/sun50i-h616.dtsi`
  - Added `dmas` / `dma-names` to the `usbotg` node for EP1..EP4 TX/RX.
- `hardware-configuration.nix`
  - Added `"sun6i-dma"` to `boot.initrd.availableKernelModules`.
  - Changed `boot.initrd.kernelModules` from empty to `[ "sun6i-dma" ]`.
  - Added `"sun6i-dma"` to `boot.kernelModules` (belt-and-suspenders; the
    module is also loaded in initrd).
- `usb-peripheral.nix`
  - Added a small wait loop at the start of `usb-gadget-start` for
    `/sys/class/udc/musb-hdrc.2.auto` to appear before writing `peripheral`
    to the MUSB `mode` sysfs file.

Pre-existing local changes still in the working tree that are **not** part of
this DMA patch (leave them alone unless the user asks):

- `dts/sun50i-h616-t95-axp313.dts` modifications.
- `configuration.nix`, `flake.nix` staged/working changes.
- `smb-speed-test.nix`, `leds.nix` additions.
- Deletion of old `modules/brcmfmac/` source tree and
  `patches/musb-sunxi-larger-fifos.patch`.
- `flake.lock` is updated to the new `nikpkgs` commit.

### NUR / nikpkgs repo

Path: `/home/nikp123/Projects/git/setup/nur-packages`

Commit pushed to `origin/master`:

```text
71ae7eafcfb0dc91c38975b6a5c1185a15469661
linux-tvbox-sbc-patched: add sunxi MUSB DMA glue

This change was authored with an AI coding agent (DeepSeek V4.1 Flash via OpenCode)
under human direction and review.

Co-authored-by: DeepSeek-V4.1 Flash 1214 <ai@deepseek.com>
```

Note: The commit was amended after the first push, so the previous commit
`5afe1ee` was force-replaced. `origin/master` is now `71ae7ea`.

Files in `pkgs/linux-tvbox-sbc-patched/` now:

- `default.nix` — applies `bcm43342.patch` and `sunxi-musb-dma.patch`.
- `bcm43342.patch` — Broadcom BCM43342 support from earlier work.
- `sunxi-musb-dma.patch` — new DMA glue patch.

The old `musb-sunxi-larger-fifos.patch` was **deleted** from the NUR repo and
is no longer applied.

`flake.lock` in `/home/nikp123/nixos-device-config` now points `nikpkgs` to:

- `rev`: `71ae7eafcfb0dc91c38975b6a5c1185a15469661`
- `narHash`: `sha256-P8uek5HOIn6O/6PY+hpR1KnDWGd//SWtwdQp63vMtO4=`

CI cache: Cachix `nikpkgs` (`https://nikpkgs.cachix.org`). The patched kernel
derivation must be built and uploaded there before the board/rebuild host can
substitute it.

---

## 3. Why the previous patched kernel had no USB on the host

The previous `nikpkgs` kernel included `musb-sunxi-larger-fifos.patch`, which
changed `sunxi_musb_mode_cfg_4eps` from all-512-byte FIFOs to:

```c
MUSB_EP_FIFO_SINGLE(1, FIFO_TX, 2048);
MUSB_EP_FIFO_SINGLE(1, FIFO_RX, 2048);
/* EP2..EP4 stayed 512 each */
```

That was invalid for H616:

- H616 User Manual §9.4.1 says the USB2.0 OTG has **4 KB + 64 bytes** total
  FIFO RAM (4160 bytes).
- Original 4-EP table fits exactly:
  `64 (EP0) + 8 * 512 = 4160`.
- Patched table needed:
  `64 + 2*2048 + 6*512 = 7232`, exceeding 4160 by ~3 KB.
- Linux `fifo_setup()` checks against `1 << (SUNXI_MUSB_RAM_BITS + 2)`
  with `SUNXI_MUSB_RAM_BITS = 11`, i.e. **8192**, so it silently accepted the
  overflow.
- EP2..EP4 FIFO offsets landed past real FIFO RAM and wrapped/aliased into
  EP0/EP1, breaking control transfers/enumeration. The host saw no usable USB
  device.

That patch is now removed. The new kernel still uses the standard
512-byte-per-direction FIFO table.

---

## 4. Why DMA was added

Baseline USB NCM throughput on the board with mainline `sunxi-musb` PIO:

- host -> device: ~84 Mbps (10.5 MB/s)
- device -> host: ~110 Mbps (13.1 MB/s)

with MTU/max_segment_size 7986: ~92 / ~116-119 Mbps. CPU0 was heavily loaded
and `musb-hdrc.2.auto` was taking ~28.5k IRQs/s during transfer.

Mainline `drivers/usb/musb/sunxi.c` had:

```c
static struct dma_controller *
sunxi_musb_dma_controller_create(struct musb *musb, void __iomem *base)
{
    return NULL;
}
```

So it always fell back to PIO.

Hardware/docs show DMA is available:

- H616 User Manual §9.4.1:
  - “USB-OTG DMA interface can support external DMA controller…”
  - “Includes interface to an external Normal DMA controller for every EP.”
  - Block diagram shows `Device EP DRQ`.
- H616 User Manual §3.9 / Table 3-7:
  - 16-channel SoC DMA controller at `0x03002000`.
  - DRQ ports **30–34 = `OTG_EP1`…`OTG_EP5`** (used as source or destination).
- SoC DT already has `dma: dma-controller@3002000` compatible with
  `allwinner,sun50i-h616-dma` / `allwinner,sun50i-a100-dma`; Linux
  `drivers/dma/sun6i-dma.c` supports it.
- In the NixOS kernel config:
  - `CONFIG_USB_MUSB_HDRC=y`
  - `CONFIG_USB_MUSB_SUNXI=y`
  - `CONFIG_USB_MUSB_DUAL_ROLE=y`
  - `CONFIG_DMADEVICES=y`, `CONFIG_DMA_ENGINE=y`, `CONFIG_DMA_OF=y`
  - `CONFIG_DMA_SUN6I=m`

So PIO-only was a **kernel support limitation**, not a hardware limitation.

---

## 5. What the new `sunxi-musb-dma.patch` does

Patch file:
`/home/nikp123/Projects/git/setup/nur-packages/pkgs/linux-tvbox-sbc-patched/sunxi-musb-dma.patch`

Modified kernel files:

1. `drivers/usb/musb/musb_core.h`
   - Adds quirk bit `MUSB_DMA_SUNXI` as `BIT(10)`.

2. `drivers/usb/musb/musb_dma.h`
   - Adds `musb_dma_sunxi(musb)` helper checking the quirk.

3. `drivers/usb/musb/musb_gadget.c`
   - TX path (`txstate`): enables the existing Mentor/UX500-style DMA branch
     for `musb_dma_sunxi(musb)` too.
   - RX path (`rxstate`): reuses the UX500-style DMA branch for Sunxi.
     For normal NCM (`short_not_ok == false`) this results in per-packet
     mode-0 RX DMA with `transfer_size = min(remaining, fifo_count)`.
   - `musb_g_rx()` compile guards and short-packet/autoclear handling include
     `CONFIG_USB_MUSB_SUNXI`, so RX DMA completion acks/continues correctly.
   - Important: only the **gadget/peripheral** path is intended to use DMA;
     the `sunxi.c` allocator returns `NULL` if `musb->is_host`, so host-mode
     traffic intentionally remains PIO.

4. `drivers/usb/musb/sunxi.c`
   - Adds dmaengine-backed `struct dma_controller` implementation.
   - Defines 8 channels / names:
     `ep1out`, `ep1in`, `ep2out`, `ep2in`, `ep3out`, `ep3in`,
     `ep4out`, `ep4in`.
   - `sunxi_musb_dma_controller_create()`:
     - Uses `musb->controller->parent` as DT device (the `usbotg` node).
     - Gets FIFO physical base from the musb-hdrc platform resource
       (`0x05100000`).
     - Requests DMA channels via `dma_request_chan(dev, name)`.
     - Propagates `-EPROBE_DEFER` if `sun6i-dma` is not ready yet, allowing
       probe retry.
     - If no channels are available, returns `NULL` (PIO fallback).
   - `sunxi_musb_dma_channel_program()`:
     - Chooses 4-byte width when memory address + length are 4-byte aligned,
       2-byte for 2-byte, otherwise 1-byte.
     - FIFO peripheral address = `fifo_phys_base + epnum * 4`
       (matches `sunxi_musb_fifo_offset(epnum) = epnum * 4`).
     - TX (`transmit == true`): `DMA_MEM_TO_DEV` to FIFO.
     - RX: `DMA_DEV_TO_MEM` from FIFO.
     - Uses `dmaengine_slave_config`, `dmaengine_prep_slave_single`,
       `dmaengine_submit`, `dma_async_issue_pending`.
     - Configures both src/dst maxburst = 8; H616/A100 DMA supports bursts
       1/4/8/16.
   - `sunxi_musb_dma_callback()`:
     - Runs in dmaengine/virt-dma tasklet context.
     - Marks channel free, sets `actual_len = len`.
     - Takes `musb->lock`, emulates Mentor HSDMA TX-tail handling for
       mode-0 or non-packet-multiple TX lengths (clears DMAENAB/AUTOSET,
       clears DMAMODE, sets DMAENAB, sets TXPKTRDY), then calls
       `musb_dma_completion(musb, epnum, transmit)`.
   - `channel_alloc`: one channel per (epnum, direction), `max_len = 0x100000`,
     no allocation for host mode.
   - `channel_abort`/`channel_release`: call `dmaengine_terminate_async()` in
     atomic context and reset state.
   - `dma_controller_destroy`: calls `dmaengine_terminate_sync()` and
     `dma_release_channel()` for each requested channel.
   - `sunxi_musb_ops.quirks = MUSB_INDEXED_EP | MUSB_DMA_SUNXI`.

5. `arch/arm64/boot/dts/allwinner/sun50i-h616.dtsi`
   - Adds to `usbotg`:
     ```dts
     dmas = <&dma 30>, <&dma 30>,
            <&dma 31>, <&dma 31>,
            <&dma 32>, <&dma 32>,
            <&dma 33>, <&dma 33>;
     dma-names = "ep1out", "ep1in",
                 "ep2out", "ep2in",
                 "ep3out", "ep3in",
                 "ep4out", "ep4in";
     ```
   - The same DTSI change was applied to the device repo's vendored
     `dts/sun50i-h616.dtsi`, since that is what compiles the board DTB.

---

## 6. What has and has not been verified

Already verified:

- `sunxi-musb-dma.patch` applies cleanly to Linux 7.4-rc7 sources
  (dry-run with `patch -p1`).
- `drivers/usb/musb/sunxi.o` compiles cleanly for arm64 with the patched
  kernel config.
- `drivers/usb/musb/musb_gadget.o` compiles cleanly for arm64.
- Board DTS `sun50i-h616-t95-axp313.dts` compiles with the modified DTSI
  to a valid DTB (`dtc` succeeds; only pre-existing unit-address warning).
- NUR commit pushed; `flake.lock` updated to `71ae7ea`.

NOT verified yet:

- Runtime DMA operation on the H616.
- Actual gadget enumeration with the new kernel.
- DMA throughput gain.
- Stability under load / abort / dequeue paths.

---

## 7. Build / deploy workflow for the user

1. Wait for the NUR CI to build/cache `linux-tvbox-sbc-patched` for commit
   `71ae7ea` on Cachix (`nikpkgs`).
2. Rebuild/deploy the T95 NixOS configuration (user usually runs rebuilds
   themselves). If building from another host with the board reachable over
   Ethernet, the historical target was `root@192.168.0.121` with password
   `password`.
3. Reboot the board so the kernel, initrd module load, DTS, and
   `usb-gadget.service` start cleanly.
4. Reconnect USB to the host PC and check whether the NCM/ACM device appears.
   Remember live gadget re-enumeration can rename the host interface from
   `enp0s20u2` to `enp0s20u2i2`; the host MTU is not automatically set to 7986
   and requires host root:
   ```sh
   sudo ip link set <host-usb-iface> mtu 7986
   ```
5. Test NCM and compare throughput with baseline (~84/110 Mbps at MTU 1500).

---

## 8. First things to check on next boot

If serial or SSH (Ethernet or USB) is available, capture:

```sh
uname -a
cat /proc/device-tree/model
dmesg | grep -iE 'musb|sunxi-musb|dma|udc|gadget|acm|ncm|configfs|ep[1-4]'
ls -l /sys/class/udc/
cat /sys/class/udc/*/state      # expect "configured" when host connected
cat /sys/class/udc/*/current_speed
ls /sys/kernel/config/usb_gadget/g1/
cat /sys/kernel/config/usb_gadget/g1/UDC
systemctl status usb-gadget --no-pager
ip -br link
ip -br addr
ls /sys/class/net/
```

Expected new log lines:

- `sunxi musb DMA enabled (8 channels)` (or fewer if some channel requests
  fail; exact count may vary with DT/provider and should be noted).
- `musb-hdrc musb-hdrc.2.auto: ...` probe and UDC registration.
- No FIFO/memory overrun or DMA channel errors.
- `usb0` interface exists with MTU ~7986 if `max_segment_size=8000` is set
  and the gadget was freshly created.

On the host:

```sh
lsusb
dmesg | tail -100
ip -br link
sudo ip link set <usb-iface> mtu 7986
iperf3 -s                         # on board
iperf3 -c 192.168.7.1 -t 30       # host -> device
iperf3 -c 192.168.7.1 -t 30 -R    # device -> host
```

Also check `/proc/interrupts` for `sun6i-dma` and `musb-hdrc.2.auto` counts
and CPU load; compare with baseline notes in
`/tmp/opencode/HANDOFF-CDC-NCM-OPTIMIZATION.md`.

---

## 9. Debugging guide if USB is still missing or unstable

### A. UDC never appears / no `musb-hdrc.2.auto`

Check:

- Is `sun6i-dma` loaded? `lsmod | grep sun6i` or `dmesg | grep -i dma`.
- `hardware-configuration.nix` should have `"sun6i-dma"` in
  `boot.initrd.availableKernelModules`, `boot.initrd.kernelModules`, and
  `boot.kernelModules`.
- If `sunxi_musb_dma_controller_create()` returns `-EPROBE_DEFER`, the
  musb-hdrc device defers until the DMA provider appears. If the module never
  loads, MUSB stays deferred forever.
- Check the running DTB has the `dmas` / `dma-names` properties on `usbotg`.
  If they are absent, `dma_request_chan()` logs
  `sunxi musb: no DMA channel ep1out (...)` and returns no DMA channels,
  falling back to PIO — existing PIO gadget should still work (unless another
  bug was introduced).
- Check kernel log for `No DMA interrupt line` or `musb-hdrc ... failed`.

### B. Gadget exists but host cannot enumerate

- Confirm no FIFO overflow mistake was reintroduced: FIFO table must remain
  total ≤ 4160 bytes for H616 (`64 + 8 * 512`).
- Check dmesg for MUSB errors, DMA bus errors, `musb_g_tx`/`musb_g_rx` issues.
- Try forcing PIO to confirm kernel/gadget basics work:
  add `musb_hdrc.use_dma=0` to `boot.kernelParams` (or remove the
  `MUSB_DMA_SUNXI` quirk from `sunxi_musb_ops`) and rebuild. If PIO works,
  the issue is in DMA glue, not DT/UDC/configfs.

### C. DMA works one direction only

Current code paths differ by direction:

- TX (device -> host) uses bulk mode 1 `channel_program(..., mode=1, ...)`
  and the callback tail handling.
- RX (host -> device) normally uses per-packet mode 0 with length
  `min(remaining, fifo_count)`.
- To isolate, temporarily make `sunxi_musb_dma_channel_alloc()` return `NULL`
  when `!is_tx` (RX PIO only), or when `is_tx` (TX PIO only), and test.
  A TX-only or RX-only variant is a useful bisect.

### D. Throughput worse than PIO / high DMA overhead

- RX mode-0 DMA sets up one dmaengine descriptor per 512-byte USB packet;
  descriptor/tasklet overhead may outweigh savings on RX. This is expected to
  be the main risk. Potential improvements:
  - Use multi-packet RX only when safe (short_not_ok/mass storage style), or
    implement a custom DMA engine path that keeps a channel armed across
    packets.
  - Remove per-packet `dmaengine_slave_config` if profiling shows overhead.
  - Revisit FIFO rebalancing only within the 4160-byte budget (e.g. EP1
    1024/1024 and EP2 512/512 with smaller interrupt FIFOs), never 2×2048
    with EP2..EP4 at 512.
- TX mode-1 should be the bigger win if bulk split/combine is working.
- Check whether the DMA transfers actually occur (interrupt counters for
  `sun6i-dma`, debugfs `/sys/kernel/debug/dmaengine`, dmesg).

### E. Locking / callback race risks to review

These are the main correctness risks in the new patch if runtime issues appear:

- `sunxi_musb_dma_callback()` runs in a dmaengine/virt-dma tasklet. It takes
  `musb->lock` and calls `musb_dma_completion()`. Watch for deadlocks,
  IRQ-context warnings, or "scheduling while atomic".
- `channel_release()`/`channel_abort()` call `dmaengine_terminate_async()`
  under `musb->lock`; an old completion callback could theoretically race with
  a later reallocation of the same slot. Current code guards with
  `sc->active`, but there is no generation counter/synchronize in the atomic
  path. If random failures appear after dequeue/abort/reconfigure, consider
  adding a per-transfer token/generation or deferring recycle work.
- `dma_controller_destroy()` calls `dmaengine_terminate_sync()` in process
  context; that is fine, but verify no callback runs after `kfree(dma)`.
- `fifo_phys_base + epnum * 4` is assumed correct from the Sunxi MUSB layout
  comment (`0x00 - 0x17 fifo regs, 1 long per fifo`). If DMA never moves data,
  verify the correct FIFO register address for each endpoint (EP1 offset 0x4,
  EP2 0x8, EP3 0xc, EP4 0x10) and whether DRQ/IO mode needs different address
  or width/burst.
- H616 manual says OTG supports up to 8 user endpoints, but mainline sunxi
  glue uses the H3 fallback 4-endpoint FIFO table. The DT currently exposes
  only EP1..EP4 DMA channels (DRQ ports 30..33); port 34 is OTG_EP5 and unused.

---

## 10. Relevant existing notes / artifacts

- Consolidated older handoff: `/home/nikp123/nixos-device-config/ai/HANDOFF.md`
  (sections 1–9 still mostly valid for hardware/DT/NixOS; section 10 describes
  the old FIFO experiment and is superseded by this document).
- Detailed NCM performance/DMA notes:
  `/tmp/opencode/HANDOFF-CDC-NCM-OPTIMIZATION.md`
- H616 manual extracted text: `/tmp/opencode/h616.txt` and
  `/tmp/opencode/h616.pdf` (see §3.9 DMA, §9.4 USB2.0 OTG, Table 3-7 DRQ).
- Kernel 7.4-rc7 source used for compile check:
  `/nix/store/yzfnga2wxa0m6kkah213vrz789c4nh1z-source`
- Temporary modified build/compile test tree (can be deleted):
  `/tmp/opencode/ktest` (includes compile/DTB artifacts).
- Device repo firmware for BCM43342 still required under `firmware/brcm/`.
- Safety: never touch/probe Android eMMC; `mmc2` is disabled in DT. Only
  touch root SD `/dev/mmcblk0*` when it is the boot device. Do not restart or
  rebind the USB gadget or reinitialize network without informing the user;
  it re-enumerates on the host and can change host interface names.

---

## 11. Final outcome and cleanup (2026-12-24)

### Bugs found and fixed in the DMA patch (before dropping it)

1. **Probe deferral notifier leak** (`sunxi_musb_init`):
   `devm_extcon_register_notifier()` was registered on parent `glue->dev`,
   so a failed/deferred child `musb-hdrc` probe did not release it. On retry
   `sunxi_musb_init()` failed with `-EEXIST` and MUSB never registered a UDC.
   Fixed with explicit `extcon_register_notifier()` / unregister in
   `sunxi_musb_exit()` and the `phy_init()` error path.

2. **Rx DMA AUTOCLEAR on single-buffered endpoint** (`musb_gadget.c`):
   `MUSB_RXCSR_AUTOCLEAR` was set unconditionally for the Sunxi branch. H616
   EP1 RX is single-buffered; hardware could accept the next USB packet
   before the DMA completion tasklet ran, and `musb_g_rx()` then cleared
   `RXPKTRDY` and discarded the pending tail packet. This truncated NCM NTBs
   and caused `Wrong NTH SIGN` errors. Fixed by enabling `AUTOCLEAR` only
   for double-buffered endpoints (matching the Inventra path).

3. **Test kernel/Image must match exact kernel config**: the first locally
   built Image used a reduced config without `CONFIG_DEBUG_INFO_BTF_MODULES`
   / `CONFIG_RUST`, changing `struct module` size and rejecting all NixOS
   modules (`.gnu.linkonce.this_module section size must match...`). Use the
   exact board `/proc/config.gz` when doing local kernel experiments.

4. **Physical port**: T95 Max has two USB-A ports; only one is wired to the
   OTG/MUSB controller (`5100000.usb`). The host cable must be in the OTG
   port. Correct port enumerates `1d6b:0104 Multifunction Composite Gadget`.

### Final performance measurements (DMA working vs PIO)

With custom kernel built from exact board config and DMA glue working:

- Baseline PIO (old handoff): host→board ~84 Mbps, board→host ~110 Mbps.
- DMA kernel, host MTU 1500: host→board ~54 Mbps, board→host ~100 Mbps.
- Host MTU 7986: board→host ~115–140 Mbps; RX still ~44–54 Mbps.
- Raw ACM gadget measurement (ttyGS0/ttyACM2): board→host ~76.6 Mbps.
- TX experiments: `maxburst=16` and FIFO rebalance (EP1 1024 TX/RX, smaller
  interrupt FIFOs within 4160 B budget) both made no meaningful TX gain and
  regressed RX (~44–49 Mbps), then were reverted.
- TX at ~114 Mbps showed only ~1.4k musb/DMA IRQs/s and ~50% CPU0 load;
  descriptor overhead is not the TX bottleneck. The H616 MUSB OTG path
  appears to have a practical ~120–160 Mbps device-mode ceiling; RX per-packet
  mode-0 DMA is slower than PIO.
- NCM troubleshooting: board `usb0` IPv6 is disabled (`disable_ipv6=1`);
  use IPv4 (`usb-lan` profile on board gives `192.168.7.1/24`). Host
  `usb-test` NM profile on the laptop uses `192.168.7.2/24`. Board firewall
  usb0 allows only DNS TCP/UDP 53 and UDP 67 by default; stop firewall
  temporarily for iperf3 on 5201 if needed.

### Final repository / board state

- `nikpkgs` (`~/Projects/git/setup/nur-packages`):
  - Latest commit `f0f0acf` (signed, AI disclaimer): dropped
    `pkgs/linux-tvbox-sbc-patched/sunxi-musb-dma.patch`; `default.nix` now
    applies only `bcm43342.patch`. History still contains earlier DMA
    commits `71ae7ea`, `e677808`, `27e5afb` for reference.
- `~/nixos-device-config`:
  - `flake.lock` `nikpkgs` updated to `f0f0acf`.
  - Removed `dmas`/`dma-names` from `dts/sun50i-h616.dtsi`.
  - Removed `sun6i-dma` from `hardware-configuration.nix` initrd and
    `boot.kernelModules`.
  - `usb-peripheral.nix` still contains the UDC wait loop and gadget config.
- Board:
  - `/boot/extlinux/extlinux.conf` restored from
    `extlinux.conf.bak-20261224-084812` (`DEFAULT nixos-default`).
  - `/boot/nixos/custom-fix-Image` removed.
  - Board currently boots the old stock `nixos-default` kernel until a local
    rebuild with the updated flake (`f0f0acf`) installs the PIO kernel.
