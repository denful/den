{
  lib,
  den,
  config,
  ...
}:
let
  inherit (den.lib.policy) resolve instantiate;
  inherit (config.acl) environments groups users;

  # A member of group G is also a member of every group listing G in `members`.
  closure =
    direct:
    map (g: g.key) (
      builtins.genericClosure {
        startSet = map (key: { inherit key; }) direct;
        operator =
          { key }:
          lib.mapAttrsToList (name: _: { key = name; }) (
            lib.filterAttrs (_: g: lib.elem key g.members) groups
          );
      }
    );

  gatesFor = environment: host: environment.system-access-groups ++ host.system-access-groups;

  canLogin =
    environment: host: user:
    lib.any (g: lib.elem g (gatesFor environment host)) (closure user.groups);

  posixGroups = user: lib.filter (g: lib.elem "posix" groups.${g}.labels) (closure user.groups);

  allHosts = lib.concatMap lib.attrValues (lib.attrValues den.hosts);
in
{
  # flake -> environment
  den.policies.to-environments =
    _:
    lib.mapAttrsToList (_: environment: resolve.to "environment" { inherit environment; }) environments;

  # environment -> host
  den.policies.environment-to-hosts =
    { environment, ... }:
    lib.concatMap (
      host:
      lib.optionals (host.environment == environment.name && host.intoAttr != [ ]) [
        (resolve.to "host" { inherit host; })
        (instantiate host)
      ]
    ) allHosts;

  # host -> user, for every user the gates admit
  den.policies.acl-users =
    { host, environment, ... }:
    map (user: resolve.to "user" { inherit user; }) (
      lib.filter (canLogin environment host) (lib.attrValues users)
    );

  den.schema.flake.includes = [ den.policies.to-environments ];
  den.schema.environment.includes = [ den.policies.environment-to-hosts ];
  # user-aspects lets each host take its admitted users' nixos content,
  # here the POSIX groups below.
  den.schema.host.includes = [
    den.policies.acl-users
    den.batteries.user-aspects
  ];

  # The environment walk replaces den's default host and user walks.
  den.schema.host.excludes = [ den.policies.host-to-users ];
  den.schema.flake-system.excludes = [
    den.policies.system-to-os-outputs
    den.policies.system-to-hm-outputs
  ];

  # Fires once per admitted user; the name keeps one entry per user and host.
  den.schema.user.includes = [
    (
      { host, user }:
      {
        name = "acl-posix-groups/${user.userName}@${host.name}";
        nixos = {
          users.users.${user.userName}.extraGroups = posixGroups user;
          users.groups = lib.genAttrs (posixGroups user) (_: { });
        };
      }
    )
  ];
}
