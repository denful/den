# Regression: several `policy.provide`s from one policy firing into the same
# class and path kept only the first, so a host policy mapping over
# `host.users` delivered one user's content. Provides are now told apart by
# their index within the firing (internal/provide-dedup-index.nix covers a
# replayed firing collapsing).
{ denTest, lib, ... }:
let
  mine = igloo: builtins.filter (lib.hasPrefix "sp-") igloo.boot.kernelParams;
  sorted = igloo: lib.sort lib.lessThan (mine igloo);
  kp = v: { boot.kernelParams = [ v ]; };
  users = {
    den.hosts.x86_64-linux.igloo.users.tux = { };
    den.hosts.x86_64-linux.igloo.users.pingu = { };
  };
  cellWith =
    read: expected: mod:
    denTest (
      { den, igloo, ... }@args:
      {
        imports = [
          (mod args)
          users
        ];
        expr = read igloo;
        inherit expected;
      }
    );
  cell = cellWith sorted;
  prov =
    den: host: v: recv:
    den.lib.policy.provide (
      {
        class = host.class;
        module = kp v;
      }
      // lib.optionalAttrs recv { receiver = host; }
    );
  mapUsers =
    den: recv:
    { host, ... }:
    map (u: prov den host "sp-m-${u.userName}" recv) (builtins.attrValues host.users);
  twoProvides =
    den: a: b:
    { host, ... }:
    [
      (prov den host a false)
      (prov den host b false)
    ];
  bothUsers = [
    "sp-m-pingu"
    "sp-m-tux"
  ];
in
{
  flake.tests.provide-index = {

    # One firing, one provide per user, same class and path.
    test-map-users-default = cell bothUsers (
      { den, ... }:
      {
        den.policies.sp-map = mapUsers den false;
        den.default.includes = [ den.policies.sp-map ];
      }
    );
    test-map-users-host-aspect = cell bothUsers (
      { den, ... }:
      {
        den.policies.sp-map = mapUsers den false;
        den.aspects.igloo.includes = [ den.policies.sp-map ];
      }
    );
    test-map-users-receiver-host-aspect = cell bothUsers (
      { den, ... }:
      {
        den.policies.sp-map = mapUsers den true;
        den.aspects.igloo.includes = [ den.policies.sp-map ];
      }
    );

    # Two modules at the same path from one firing.
    test-two-modules-path-root =
      cell
        [
          "sp-a"
          "sp-b"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-two = twoProvides den "sp-a" "sp-b";
            den.default.includes = [ den.policies.sp-two ];
          }
        );
    test-two-modules-path-boot =
      cell
        [
          "sp-pa"
          "sp-pb"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-path =
              { host, ... }:
              map
                (
                  v:
                  den.lib.policy.provide {
                    class = host.class;
                    path = [ "boot" ];
                    module.kernelParams = [ v ];
                  }
                )
                [
                  "sp-pa"
                  "sp-pb"
                ];
            den.default.includes = [ den.policies.sp-path ];
          }
        );
    # Two identical values from one firing are two provides.
    test-identical-values-kept =
      cell
        [
          "sp-same"
          "sp-same"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-same = twoProvides den "sp-same" "sp-same";
            den.aspects.igloo.includes = [ den.policies.sp-same ];
          }
        );
    # The firing's order survives (a list option merges later definitions
    # first).
    test-order-kept =
      cellWith mine
        [
          "sp-o3"
          "sp-o2"
          "sp-o1"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-order =
              { host, ... }:
              map (v: prov den host v false) [
                "sp-o1"
                "sp-o2"
                "sp-o3"
              ];
            den.aspects.igloo.includes = [ den.policies.sp-order ];
          }
        );
    # F4, still open: a `{ host }` policy with `receiver = host` in den.default
    # fires at the host and at each user scope and delivers once per firing.
    # Pinned at that behaviour until the F4 follow-up.
    test-f4-host-receiver-default =
      cell
        [
          "sp-h"
          "sp-h"
          "sp-h"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-hr = { host, ... }: [ (prov den host "sp-h" true) ];
            den.default.includes = [ den.policies.sp-hr ];
          }
        );
    test-f4-map-users-receiver-default =
      cell
        [
          "sp-m-pingu"
          "sp-m-pingu"
          "sp-m-pingu"
          "sp-m-tux"
          "sp-m-tux"
          "sp-m-tux"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-map = mapUsers den true;
            den.default.includes = [ den.policies.sp-map ];
          }
        );

    # Per-scope firing is kept: each firing's provides land as that firing
    # returned them (review shapes C1, C2, C9, C11).
    test-atctx-user-receiver =
      cell
        [
          "sp-c1-host"
          "sp-c1-pingu"
          "sp-c1-tux"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-c1 =
              { host, ... }@ctx:
              [ (prov den host "sp-c1-${if ctx ? user then ctx.user.userName else "host"}" true) ];
            den.default.includes = [ den.policies.sp-c1 ];
          }
        );
    # Each user firing returns [ U B ]; B, the second, used to be dropped there.
    test-atctx-optional-receiver =
      cell
        [
          "sp-c2-b"
          "sp-c2-b"
          "sp-c2-b"
          "sp-c2-u-pingu"
          "sp-c2-u-tux"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-c2 =
              { host, ... }@ctx:
              lib.optional (ctx ? user) (prov den host "sp-c2-u-${ctx.user.userName}" true)
              ++ [ (prov den host "sp-c2-b" true) ];
            den.default.includes = [ den.policies.sp-c2 ];
          }
        );
    # Each user firing turns the include.at into a provide before P, which used
    # to be dropped there.
    test-include-at-and-provide =
      cell
        [
          "sp-c9-p"
          "sp-c9-p"
          "sp-c9-p"
          "sp-c9-x"
          "sp-c9-x"
          "sp-c9-x"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-c9 =
              { host, ... }:
              [
                (den.lib.policy.include.at host { nixos = kp "sp-c9-x"; })
                (prov den host "sp-c9-p" true)
              ];
            den.default.includes = [ den.policies.sp-c9 ];
          }
        );
    test-include-at-user-parametric =
      cell
        [
          "sp-c11-pingu"
          "sp-c11-pingu"
          "sp-c11-tux"
          "sp-c11-tux"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-c11 =
              { host, ... }:
              [
                (den.lib.policy.include.at host {
                  includes = [
                    (
                      { user, ... }:
                      {
                        nixos = kp "sp-c11-${user.userName}";
                      }
                    )
                  ];
                })
              ];
            den.default.includes = [ den.policies.sp-c11 ];
          }
        );

    # Controls: the same provides from two policies, at two paths, per user.
    test-ctrl-two-policies =
      cell
        [
          "sp-a"
          "sp-b"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-one-a = { host, ... }: [ (prov den host "sp-a" false) ];
            den.policies.sp-one-b = { host, ... }: [ (prov den host "sp-b" false) ];
            den.default.includes = [
              den.policies.sp-one-a
              den.policies.sp-one-b
            ];
          }
        );
    test-ctrl-distinct-path =
      cell
        [
          "sp-a"
          "sp-b"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-two-path =
              { host, ... }:
              [
                (prov den host "sp-a" false)
                (den.lib.policy.provide {
                  class = host.class;
                  path = [ "boot" ];
                  module.kernelParams = [ "sp-b" ];
                })
              ];
            den.default.includes = [ den.policies.sp-two-path ];
          }
        );
    test-ctrl-host-receiver-host-aspect = cell [ "sp-h" ] (
      { den, ... }:
      {
        den.policies.sp-hr = { host, ... }: [ (prov den host "sp-h" true) ];
        den.aspects.igloo.includes = [ den.policies.sp-hr ];
      }
    );
    test-ctrl-per-user-receiver =
      cell
        [
          "sp-u-pingu"
          "sp-u-tux"
        ]
        (
          { den, ... }:
          {
            den.policies.sp-pu = { host, user, ... }: [ (prov den host "sp-u-${user.userName}" true) ];
            den.default.includes = [ den.policies.sp-pu ];
          }
        );
  };
}
