# To install the actual Android image, you'll have to follow the guide in the
# Releases page: https://github.com/WayDroid-ATV/waydroid-androidtv-builds/releases/tag/20260403
{ pkgs, lib, ... }: let
  systemctl = "${pkgs.systemd}/bin/systemctl";
  waydroid  = "${pkgs.waydroid}/bin/waydroid";

  waydroid-atv-image = with pkgs; with lib; stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "waydroid-atv-image";
    version = "20250811";
  
    src = fetchurl {
      url = "https://github.com/WayDroid-ATV/waydroid-androidtv-builds/releases/download/${finalAttrs.version}/lineage-20.0-${finalAttrs.version}-UNOFFICIAL-WayDroidATV_arm64.zip";
      hash = "sha256-s7KgxZQwgJnVm81Kno7kyf5Tn/r3COCLbdIEnrrF4o8=";
    };
  
    nativeBuildInputs = [ unzip ];
  
    sourceRoot = ".";
    dontPatchShebangs = true;
  
    # The archive contains system.img and vendor.img; unpackPhase extracts it,
    # then we just copy the results into $out.
    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r . $out/
      runHook postInstall
    '';
  
    meta = {
      description = "WayDroid Android TV 13 system image (LineageOS 20.0)";
      homepage = "https://github.com/WayDroid-ATV/waydroid-androidtv-builds";
      license = lib.licenses.asl20;
      platforms = [ "aarch64-linux" ];
    };
  });

  restartScript = pkgs.writeShellScriptBin "restart" ''
    # 1. Check if two services are up
    ${systemctl} is-active --quiet getty@tty1.service || FAIL=true
    ${systemctl} is-active --quiet waydroid-container.service || FAIL=true


    # Yes this line is slow but idk something about the cage service is wrong
    # and I can't be bothered to actually fix it -_-
    ${systemctl} kill -s SIGKILL getty@tty1
    ${systemctl} stop waydroid-container

    # nuke from orbit method because playing nice just doesn't work sometimes
    if [ $? -ne 0 ]; then
      ${systemctl} kill -s SIGKILL waydroid-container
    fi

    # Immediatelly restarting waydroid will cause it to crash
    # this just makes sure it's fully dead before we launch it again
    sleep 30

    ${systemctl} start waydroid-container

    # Give a tiny bit of time for the wayland container to be brought up
    sleep 1

    ${systemctl} start getty@tty1
  '';

  healthcheckScript = pkgs.writeShellScriptBin "healthcheck" ''
    # 1. Check if two services are up
    ${systemctl} is-active --quiet getty@tty1.service || FAIL=true
    ${systemctl} is-active --quiet waydroid-container.service || FAIL=true

    # 2. Curl command and IP validation
    # This regex checks for a basic IPv4 pattern (0-255.0-255.0-255.0-255)
    IP_REGEX="^([0-9]{1,3}\.){3}[0-9]{1,3}$"
    RESULT=$(${waydroid} shell -- curl -s --fail http://ifconfig.me)

    if [[ ! $RESULT =~ $IP_REGEX ]]; then
      echo "IP check failed: '$RESULT' is not a valid IP."
      FAIL=true
    fi

    # 3. Logic for failure: restart and wait
    if [ "$FAIL" = true ]; then
      echo "Healthcheck failed. Restarting target service..."

      # We can reuse these steps I guess
      ${restartScript}/bin/restart

      # Sleep 5 minutes before the next run (as part of the script or let the timer handle it)
      # To strictly follow "try again", we exit 1 so the timer triggers again later.
      exit 1
    fi

    echo "Healthcheck succeeded."
    exit 0
  '';
  transparent-cursor = pkgs.fetchFromGitHub {
    owner = "johnodon";
    repo = "Transparent_Cursor_Theme";
    rev = "22cf8e6b6ccbd93a7f0ff36d98a5b454f18bed77";
    sha256 = "sha256-wf5wnSiJsDqcHznbg6rRCZEq/pUneRkqFIJ+mNWb4Go=";
  };
in {
  # Fixes audio service crash
  # Works around issues 576 and 829
  boot.kernel.sysctl."kernel.pid_max" = 65535;

  # Automatically install Waydroid image
  environment.etc = {
    "waydroid-extra/images/system.img" = {
      source = "${waydroid-atv-image}/system.img";
    };
    "waydroid-extra/images/vendor.img" = {
      source = "${waydroid-atv-image}/vendor.img";
    };
  };

  security.rtkit.enable = true;

  services = {
    dbus = {
      enable = true;
      implementation = "broker";
    };

    pulseaudio = {
      enable = true;
      support32Bit = true;
    };

    # Required for greetd to work
    seatd.enable = true;
  };

  security.polkit.enable = true;

  services.getty.autologinUser = "kiosk";

  environment = {
    systemPackages = with pkgs; [
      cage
      foot
    ];
    loginShellInit = let
      fix_audio = ''
        #HDMI=alsa_output.pci-0000_01_00.1.hdmi-stereo
        #${pkgs.pulseaudio}/bin/pactl set-default-sink $HDMI
        #${pkgs.pulseaudio}/bin/pactl set-sink-mute $HDMI 0
        #${pkgs.pulseaudio}/bin/pactl set-sink-volume $HDMI 100%
      '';
      script = pkgs.writeShellScript "waydroid.sh" ''
        export XCURSOR_PATH="${transparent-cursor}/Transparent"
        ${fix_audio}
        while true; do
          cage -m last -- waydroid show-full-ui
          sleep 1
        done
      '';
    in ''
      [[ "$(tty)" = "/dev/tty1" ]] && ${script}
    '';
  };

  users = {
    groups.kiosk = {};
    users.kiosk = {
      # Contain home folder within the waydroid base folder
      home = "/home/kiosk";

      group = "kiosk";

      isNormalUser = true;

      # Permissions that the user might need
      extraGroups = [
        "audio" # Allow user to access PulseAudio
        "seat"  # Allow to user to be part of a seat

        "input" # The service needs access to input devices
        "video" # Required for libVA m2m request driver to work
      ];
    };
  };

  virtualisation.waydroid.enable = true;

  xdg.portal = {
    # Enable portals at random if the correct session is not found
    config.common.default = "*";

    enable = true;
    wlr.enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-wlr
      xdg-desktop-portal-gtk
    ];
  };

  systemd.services = {
    # When reinitializing the container, we need to correct the permissions to
    # match the user:group we're actually using
    waydroid-container = {
      preStart = ''
        if [ "$(stat -c '%U:%G' /home/kiosk)" != "kiosk:kiosk" ]; then
          echo "Home dir not owned by kiosk, fixing."
          # Waydroid state dir needs to be excluded because you'll mess up
          # Android's internal permissions.
          find /home/kiosk \
             \( -path /home/kiosk/.local/share/waydroid/data \) -prune \
             -o -exec ls {} + | less
        fi
      '';

      # Initialize the container if we haven't already
      postStart = ''
        ${pkgs.waydroid}/bin/waydroid init -f
      '';
    };

    # Checks whether the Waydroid network stack died and restarts Waydroid if it did.
    waydroid-healthcheck = {
      enable = true;
      description = "Check if waydroid is up. If it isn't, restart it.";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${healthcheckScript}/bin/healthcheck";
        User = "root";
      };
    };
    /**
      * Restart waydroid and the display manager at 3AM
      * because waydroid for some reason locks up after a certain
      * period of time and causes it to not be able to load videos
      * for some obscure reason.
      *
      * This is just a workaround to keep things going
    **/
    waydroid-restart = {
      enable = true;
      description = "Force a restart of the waydroid container and the session backing it";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${restartScript}/bin/restart";
        User = "root";
      };
    };
  };
  systemd.timers = {
    waydroid-healthcheck = {
      enable = true;
      description = "Wait 5 minutes, check waydroid and restart it if needed.";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        # Wait at least 5 minutes since bootup
        OnBootSec = "5min";
        # Ensures a 5-minute wait regardless of whether the last run succeeded or failed
        OnUnitInactiveSec = "30min";
        Unit = "waydroid-healthcheck.service";
      };
    };
    waydroid-restart = {
      enable = true;
      description = "Restarts Waydroid at a specific time";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "03:30"; # 3:30 AM
        Unit = "waydroid-restart.service";
      };
    };
  };

  # Tell NetworkManager to ignore the ethernet interface
  networking.networkmanager.unmanaged = [ "interface-name:waydroid0" ];

  # IPtables fucking sucks, dont use it
  networking.nftables.enable = true;
}
