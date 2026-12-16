# Values `pipe.as` delivers into a typed Den attribute are checked against the
# target's type; the error names the pipe, its source attribute and scope.
{ denTest, lib, ... }:
let
  inherit (lib) types;
  portRecord = types.submodule {
    options.port = lib.mkOption { type = types.port; };
    options.proto = lib.mkOption {
      type = types.enum [
        "tcp"
        "udp"
      ];
      default = "tcp";
    };
  };
  # igloo (or iceberg, collected) emits servicePorts; a host policy on igloo
  # derives openPorts from it. `fw` reads openPorts; with `toFw`, the derived
  # values go to `fw` only and `other` reads the untargeted pool.
  fleet =
    {
      targetType,
      transform ? null,
      collect ? false,
      deferred ? false,
      toFw ? false,
    }:
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
      reader =
        name:
        { openPorts, ... }:
        {
          options.${name} = lib.mkOption { type = types.raw; };
          config.${name} = openPorts;
        };
    in
    {
      imports = [
        {
          den.aspects.${if collect then "iceberg" else "igloo"}.servicePorts =
            if deferred then
              { config, ... }:
              {
                port = if config.networking.firewall.enable then 80 else 81;
              }
            else
              { port = 80; };
        }
      ];
      den.hosts.x86_64-linux = {
        igloo = { };
        iceberg = { };
      };
      den.attributes.servicePorts.description = "ports services listen on";
      den.attributes.openPorts = {
        description = "ports to open";
        type = targetType;
      };
      den.policies.derive =
        { host, ... }:
        lib.optional (host.name == "igloo") (
          pipe.from "servicePorts" (
            lib.optional collect (pipe.collect ({ host, ... }: host.name == "iceberg"))
            ++ lib.optional (transform != null) (pipe.transform transform)
            ++ [ (pipe.as "openPorts") ]
            ++ lib.optional toFw (pipe.to [ den.aspects.fw ])
          )
        );
      den.schema.host.includes = [ den.policies.derive ];
      den.aspects.fw.nixos = reader "seenFw";
      den.aspects.other.nixos = reader "seenOther";
      den.aspects.igloo.includes = [
        den.aspects.fw
        den.aspects.other
      ];
    };
  cell =
    args: outcome:
    denTest (
      { igloo, ... }:
      {
        imports = [ (fleet args) ];
        expr = outcome.read or (c: c.seenFw) igloo;
      }
      // removeAttrs outcome [ "read" ]
    );
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
  label = "den\\.attributes\\.openPorts\\.\"pipe\\.as from servicePorts at host=igloo[^\"]*\"";
  toString' = p: "x${toString p.port}";
  defaulted = [
    {
      port = 80;
      proto = "tcp";
    }
  ];
in
{
  flake.tests.pipe-as-typed-target = {
    test-mistyped-value-refused = cell {
      targetType = types.port;
      transform = toString';
    } (throws "${label}' is not of type `16 bit unsigned integer");

    test-mistyped-field-refused = cell {
      targetType = portRecord;
      transform = p: { port = toString' p; };
    } (throws "${label}\\.port' is not of type `16 bit unsigned integer");

    test-well-typed-value-gets-defaults = cell {
      targetType = portRecord;
      transform = p: { inherit (p) port; };
    } { expected = defaulted; };

    # Control: an untyped target takes what the pipe makes.
    test-untyped-target-unchanged = cell {
      targetType = null;
      transform = toString';
    } { expected = [ "x80" ]; };

    test-collected-then-renamed-is-checked = cell {
      targetType = types.port;
      transform = toString';
      collect = true;
    } (throws "${label}' is not of type `16 bit unsigned integer");

    # With pipe.to, the checked values reach the targeted aspect only.
    test-targeted-mistyped-refused = cell {
      targetType = portRecord;
      transform = p: { port = toString' p; };
      toFw = true;
    } (throws "${label}\\.port' is not of type `16 bit unsigned integer");

    test-targeted-defaults-reach-target-only =
      cell
        {
          targetType = portRecord;
          transform = p: { inherit (p) port; };
          toFw = true;
        }
        {
          read = c: { inherit (c) seenFw seenOther; };
          expected = {
            seenFw = defaulted;
            seenOther = [ ];
          };
        };

    # A value that reads `config` is checked once the reader resolves it,
    # through a transform (a deferred group) and without one (a deferred thunk).
    test-deferred-transformed-refused-when-resolved = cell {
      targetType = types.port;
      transform = toString';
      deferred = true;
    } (throws "${label}' is not of type `16 bit unsigned integer");

    test-deferred-transformed-gets-defaults = cell {
      targetType = portRecord;
      transform = p: { inherit (p) port; };
      deferred = true;
    } { expected = defaulted; };

    test-deferred-renamed-gets-defaults = cell {
      targetType = portRecord;
      deferred = true;
    } { expected = defaulted; };

    test-deferred-renamed-refused-when-resolved = cell {
      targetType = types.str;
      deferred = true;
    } (throws "${label}' is not of type `string'");
  };
}
