# Two hosts, each with one user. Every host gets the three consumers in
# consumers.nix and its users' persist and backupTargets values.
{ inputs, den, ... }:
{
  imports = [ inputs.den.flakeModule ];

  den.hosts.x86_64-linux.igloo.users.tux = { };
  den.hosts.x86_64-linux.iceberg.users.alice = { };

  den.default.nixos.system.stateVersion = "25.11";
  den.default.includes = [
    den.batteries.define-user
    den.batteries.hostname
    den.aspects.firewall
    den.aspects.persistence
    den.aspects.backups
    den.aspects.service-directory
  ];
}
