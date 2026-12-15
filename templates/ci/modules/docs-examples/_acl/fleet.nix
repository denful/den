{ den, ... }:
{
  acl.environments = {
    prod = {
      domain = "example.com";
      system-access-groups = [ "admins" ];
    };
    dev = {
      domain = "dev.example.com";
      timezone = "Europe/Berlin";
      system-access-groups = [ "developers" ];
    };
  };

  acl.groups = {
    admins.description = "Log in anywhere";
    developers = {
      labels = [ "posix" ];
      members = [ "admins" ]; # every admin is a developer
    };
    wheel = {
      labels = [ "posix" ];
      members = [ "admins" ];
    };
    docker = {
      labels = [ "posix" ];
      members = [ "developers" ];
    };
    grafana-viewers.members = [ "developers" ];
  };

  acl.users = {
    tux.groups = [ "admins" ];
    alice.groups = [ "developers" ];
    bob.groups = [ "grafana-viewers" ];
  };

  den.hosts.x86_64-linux = {
    igloo.environment = "prod";
    iceberg = {
      environment = "dev";
      system-access-groups = [ "grafana-viewers" ]; # host-only gate
    };
  };

  den.aspects.environment-defaults.nixos =
    { environment, ... }:
    {
      networking.domain = environment.domain;
      time.timeZone = environment.timezone;
    };

  den.default.includes = [
    den.batteries.define-user
    den.batteries.hostname
    den.aspects.environment-defaults
  ];
}
