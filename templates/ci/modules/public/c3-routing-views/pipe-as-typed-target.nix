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
  # igloo emits servicePorts and derives openPorts from it with `transform`.
  fleet =
    {
      targetType,
      transform,
      collect ? false,
    }:
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.hosts.x86_64-linux = {
        igloo = { };
        iceberg = { };
      };
      den.attributes.servicePorts.description = "ports services listen on";
      den.attributes.openPorts = {
        description = "ports to open";
        type = targetType;
      };
      imports = [
        {
          den.aspects.${if collect then "iceberg" else "igloo"}.servicePorts = {
            port = 80;
          };
        }
      ];
      den.policies.derive =
        { host, ... }:
        lib.optional (host.name == "igloo") (
          pipe.from "servicePorts" (
            lib.optional collect (pipe.collect ({ host, ... }: host.name == "iceberg"))
            ++ [
              (pipe.transform transform)
              (pipe.as "openPorts")
            ]
          )
        );
      den.schema.host.includes = [ den.policies.derive ];
      den.aspects.igloo.nixos =
        { openPorts, ... }:
        {
          options.seenOpen = lib.mkOption { type = types.raw; };
          config.seenOpen = openPorts;
        };
    };
  cell =
    args: outcome:
    denTest (
      { igloo, ... }:
      {
        imports = [ (fleet args) ];
        expr = igloo.seenOpen;
      }
      // outcome
    );
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
  label = "den\\.attributes\\.openPorts\\.\"pipe\\.as from servicePorts at host=igloo[^\"]*\"";
in
{
  flake.tests.pipe-as-typed-target = {
    test-mistyped-value-refused = cell {
      targetType = types.port;
      transform = p: "x${toString p.port}";
    } (throws "${label}' is not of type `16 bit unsigned integer");

    test-mistyped-field-refused = cell {
      targetType = portRecord;
      transform = p: { port = "x${toString p.port}"; };
    } (throws "${label}\\.port' is not of type `16 bit unsigned integer");

    test-well-typed-value-gets-defaults =
      cell
        {
          targetType = portRecord;
          transform = p: { inherit (p) port; };
        }
        {
          expected = [
            {
              port = 80;
              proto = "tcp";
            }
          ];
        };

    # Control: an untyped target takes what the pipe makes.
    test-untyped-target-unchanged = cell {
      targetType = null;
      transform = p: "x${toString p.port}";
    } { expected = [ "x80" ]; };

    test-collected-then-renamed-is-checked = cell {
      targetType = types.port;
      transform = p: "x${toString p.port}";
      collect = true;
    } (throws "${label}' is not of type `16 bit unsigned integer");
  };
}
