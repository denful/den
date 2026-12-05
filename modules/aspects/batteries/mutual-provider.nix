{ den, lib, ... }:
let
  description = ''
    Delivers what a user provides to its hosts (`provides.to-hosts`,
    `provides.<host>`) into each host's own configuration. Include it on the
    hosts that should receive it:

       den.schema.host.includes = [ den.batteries.mutual-provider ];
  '';

  # A host-scope policy: it publishes the host's acceptance as context, which
  # the user scopes below it read. It does nothing in a user scope.
  acceptWith =
    keyOf:
    { host, ... }@ctx:
    # Not at a standalone home, which binds a host it doesn't belong to.
    lib.optional (!(ctx ? user) && !(ctx ? home) && host ? id_hash) (
      den.lib.policy.resolve { ${keyOf host} = true; }
    );
in
{
  # The battery is the policy itself: it adds no aspect node of its own.
  den.batteries.mutual-provider = {
    __isPolicy = true;
    name = "mutual-provider";
    inherit description;
    fn = acceptWith den.lib.acceptance.mutualProviderKey;
    # Earlier configs called it with an argument (`den._.mutual-provider { }`).
    __functor = self: _: self;
  };
}
