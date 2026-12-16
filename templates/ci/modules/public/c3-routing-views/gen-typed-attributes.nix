# A Den attribute's `type` can be a gen type as well as a nixpkgs `lib.types`
# type: gen types fold through gen-merge, with the same defaults, blame path,
# laziness and deferral as nixpkgs types.
{ denTest, lib, ... }:
let
  genHome =
    gm:
    gm.types.submodule {
      options.login = gm.mkOption { type = gm.types.str; };
      options.directories = gm.mkOption {
        type = gm.types.listOf gm.types.str;
        default = [ ];
      };
      options.extra = gm.mkOption {
        type = gm.types.lazyAttrsOf gm.types.str;
        default = { };
      };
    };
  # tux emits `value` for homeDirs, typed `type gm`, exposed up to igloo.
  fleet =
    { type, value }:
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.homeDirs = {
        description = "per-user home settings";
        type = type den.lib.schema.__gen.merge;
      };
      den.policies.ex =
        { user, ... }: [ (den.lib.policy.pipe.from "homeDirs" [ den.lib.policy.pipe.expose ]) ];
      den.schema.user.includes = [ den.policies.ex ];
      den.aspects.tux.homeDirs = value;
      den.aspects.igloo.nixos =
        { homeDirs, ... }:
        {
          options.hostSees = lib.mkOption { type = lib.types.raw; };
          config.hostSees = homeDirs;
        };
    };
  cell =
    args: check:
    denTest (
      { igloo, ... }:
      {
        imports = [ (fleet args) ];
        expr = check.read or (x: x) igloo.hostSees;
      }
      // removeAttrs check [ "read" ]
    );
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
  blame = field: "den\\.attributes\\.homeDirs\\.\"tux at [^\"]*user=tux\"\\.${field}";
in
{
  flake.tests.gen-typed-attributes = {
    test-defaults-filled =
      cell
        {
          type = genHome;
          value.login = "tux";
        }
        {
          expected = [
            {
              login = "tux";
              directories = [ ];
              extra = { };
            }
          ];
        };
    test-wrong-type-names-emitter =
      cell
        {
          type = genHome;
          value.login = 3;
        }
        (
          throws "${blame "login"}' is not of the expected type: expected type 'string' but value 3 is of type 'int'"
        );
    test-missing-field-names-emitter = cell {
      type = genHome;
      value = { };
    } (throws "${blame "login"}' is used but not defined");
    test-unknown-field-names-emitter = cell {
      type = genHome;
      value = {
        login = "a";
        typo = 1;
      };
    } (throws "${blame "typo"}' does not exist");
    # Only the top level is forced: a nested lazy value that throws reaches the
    # reader, and reading a sibling key works.
    test-nested-value-stays-lazy =
      cell
        {
          type = genHome;
          value = {
            login = "tux";
            extra = {
              ok = "fine";
              bad = throw "NESTED-FORCED";
            };
          };
        }
        {
          read = vs: (builtins.head vs).extra.ok;
          expected = "fine";
        };
    # A value that reads `config` is checked once resolved, against the
    # producer's config.
    test-deferred-value-checked-when-resolved =
      cell
        {
          type = genHome;
          value =
            { config, ... }:
            {
              login = config.home.username;
            };
        }
        {
          read = vs: (builtins.head vs).login;
          expected = "tux";
        };
    test-deferred-value-error-names-emitter = cell {
      type = genHome;
      value =
        { config, ... }:
        {
          directories = [ config.home.username ];
        };
    } (throws "used but not defined");
    # Control: a nixpkgs type keeps nixpkgs' own fold and message.
    test-nixpkgs-type-unchanged = cell {
      type =
        _:
        lib.types.enum [
          "tcp"
          "udp"
        ];
      value = "icmp";
    } (throws "is not of type `one of \"tcp\", \"udp\"'. Definition values:");
  };
}
