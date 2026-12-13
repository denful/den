# An aspect function nested under a key of another aspect
# (`hosts.igloo.users.tux = { host, user }: { … }`), used directly as an
# entity's `aspect`, contributed nothing: the entity's `aspect` option takes its
# value as is, so the function stayed inside its definition wrapper and was
# never called. The same function included from an aspect always worked.
{ denTest, lib, ... }:
let
  common =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.schema.user =
        { user, ... }:
        {
          classes = lib.mkDefault [ "homeManager" ];
        };
      den.schema.host =
        { host, ... }:
        {
          includes = [ den.batteries.user-aspects ];
        };
    };
  userAspect =
    { den, ... }:
    {
      den.schema.user =
        { user, ... }:
        {
          aspect = lib.mkDefault den.aspects.people.users.${user.userName};
        };
    };
in
{
  flake.tests.nested-function-entity-aspect = {

    test-user-host-and-user-args = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        imports = [
          common
          userAspect
        ];
        den.aspects.people.users.tux =
          { host, user }:
          {
            nixos.users.users.${user.userName}.extraGroups = [ "disk-write" ];
            homeManager.home.sessionVariables.FROM = "hm-${host.name}";
          };
        expr = {
          groups = igloo.users.users.tux.extraGroups;
          hm = tuxHm.home.sessionVariables.FROM or null;
        };
        expected = {
          groups = [ "disk-write" ];
          hm = "hm-igloo";
        };
      }
    );

    test-user-only-user-arg = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          userAspect
        ];
        den.aspects.people.users.tux =
          { user, ... }:
          {
            nixos.users.users.${user.userName}.extraGroups = [ "disk-write" ];
          };
        expr = igloo.users.users.tux.extraGroups;
        expected = [ "disk-write" ];
      }
    );

    # The function's own includes resolve too.
    test-user-function-includes = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          userAspect
        ];
        den.aspects.base-user =
          { user, ... }:
          {
            nixos.users.users.${user.userName}.description = "Tux";
          };
        den.aspects.people.users.tux =
          { host, user }:
          {
            includes = [ den.aspects.base-user ];
          };
        expr = igloo.users.users.tux.description;
        expected = "Tux";
      }
    );

    test-host = denTest (
      { den, igloo, ... }:
      {
        imports = [ common ];
        den.aspects.sites.hosts.igloo =
          { host }:
          {
            nixos.networking.hostName = "via-${host.name}";
          };
        den.schema.host =
          { host, ... }:
          {
            aspect = lib.mkDefault den.aspects.sites.hosts.${host.name};
          };
        expr = igloo.networking.hostName;
        expected = "via-igloo";
      }
    );

    test-home = denTest (
      { den, config, ... }:
      {
        den.default.homeManager.home.stateVersion = "25.11";
        den.default.includes = [ den.provides.define-user ];
        den.homes.x86_64-linux.tux = { };
        den.aspects.people.homes.tux =
          { home, ... }:
          {
            homeManager.home.sessionVariables.FROM = "home-${home.name}";
          };
        den.schema.home =
          { home, ... }:
          {
            aspect = lib.mkDefault den.aspects.people.homes.${home.name};
          };
        expr = config.flake.homeConfigurations.tux.config.home.sessionVariables.FROM or null;
        expected = "home-tux";
      }
    );

    # A static nested attrset as the entity aspect worked before and is unchanged.
    test-static-nested-unchanged = denTest (
      { den, igloo, ... }:
      {
        imports = [
          common
          userAspect
        ];
        den.aspects.people.users.tux = {
          nixos.users.users.tux.extraGroups = [ "disk-write" ];
        };
        expr = igloo.users.users.tux.extraGroups;
        expected = [ "disk-write" ];
      }
    );
  };
}
