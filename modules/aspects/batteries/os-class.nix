{ den, lib, ... }:
let
  description = ''
    The `os` class is a convenience for settings that should be forwarded
    into both `nixos` and `darwin` classes.

    This class is enabled by default.

    A host of another class gets no `os` content unless its class opts in
    with `den.classes.<name>.receivesOs = true`.

    # Usage

      den.aspects.my-host = {
        os.networking.hostName = "foo";
      };

      # a custom OS class opting in
      den.classes.systemManager = {
        description = "system-manager configuration";
        receivesOs = true;
      };

  '';
in
{
  den.classes.os.description = "Convenience class forwarding to both nixos and darwin";

  den.classes.nixos.receivesOs = true;
  den.classes.darwin.receivesOs = true;

  # Built-in policy: route os class content to the host's class.
  # Replaces os-host-fwd and os-user-fwd forward aspects.
  # Fires in every scope where host is bound (including user scopes),
  # routing per-scope os content to the host's target class.
  den.default.includes = [ den.policies.os-to-host ];

  den.policies.os-to-host =
    { host, ... }:
    # A synthetic host identity (a `user@host` home with no declared host) has
    # no OS class to route into; `host ? class` gates OS routing to real hosts.
    lib.optional (host ? class && (den.classes.${host.class}.receivesOs or false)) (
      den.lib.policy.route {
        fromClass = "os";
        intoClass = host.class;
        path = [ ];
      }
    );
}
