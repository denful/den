# #880: a nested aspect carries `meta.name` and `meta.aspect-chain` from its
# path, whether it's static or parametric, without calling it. `name` stays what
# the author writes: the name-collision and alias checks read it as explicit.
{ denTest, lib, ... }:
let
  idOf = a: {
    hasName = a ? name;
    inherit (a.meta) aspect-chain;
    metaName = a.meta.name;
  };
in
{
  flake.tests.nested-aspect-meta = {
    test-reporter-case = denTest (
      { den, ... }:
      {
        den.aspects.foo = { };
        den.aspects.foo.bar = { };
        expr = [
          (den.aspects.foo ? meta)
          (den.aspects.foo.bar ? meta)
        ];
        expected = [
          true
          true
        ];
      }
    );

    test-static-depth-two = denTest (
      { den, ... }:
      {
        den.aspects.foo.bar = { };
        expr = idOf den.aspects.foo.bar;
        expected = {
          hasName = false;
          aspect-chain = [ "foo" ];
          metaName = "bar";
        };
      }
    );

    test-static-depth-three = denTest (
      { den, ... }:
      {
        den.aspects.a.b.c = { };
        expr = idOf den.aspects.a.b.c;
        expected = {
          hasName = false;
          aspect-chain = [
            "a"
            "b"
          ];
          metaName = "c";
        };
      }
    );

    test-parametric-depth-two = denTest (
      { den, ... }:
      {
        den.aspects.foo.fn = { host, ... }: { };
        expr = idOf den.aspects.foo.fn;
        expected = {
          hasName = false;
          aspect-chain = [ "foo" ];
          metaName = "fn";
        };
      }
    );

    test-parametric-depth-three = denTest (
      { den, ... }:
      {
        den.aspects.a.b.fn = { host, ... }: { };
        expr = idOf den.aspects.a.b.fn;
        expected = {
          hasName = false;
          aspect-chain = [
            "a"
            "b"
          ];
          metaName = "fn";
        };
      }
    );

    test-own-keys-win = denTest (
      { den, ... }:
      {
        den.aspects.foo.bar = {
          name = "custom";
          meta.tag = "mine";
          meta.name = "not-the-key";
        };
        expr = {
          inherit (den.aspects.foo.bar) name;
          inherit (den.aspects.foo.bar.meta) tag aspect-chain;
          metaName = den.aspects.foo.bar.meta.name;
        };
        expected = {
          name = "custom";
          tag = "mine";
          aspect-chain = [ "foo" ];
          metaName = "bar";
        };
      }
    );

    # A `meta` that isn't an attribute set is the author's and is left alone.
    test-non-attrset-meta-left-alone = denTest (
      { den, ... }:
      {
        den.aspects.foo.bar.meta = null;
        expr = den.aspects.foo.bar.meta;
        expected = null;
      }
    );

    # Identity is unchanged: excluding one nested sibling still drops exactly it.
    test-exclude-nested-sibling = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.foo.bar.nixos.environment.variables.BAR = "bar";
        den.aspects.foo.baz.nixos.environment.variables.BAZ = "baz";
        den.aspects.igloo = {
          includes = [
            den.aspects.foo.bar
            den.aspects.foo.baz
          ];
          excludes = [ den.aspects.foo.bar ];
        };
        expr = [
          (igloo.environment.variables ? BAR)
          (igloo.environment.variables ? BAZ)
        ];
        expected = [
          false
          true
        ];
      }
    );
  };
}
