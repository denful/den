# The per-name form printed in From Flake to Den's "Bring existing modules across gradually".
{ den, ... }:
{
  den.schema.host.includes = [
    ({ host, ... }: den.batteries.import-tree (toString ../hosts + "/" + host.name))
  ];
  den.schema.user.includes = [
    ({ user, ... }: den.batteries.import-tree (toString ../users + "/" + user.name))
  ];
}
