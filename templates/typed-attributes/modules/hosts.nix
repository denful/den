# igloo runs the web server and its database; iceberg runs DNS.
{ den, ... }:
let
  # Placeholder boot settings so the example builds anywhere. Replace them
  # with your machine's real filesystem and boot loader.
  placeholder = {
    boot.loader.grub.enable = false;
    fileSystems."/".device = "/dev/null";
    fileSystems."/".fsType = "auto";
  };
in
{
  den.aspects.igloo = {
    includes = [
      den.aspects.web
      den.aspects.postgres
    ];
    nixos = placeholder;
    persist.files = [ "/etc/machine-id" ];
  };

  den.aspects.iceberg = {
    includes = [ den.aspects.dns ];
    nixos = placeholder;
    persist.files = [ "/etc/machine-id" ];
    backupTargets.etc.paths = [ "/etc/nixos" ];
  };
}
