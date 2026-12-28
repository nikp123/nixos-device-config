T95 (Allwinner H616)
--- 

 A cheapo Android TV box ~~(which ships with malware by default)~~ that makes a surprisingly cheap SBC like thing if you put some elbow grease and tokens into it.


Specs
---
 - Quad Core ARMv8 CPU
 - 4GB of (LP?)DDR3
 - AXP313 power management
 - Mali graphics - works, both OpenGL ES 3.1 and Vulkan
 - 10/100Mbps ethernet - works
 - Broadcom Wi-Fi - works via custom driver, it's also a bluetooth thing but I've havent tested it
 - 64GB of internal EMMC - purposefully disabled because it crashes the kernel
 - SD card slot - works
 - 2 x USB 2.0 host - works
 - OTG works on USB1 but needs to be manually configured via sysfs and it's limited to 100Mbps. See usb-gadget.nix for the example.
 - Front LED display - works via custom driver. See leds.nix for examples on use.
 - HDMI - works thanks to in-progress patches, they're probably landing in 7.5
 - A/V jack - haven't tested
 - Video decode via Cedrus - H264 and H265 work (VP9 doesn't) albeit with some bugs, unable to do proper HW accelerated playback anywhere outside of mpv


Prerequisites
---

 - At least a 16GB SD card please. NixOS is big.

Install
---

1. First make sure your computer has nixos-instal-tools installed.

2. Create two partitions on your SD card

```
mkfs.ext2 -L"BOOT" /dev/mmcblk0p1
```

Make it a gigabyte or so, so it could hold a couple of generations.


```
mkfs.f2fs  -l ROOT -O extra_attr,inode_checksum,sb_checksum,compression /dev/mmcblk0p2
```

This one takes up the rest of the card.

3. Mount both of these into a rootfs like so:

```
mount /dev/mmcblk0p2 /mnt
mount /dev/mmcblk0p1 /mnt/boot
```

4. Copy the configuration to ``/mnt/etc/nixos``

5. Run ``nixos-install --flake /mnt/etc/nixos#t95``

6. Install the bootloader by flashing the provided ``u-boot-sunxi-with-spl.bin`` as such:

```
dd if=u-boot-sunxi-with-spl.bin of=/dev/mmcblk0 bs=1024 seek=8
```

7. Plug it into your T95 and enjoy.

NOTE: Change anything about this setup as you desire, this is just a simple setup for people who want to try out NixOS. This is meant to serve as a minimal working example.


Firmware files
---

 - Dumped firmware files from the included Android install
 - Device tree derived by agent from the device dump and various works done by the Armbian community


Maintenance
---

Whenever I feel like it. I cannot gurantee anything, I just posses this device and decided to share this for whoever needs it. It's vibe-coded mostly so not that good either, I suppose.

