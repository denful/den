# Services as aspects: each one configures NixOS and emits the attribute
# values that describe it.
{
  den.aspects.web = {
    nixos.services.nginx.enable = true;
    servicePorts = [
      {
        service = "http";
        port = 80;
      }
      {
        service = "https";
        port = 443;
      }
    ];
    persist.directories = [ "/var/www" ];
  };

  den.aspects.postgres = {
    nixos.services.postgresql.enable = true;
    servicePorts = {
      service = "postgres";
      port = 5432;
    };
    persist.directories = [ "/var/lib/postgresql" ];
    backupTargets.postgres = {
      paths = [ "/var/lib/postgresql" ];
      keepDaily = 14;
    };
  };

  den.aspects.dns = {
    nixos.services.unbound.enable = true;
    servicePorts = [
      {
        service = "dns";
        port = 53;
        protocol = "udp";
      }
      {
        service = "dns";
        port = 53;
      }
    ];
  };
}
