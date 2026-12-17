# A typed Den attribute value is checked when its own host is evaluated, not
# when any host is (#904). A host fails on its own mistyped values, read or
# not, and on another host's value only when it reads it.
{ denTest, lib, ... }:
let
  ports = lib.types.submodule {
    options.service = lib.mkOption { type = lib.types.str; };
    options.port = lib.mkOption { type = lib.types.port; };
  };
  # Two hosts, a typed servicePorts, and a probe file on each host that reads
  # nothing from the attribute.
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.iceberg = { };
      den.attributes.servicePorts = {
        description = "ports a service listens on";
        type = ports;
      };
      den.default.nixos.environment.etc."probe".text = "ok";
    };
  bad = {
    service = "dns";
    port = "53";
  };
  # igloo collects iceberg's values and reads them.
  collectFromIceberg =
    { den, ... }:
    {
      den.policies.collect-iceberg =
        { host, ... }:
        lib.optional (host.name == "igloo") (
          den.lib.policy.pipe.from "servicePorts" [
            (den.lib.policy.pipe.collect ({ host, ... }: host.name == "iceberg"))
          ]
        );
      den.schema.host.includes = [ den.policies.collect-iceberg ];
      den.aspects.igloo.nixos =
        { servicePorts, ... }:
        {
          environment.etc."ports".text = builtins.toJSON servicePorts;
        };
    };
  throws = msg: {
    expectedError = {
      type = "ThrownError";
      inherit msg;
    };
  };
  notOfType =
    host: "den\\.attributes\\.servicePorts\\.\"${host} at host=${host}[^\"]*\"\\.port' is not of type";
in
{
  flake.tests.attribute-checks-own-host = {
    # (a) Nothing reads iceberg's mistyped value: igloo evaluates, iceberg fails.
    test-other-host-value-not-checked = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        den.aspects.iceberg.servicePorts = bad;
        expr = igloo.environment.etc."probe".text;
        expected = "ok";
      }
    );
    test-own-host-fails-on-its-value = denTest (
      { iceberg, ... }:
      {
        imports = [ base ];
        den.aspects.iceberg.servicePorts = bad;
        expr = iceberg.environment.etc."probe".text;
      }
      // throws (notOfType "iceberg")
    );

    # (b) igloo reads iceberg's value through a collecting policy: it fails,
    # naming iceberg's aspect and scope.
    test-reader-fails-on-collected-value = denTest (
      { igloo, ... }:
      {
        imports = [
          base
          collectFromIceberg
        ];
        den.aspects.iceberg.servicePorts = bad;
        expr = igloo.environment.etc."ports".text;
      }
      // throws (notOfType "iceberg")
    );

    # (c) A host's own mistyped value fails that host even when nothing reads it.
    test-own-unread-value-fails = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        den.aspects.igloo.servicePorts = bad;
        expr = igloo.environment.etc."probe".text;
      }
      // throws (notOfType "igloo")
    );

    # (d) A whole value that throws still fails every host: the fleet walk
    # forces each emitted value to weak head normal form, unchanged by #904.
    test-whole-value-throw-fails-every-host = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        den.aspects.iceberg.servicePorts = throw "whole servicePorts value";
        expr = igloo.environment.etc."probe".text;
      }
      // throws "whole servicePorts value"
    );

    # (e) Positive control: a contribution through den.default.includes is
    # still delivered and checked.
    test-default-include-contribution-delivered = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.aspects.ssh.servicePorts = {
          service = "ssh";
          port = 22;
        };
        den.default.includes = [ den.aspects.ssh ];
        den.aspects.igloo.nixos =
          { servicePorts, ... }:
          {
            environment.etc."ports".text = builtins.toJSON servicePorts;
          };
        expr = builtins.fromJSON igloo.environment.etc."ports".text;
        expected = [
          {
            service = "ssh";
            port = 22;
          }
        ];
      }
    );

    # (f) A config-dependent value from iceberg, collected into igloo, is
    # checked when igloo reads it.
    test-collected-config-value-fails-when-read = denTest (
      { igloo, ... }:
      {
        imports = [
          base
          collectFromIceberg
        ];
        den.aspects.iceberg.servicePorts =
          { config, ... }:
          {
            service = "dns";
            port = config.environment.etc."probe".text;
          };
        expr = igloo.environment.etc."ports".text;
      }
      // throws "servicePorts.*port' is not of type"
    );

    # (g) A config-dependent value nobody reads is never resolved, so it isn't
    # checked, before or after #904.
    test-unread-config-value-not-checked = denTest (
      { iceberg, ... }:
      {
        imports = [ base ];
        den.aspects.iceberg.servicePorts =
          { config, ... }:
          {
            service = "dns";
            port = config.environment.etc."probe".text;
          };
        expr = iceberg.environment.etc."probe".text;
        expected = "ok";
      }
    );
  };
}
