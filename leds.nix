{ pkgs, ... }: let
  ledPath = "/sys/class/leds/fd6551::alarm";
  updateLed = pkgs.writeShellScript "update-led" ''
    if [ -n "$(${pkgs.systemd}/bin/systemctl --failed --plain --no-legend)" ]; then
      echo timer > ${ledPath}/trigger
    else
      echo none > ${ledPath}/trigger
      echo 0 > ${ledPath}/brightness
    fi
  '';
in {
  systemd.services.led-failed-watcher = {
    description = "Watch systemd D-Bus for failed units and toggle LED";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-logind.service" ];
    serviceConfig = {
      Restart = "always";
      ExecStartPre = "${updateLed}";
      ExecStart = pkgs.writeShellScript "watch-systemd-dbus" ''
      	while true; do
	  sleep 5
	  ${updateLed}
	done
      '';
    };
  };

  boot.kernelModules = [
    "ledtrig-netdev"
  ];

  systemd.tmpfiles.rules = [
    "w /sys/class/leds/fd6551::ethernet/trigger - - - - netdev"
    "w /sys/class/leds/fd6551::ethernet/device_name - - - - end0"
    "w /sys/class/leds/fd6551::ethernet/link - - - - 1"
    "w /sys/class/leds/fd6551::ethernet/rx - - - - 1"
    "w /sys/class/leds/fd6551::ethernet/tx - - - - 1"
    
    "w /sys/class/leds/fd6551::wifi/trigger - - - - netdev"
    "w /sys/class/leds/fd6551::wifi/device_name - - - - wlan0"
    "w /sys/class/leds/fd6551::wifi/link - - - - 1"
    "w /sys/class/leds/fd6551::wifi/rx - - - - 1"
    "w /sys/class/leds/fd6551::wifi/tx - - - - 1"

    "w /sys/class/leds/fd6551::play/trigger - - - - heartbeat"
    
    "w /sys/class/leds/fd6551::usb/trigger - - - - mmc0" # Change to disk-activity if it's SATA/IDE
    "w /sys/class/leds/fd6551::colon/trigger - - - - timer"
  ];

  services.cron = {
    enable = true;
    systemCronJobs = [
      "* * * * * root ${pkgs.coreutils}/bin/date '+\\%H\\%M' > /sys/devices/platform/fd6551/chars"
    ];
  };

  environment.systemPackages = with pkgs; [
    stress
  ];
}
