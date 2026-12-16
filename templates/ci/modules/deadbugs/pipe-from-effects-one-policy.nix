# A pipe effect is one occurrence in one policy firing's output. Two
# `pipe.from` effects on one pipe from one firing are two effects, and each
# must deliver. A policy firing at one scope under two entity kinds (here
# `user` and `sp-kind`, resolved at the user's own scope) is two firings, and
# each keeps its output, even where the outputs overlap; an exposed value no
# stage changed is the exception, delivered once per origin (#874).
{ denTest, lib, ... }:
let
  inherit (lib) sort lessThan;

  # tux holds items a and b; the host renders what reaches its `sp-items`.
  base =
    { den, ... }:
    {
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.x86_64-linux.igloo.users.pingu = { };
      den.attributes.sp-items.description = "items";
      den.aspects.tux.sp-items = [
        { n = "a"; }
        { n = "b"; }
      ];
      den.aspects.igloo.nixos =
        { sp-items, ... }:
        {
          boot.kernelParams = map (i: "sp-pipe-${i.n}") sp-items;
        };
    };

  # `expected` lists the items that reach igloo, in sorted order.
  cell =
    expected: mod:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [
          (base args)
          (mod args)
        ];
        expr = sort lessThan (builtins.filter (lib.hasPrefix "sp-") igloo.boot.kernelParams);
        expected = map (n: "sp-pipe-${n}") expected;
      }
    );

  kindOf = ctx: ctx.__entityKind or null;

  # One routed effect per item: the filter keeps only item `n`.
  only =
    den: route: n:
    den.lib.policy.pipe.from "sp-items" [
      (den.lib.policy.pipe.filter (i: i.n == n))
      route
    ];
  expose = den: den.lib.policy.pipe.expose;
  toHosts = den: den.lib.policy.pipe.broadcast ({ host, ... }: true);

  # Resolve every user again as a second entity kind at the user's own scope,
  # so a `{ host, user }` policy fires there under both `user` and `sp-kind`.
  secondKind =
    { den, ... }:
    {
      den.policies.sp-second-kind =
        { host, ... }:
        map (user: den.lib.policy.resolve.to "sp-kind" { inherit user; }) (builtins.attrValues host.users);
      den.schema.sp-kind.includes = [ ];
      den.schema.host.includes = [ den.policies.sp-second-kind ];
    };
in
{
  flake.tests.pipe-from-effects-one-policy = {

    test-review-delimiter = cell [ "a" "b" ] (
      { den, ... }:
      let
        scope = "host=igloo,system=x86_64-linux,user=tux";
        kind = "sp-kind@${scope}/user";
        secondName = "review-q@${scope}/sp-kind";
      in
      {
        den.policies.review-resolve =
          { host, ... }:
          map (user: den.lib.policy.resolve.to kind { inherit user; }) (builtins.attrValues host.users);
        den.schema.${kind}.includes = [ ];
        den.schema.host.includes = [ den.policies.review-resolve ];
        den.policies.review-q =
          { host, user, ... }@ctx: lib.optional (kindOf ctx == kind) (only den (expose den) "a");
        den.policies.${secondName} =
          { host, user, ... }@ctx: lib.optional (kindOf ctx == "user") (only den (expose den) "b");
        den.default.includes = [
          den.policies.review-q
          den.policies.${secondName}
        ];
      }
    );

    # One firing, two effects.
    test-two-exposes-one-policy = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-exp =
          { host, user, ... }:
          [
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    test-two-exposes-two-policies = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-exp-a = { host, user, ... }: [ (only den (expose den) "a") ];
        den.policies.sp-exp-b = { host, user, ... }: [ (only den (expose den) "b") ];
        den.default.includes = [
          den.policies.sp-exp-a
          den.policies.sp-exp-b
        ];
      }
    );

    test-two-broadcasts-one-policy = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-bc =
          { host, user, ... }:
          [
            (only den (toHosts den) "a")
            (only den (toHosts den) "b")
          ];
        den.default.includes = [ den.policies.sp-bc ];
      }
    );

    test-two-broadcasts-two-policies = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-bc-a = { host, user, ... }: [ (only den (toHosts den) "a") ];
        den.policies.sp-bc-b = { host, user, ... }: [ (only den (toHosts den) "b") ];
        den.default.includes = [
          den.policies.sp-bc-a
          den.policies.sp-bc-b
        ];
      }
    );

    # A policy with no declared arguments (#694 O1's shape).
    test-ctx-policy-two-exposes = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-exp =
          ctx:
          lib.optionals (ctx ? user) [
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    # A `{ host }` policy reading `ctx.user` (#694's instance shape) fires at
    # each user's scope, and each firing keeps its own output.
    test-host-policy-reads-ctx-user = cell [ "a" "b" "c" ] (
      { den, ... }:
      {
        den.aspects.pingu.sp-items = [ { n = "c"; } ];
        den.policies.sp-exp =
          { host, ... }@ctx:
          lib.optionals (ctx ? user) (
            map (only den (expose den)) (
              if ctx.user.name == "tux" then
                [
                  "a"
                  "b"
                ]
              else
                [ "c" ]
            )
          );
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    # Host control: a host-scope policy broadcasts two effects from iceberg.
    test-host-policy-two-broadcasts = cell [ "x" "y" ] (
      { den, ... }:
      {
        den.hosts.x86_64-linux.iceberg = { };
        den.aspects.iceberg.sp-items = [
          { n = "x"; }
          { n = "y"; }
        ];
        den.policies.sp-bc =
          { host, ... }:
          [
            (only den (toHosts den) "x")
            (only den (toHosts den) "y")
          ];
        den.schema.host.includes = [ den.policies.sp-bc ];
      }
    );

    # Effects that dispatch rewrites (placeAt) or withholds (admits) beside the
    # pipe effects do not change which pipe effects deliver.
    test-placed-include-beside-pipes = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.policies.sp-exp =
          { host, user, ... }:
          [
            (den.lib.policy.include.at host { nixos.environment.etc.sp-placed.text = "x"; })
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    test-withheld-provide-beside-pipes = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.aspects.igloo.admits.deny = [ den.policies.sp-exp ];
        den.policies.sp-exp =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              module.boot.kernelParams = [ "sp-provided" ];
              receiver = host;
            })
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    # Control: without the deny the provide lands.
    test-admitted-provide-lands = denTest (
      { den, igloo, ... }@args:
      {
        imports = [ (base args) ];
        den.policies.sp-exp =
          { host, user, ... }:
          [
            (den.lib.policy.provide {
              class = "nixos";
              module.boot.kernelParams = [ "sp-provided" ];
              receiver = host;
            })
          ];
        den.default.includes = [ den.policies.sp-exp ];
        expr = builtins.elem "sp-provided" igloo.boot.kernelParams;
        expected = true;
      }
    );

    # Two firings at one scope (`user`, then `sp-kind`), same output. Exposed
    # values arrive once per origin (#874); broadcast still delivers per firing.
    # Ruled (#874, user-quirks): an exposed value no stage changed is delivered
    # once per origin, so the two firings' shared values arrive once. Broadcast
    # keeps per-firing delivery.
    test-expose-policy-reached-twice = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-exp =
          { host, user, ... }: [ (den.lib.policy.pipe.from "sp-items" [ (expose den) ]) ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    # Ruled (#874): once per origin, as above.
    test-two-exposes-policy-reached-twice = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-exp =
          { host, user, ... }:
          [
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    test-broadcast-policy-reached-twice = cell [ "a" "a" "b" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-bc =
          { host, user, ... }: [ (den.lib.policy.pipe.from "sp-items" [ (toHosts den) ]) ];
        den.default.includes = [ den.policies.sp-bc ];
      }
    );

    # Two firings whose outputs differ: an effect only the `sp-kind` firing
    # returns, placed first, shifts the indices of the shared one. Exposed, the
    # shared item arrives once per origin (#874); broadcast still twice.
    # Ruled (#874): the shared `b` is one origin, delivered once.
    test-kind-prefix = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-exp =
          { host, user, ... }@ctx:
          lib.optional (kindOf ctx == "sp-kind") (only den (expose den) "a")
          ++ [ (only den (expose den) "b") ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    test-kind-prefix-broadcast = cell [ "a" "b" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-bc =
          { host, user, ... }@ctx:
          lib.optional (kindOf ctx == "sp-kind") (only den (toHosts den) "a")
          ++ [ (only den (toHosts den) "b") ];
        den.default.includes = [ den.policies.sp-bc ];
      }
    );

    # Ruled (#874): once per origin.
    test-kind-other-pipe-prefix = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.attributes.sp-other.description = "other";
        den.policies.sp-exp =
          { host, user, ... }@ctx:
          lib.optional (kindOf ctx == "sp-kind") (den.lib.policy.pipe.from "sp-other" [ (expose den) ])
          ++ [
            (only den (expose den) "a")
            (only den (expose den) "b")
          ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    # The same index holds a different effect in each firing.
    test-kind-alias = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-exp =
          { host, user, ... }@ctx: [ (only den (expose den) (if kindOf ctx == "sp-kind" then "a" else "b")) ];
        den.default.includes = [ den.policies.sp-exp ];
      }
    );

    test-kind-alias-broadcast = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.sp-bc =
          { host, user, ... }@ctx:
          [ (only den (toHosts den) (if kindOf ctx == "sp-kind" then "a" else "b")) ];
        den.default.includes = [ den.policies.sp-bc ];
      }
    );

    # A policy name spelling another firing's key (`<policy>@<scope>/<kind>`)
    # alone does not collide even with a joined-string key: the collision needs
    # the delimiter inside the kind as well (test-review-delimiter above).
    test-policy-name-spells-another-key = cell [ "a" "b" ] (
      { den, ... }@args:
      {
        imports = [ (secondKind args) ];
        den.policies.review-q =
          { host, user, ... }@ctx: lib.optional (kindOf ctx == "sp-kind") (only den (expose den) "a");
        den.policies."review-q@host=igloo,system=x86_64-linux,user=tux/sp-kind" =
          { host, user, ... }@ctx: lib.optional (kindOf ctx == "user") (only den (expose den) "b");
        den.default.includes = [
          den.policies.review-q
          den.policies."review-q@host=igloo,system=x86_64-linux,user=tux/sp-kind"
        ];
      }
    );

    # Delimiters in pipe and policy names: pipe `sp-items` from policy
    # `x/y@s#0`, and pipe `sp-items/x` from policy `y@s#0`, read the same
    # joined with `/`. The host renames `sp-items/x` to `sp-got` to read it.
    test-delimiters-in-names = cell [ "a" "b" ] (
      { den, ... }:
      {
        den.attributes."sp-items/x".description = "items, again";
        den.attributes.sp-got.description = "sp-items/x, renamed";
        den.aspects.tux."sp-items/x" = [ { n = "b"; } ];
        den.aspects.igloo.includes = [
          {
            nixos =
              { sp-got, ... }:
              {
                boot.kernelParams = map (i: "sp-pipe-${i.n}") sp-got;
              };
          }
        ];
        den.policies.sp-rename =
          { host, ... }: [ (den.lib.policy.pipe.from "sp-items/x" [ (den.lib.policy.pipe.as "sp-got") ]) ];
        den.schema.host.includes = [ den.policies.sp-rename ];
        den.policies."x/y@s#0" = { host, user, ... }: [ (only den (expose den) "a") ];
        den.policies."y@s#0" =
          { host, user, ... }: [ (den.lib.policy.pipe.from "sp-items/x" [ (expose den) ]) ];
        den.default.includes = [
          den.policies."x/y@s#0"
          den.policies."y@s#0"
        ];
      }
    );
  };
}
