What's this about?
---

Since I've started using NixOS ever since late 2022, I've run into the the need of having a NixOS configuration for a particular device in case I need to relatively quickly set up something. Starting from zero is a pain because you need to know how to properly generate the initram, device tree and various other crap needed for the thing to boot.

Repo structure
---

Each device gets it's on branch so look there if you want to find a particular device.

Currently supported:

  - T95 Max (H616 based) - 4GB RAM, 10/100mbps Ethernet, some Broadcom Wi-Fi thing


For details about each device and what hardware is working, go to that branches README.

AI disclosure
---

I literally cannot be bothered to put too much energy into this therefore this shit is mostly vibecoded to get it done quickly. Life is annoying. However I hope this proves useful. I've tested this mostly on my own hardware, nix flakes should be a relatively stable point to work off of in spite of that.

