{ pkgs, lib, ... }: let
  workgroup      = "WORKGROUP";
in {
  # Create SMB group
  users.groups.smb = {};

  services.samba = {
    enable = true;

    # Required for printing support
    package = pkgs.sambaFull;

    openFirewall = true;

    # Workgroup stuff
    nmbd.enable = true;

    settings = {
      temp = {
        "comment"     = "Temporary"; 
        "path"        = "/srv/smb";
        "public"      = "yes";
        "writable"    = "yes";
	"valid users" = "root";
      };

      global = {
        # workgroup = NT-Domain-Name or Workgroup-Name, eg: MIDEARTH
        inherit workgroup;

        # Enable SMB multichannel
        "server multi channel support" = "yes";

        # Update SMB version
        "min protocol" = "SMB2";

        # server string is the equivalent of the NT Description field
        "server string" = "t95";

        # Server role. Defines in which mode Samba will operate. Possible
        # values are "standalone server", "member server", "classic primary
        # domain controller", "classic backup domain controller", "active
        # directory domain controller".
        #
        # Most people will want "standalone server" or "member server".
        # Running as "active directory domain controller" will require first
        # running "samba-tool domain provision" to wipe databases and create a
        # new domain.
        "server role" = "standalone server";

        # This option is important for security. It allows you to restrict
        # connections to interfaces you desire SMB be reachable from.
        "interfaces"  = "lo end0 wlan0 usb0";
        "bind interfaces only" = "yes";

        # Uncomment this if you want a guest account, you must add this to /etc/passwd
        # otherwise the user "nobody" is used
        #"guest account" = "pcguest";
	"map to guest" = "bad user";

        # This tells Samba to use a separate log file for each machine
        # that connects
        "log file" = "/var/log/samba/%m.log";

        logging = "systemd";

        # Put a capping on the size of the log files (in Kb).
        "max log size" = 50;

        # Override NixOS's default block on the root account:
        "invalid users" = lib.mkForce [];

        # Specifies the Kerberos or Active Directory realm the host is part of
        #realm = MY_REALM

        # Kill unused connections
        #deadtime = 30

        # Efficient use of CPU
        "use sendfile" = "true";

        # Set minimum recievesize
        "min receivefile size" = 16384;

        # Reading/writing files asynchronously may improve performance instead of using synchronously writes
        "aio read size" = 1;
        "aio write size" = 1;

        # Cannot do UNIX/POSIX stuff with "follow symlinks" on
        "smb3 unix extensions" = "no";

        "server signing" = "default";
	"smb encrypt" = "off";

        # Printer stuff
        "load printers" = "yes";
        "printing"      = "cups";
        "printcap name" = "cups";

        # Set up default permissions for file creation
        "create mask"    = "0660";
        "directory mask" = "0770";
        "printable"      = "no"; # the default is not a printer

        # Shares can be found by other machines
        "browseable"  = "yes";

        # Allow execute on all despite permissions on the drive itself
        "acl allow execute always" = "True";
      };
    };
  };
  systemd.tmpfiles.rules = [
    "d /var/spool/samba 1777 root root -"
    "d /srv/smb 0777 root root -"
  ];
}
