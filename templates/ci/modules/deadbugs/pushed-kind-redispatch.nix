{ denTest, lib, ... }:
let
  # #857: a kind pushed onto the host's own scope (the microvm template's
  # microvm-host) re-ran every policy already dispatched there, so a policy's
  # include emitted once per kind.
  mk =
    {
      target,
      onAspect ? false,
    }:
    denTest (
      { den, igloo, ... }:
      let
        nixosMod =
          { host, ... }:
          {
            options.testList = lib.mkOption { type = lib.types.listOf lib.types.str; };
            config.testList = [ host.name ];
          };
        # Inline, so it has no name of its own and the gate cannot dedup a second firing.
        content =
          if onAspect then
            { host, ... }:
            {
              nixos = nixosMod;
            }
          else
            { nixos = nixosMod; };
      in
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.schema.host.includes = [
          den.policies.to-target
          den.policies.test
        ];
        den.policies.to-target = { host, ... }: [ (den.lib.policy.resolve.to target { inherit host; }) ];
        den.policies.test = { host, ... }: [ (den.lib.policy.include content) ];
        expr = igloo.testList;
        expected = [ "igloo" ];
      }
    );
in
{
  flake.tests.pushed-kind-redispatch = {
    test-reentered-host-kind = mk { target = "host"; };
    test-pushed-kind = mk { target = "microvm-host"; };
    test-pushed-kind-parametric-include = mk {
      target = "microvm-host";
      onAspect = true;
    };
  };
}
