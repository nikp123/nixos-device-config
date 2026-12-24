{ pkgs, ... }: {
  # Enable the kernel driver offering a network and a serial port
  boot.kernelModules = [ "libcomposite" "usb_f_ncm" "usb_f_acm" ];


  systemd.services.usb-gadget = {
    description = "Configure USB Composite Gadget (NCM + ACM)";
    wantedBy = [ "multi-user.target" ];
    after = [ "sys-kernel-config.mount" "systemd-modules-load.service" ];
    requires = [ "sys-kernel-config.mount" ];

    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "usb-gadget-start" ''
    	# Wait for the MUSB UDC to probe (it may defer until sun6i-dma is loaded).
    	i=0
    	while [ "$i" -lt 50 ] && [ ! -e /sys/class/udc/musb-hdrc.2.auto ]; do
    	  sleep 0.1
    	  i=$((i + 1))
    	done

    	# By default the boards USB port runs as host, this reverses the direction and allows you
    	# to use a USB male-to-male cable to connect to the device
    	echo peripheral > /sys/devices/platform/soc/5100000.usb/musb-hdrc.2.auto/mode

    	G=/sys/kernel/config/usb_gadget/g1
    	if [ ! -d "$G" ] || [ -z "$(cat "$G/UDC" 2>/dev/null)" ]; then
    	  mkdir -p "$G"
    	  echo 0x1d6b > "$G/idVendor"
    	  echo 0x0104 > "$G/idProduct"
    	  echo 0x0100 > "$G/bcdDevice"
    	  echo 0x0200 > "$G/bcdUSB"

    	  mkdir -p "$G/strings/0x409"
    	  echo "fedcba9876543210" > "$G/strings/0x409/serialnumber"
    	  echo "Allwinner"        > "$G/strings/0x409/manufacturer"
    	  echo "T95 USB NCM"      > "$G/strings/0x409/product"

    	  mkdir -p "$G/configs/c.1/strings/0x409"
    	  echo "NCM + ACM" > "$G/configs/c.1/strings/0x409/configuration"
    	  echo 250 > "$G/configs/c.1/MaxPower"

    	  mkdir -p "$G/functions/ncm.usb0"
    	  echo 32 > "$G/functions/ncm.usb0/qmult"
    	  echo 8000 > "$G/functions/ncm.usb0/max_segment_size"
    	  [ -e "$G/configs/c.1/ncm.usb0" ] || ln -s "$G/functions/ncm.usb0" "$G/configs/c.1/"

    	  mkdir -p "$G/functions/acm.GS0"
    	  [ -e "$G/configs/c.1/acm.GS0" ] || ln -s "$G/functions/acm.GS0" "$G/configs/c.1/"

    	  echo "musb-hdrc.2.auto" > "$G/UDC"
    	fi
      '';
      ExecStop = pkgs.writeShellScript "usb-gadget-stop" ''
        echo "" > /sys/kernel/config/usb_gadget/g1/UDC || true
      '';
    };
  };

  # Enable shell access over that "serial" port
  systemd.services."serial-getty@ttyGS0" = {
    enable = true;
    wantedBy = [ "getty.target" ];
    serviceConfig.Restart = "always";
  };

  # You won't be able to connect to a "shared" network here
  # without these
  networking.firewall.interfaces."usb0" = {
    allowedUDPPorts = [ 53 67 ];
    allowedTCPPorts = [ 53 ];
  };
}
