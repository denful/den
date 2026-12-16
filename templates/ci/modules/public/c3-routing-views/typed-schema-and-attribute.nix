# One type, two places: a user schema field and a Den attribute typed the same
# way take the same data to the same value, fill the same defaults and refuse
# the same bad value, for a nixpkgs type and for a Gen type. A schema field
# checks the instantiated entity; an attribute type checks one contribution.
{ denTest, lib, ... }:
let
  # The same shape in each family: a required login, a defaulted list.
  homeType = {
    nixpkgs =
      _:
      lib.types.submodule {
        options.login = lib.mkOption { type = lib.types.str; };
        options.directories = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
        };
      };
    gen =
      gm:
      gm.types.submodule {
        options.login = gm.mkOption { type = gm.types.str; };
        options.directories = gm.mkOption {
          type = gm.types.listOf gm.types.str;
          default = [ ];
        };
      };
  };
  # tux carries `data` as its schema field `home` and emits it as the
  # attribute `homeAttr`, exposed to igloo.
  fleet =
    family: data:
    { den, ... }:
    let
      t = homeType.${family} den.lib.schema.__gen.merge;
    in
    {
      den.schema.user.options.home = lib.mkOption { type = t; };
      den.hosts.x86_64-linux.igloo.users.tux.home = data;
      den.attributes.homeAttr = {
        description = "the same data, as an attribute";
        type = t;
      };
      den.policies.up =
        { user, ... }: [ (den.lib.policy.pipe.from "homeAttr" [ den.lib.policy.pipe.expose ]) ];
      den.schema.user.includes = [ den.policies.up ];
      den.aspects.tux.homeAttr = data;
      den.aspects.igloo.nixos =
        { homeAttr, ... }:
        {
          options.seenAttr = lib.mkOption { type = lib.types.raw; };
          config.seenAttr = homeAttr;
        };
    };
  both =
    family: data:
    denTest (
      { den, igloo, ... }:
      {
        imports = [ (fleet family data) ];
        expr = {
          schema = den.hosts.x86_64-linux.igloo.users.tux.home;
          attribute = builtins.head igloo.seenAttr;
        };
        expected = lib.genAttrs [ "schema" "attribute" ] (_: {
          login = "tux";
          directories = data.directories or [ ];
        });
      }
    );
  refused =
    family: read: msg:
    denTest (
      { den, igloo, ... }:
      {
        imports = [ (fleet family { login = 3; }) ];
        expr = read { inherit den igloo; };
        expectedError = {
          type = "ThrownError";
          inherit msg;
        };
      }
    );
  schemaField = "den\\.hosts\\.x86_64-linux\\.igloo\\.users\\.tux\\.home\\.login";
  attributeField = "den\\.attributes\\.homeAttr\\.\"tux at [^\"]*user=tux\"\\.login";
  readSchema = { den, ... }: den.hosts.x86_64-linux.igloo.users.tux.home.login;
  readAttribute = { igloo, ... }: (builtins.head igloo.seenAttr).login;
in
{
  flake.tests.typed-schema-and-attribute = lib.concatMapAttrs (family: _: {
    "test-${family}-defaults-filled-alike" = both family { login = "tux"; };
    "test-${family}-explicit-value-alike" = both family {
      login = "tux";
      directories = [ ".ssh" ];
    };
    "test-${family}-schema-field-refuses" = refused family readSchema schemaField;
    "test-${family}-attribute-refuses" = refused family readAttribute attributeField;
  }) homeType;
}
