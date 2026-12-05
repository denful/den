# Provide dedup on recorded specs: one firing's provides are told apart by
# their index, and the same firing recorded again collapses.
{ denTest, lib, ... }:
let
  spec =
    {
      m,
      i,
      sid ? "s-tux",
      receiver ? null,
    }:
    {
      __providePolicyName = "p";
      __provideIndex = i;
      class = "nixos";
      path = [ ];
      sourceScopeId = sid;
      module = m;
    }
    // lib.optionalAttrs (receiver != null) { inherit receiver; };
  # Two scopes of one entity (a routing scope under tux) and one of another.
  entityOf =
    sid:
    {
      s-tux = "tux";
      s-tux-route = "tux";
      s-pingu = "pingu";
    }
    .${sid};
  dedup =
    den: specs:
    map (s: s.module) (den.lib.aspects.fx.edges.provides.dedupProvides entityOf (_: "s-igloo") specs);
  cell =
    specs: expected:
    denTest (
      { den, ... }:
      {
        expr = dedup den specs;
        inherit expected;
      }
    );
  firing =
    args:
    map (x: spec (args // x)) [
      {
        m = "a";
        i = 0;
      }
      {
        m = "b";
        i = 1;
      }
    ];
  recv = {
    receiver = {
      id_hash = "igloo";
    };
  };
in
{
  flake.tests.internal.provide-dedup-index = {
    test-firing-kept-in-order = cell (firing { }) [
      "a"
      "b"
    ];
    test-replay-collapses = cell (firing { } ++ firing { }) [
      "a"
      "b"
    ];
    test-receiver-replay-collapses = cell (firing recv ++ firing recv) [
      "a"
      "b"
    ];
    # The same entity at another scope is the same delivery, as before.
    test-receiver-same-entity-collapses =
      cell (firing recv ++ firing (recv // { sid = "s-tux-route"; }))
        [
          "a"
          "b"
        ];
    test-receiver-other-entity-kept = cell (firing recv ++ firing (recv // { sid = "s-pingu"; })) [
      "a"
      "b"
      "a"
      "b"
    ];
    test-identical-values-kept =
      cell
        [
          (spec {
            m = "x";
            i = 0;
          })
          (spec {
            m = "x";
            i = 1;
          })
        ]
        [
          "x"
          "x"
        ];
  };
}
