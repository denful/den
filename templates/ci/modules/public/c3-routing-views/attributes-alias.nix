# `den.quirks` is the former name of `den.attributes`: an alias, so existing
# configs keep working in both directions.
{ denTest, lib, ... }:
let
  h = "x86_64-linux";
  # igloo emits `p` and its NixOS module reads it back.
  emitsP =
    value:
    { ... }:
    {
      den.hosts.${h}.igloo.users.tux = { };
      den.aspects.igloo = {
        p = value;
        nixos =
          { p, ... }:
          {
            options.seenP = lib.mkOption { type = lib.types.raw; };
            config.seenP = p;
          };
      };
    };
in
{
  flake.tests.attributes-alias = {

    test-attributes-declared-and-read = denTest (
      { den, igloo, ... }:
      {
        imports = [ (emitsP [ "a" ]) ];
        den.attributes.p.description = "probe";
        expr = {
          inherit (den.attributes.p) name description;
          seen = igloo.seenP;
        };
        expected = {
          name = "p";
          description = "probe";
          seen = [ "a" ];
        };
      }
    );

    test-quirks-shorthand-reads-as-attributes = denTest (
      { den, igloo, ... }:
      {
        imports = [ (emitsP [ "a" ]) ];
        den.quirks.p = "probe";
        expr = {
          inherit (den.attributes.p) name description type;
          seen = igloo.seenP;
        };
        expected = {
          name = "p";
          description = "probe";
          type = null;
          seen = [ "a" ];
        };
      }
    );

    test-attributes-read-through-quirks = denTest (
      { den, ... }:
      {
        den.attributes.p = "probe";
        expr = {
          inherit (den.quirks.p) name description;
          same = den.quirks == den.attributes;
        };
        expected = {
          name = "p";
          description = "probe";
          same = true;
        };
      }
    );

    test-both-names-merge = denTest (
      { den, ... }:
      {
        den.quirks.p = "via quirks";
        den.attributes.q = "via attributes";
        expr = builtins.attrNames den.attributes;
        expected = [
          "p"
          "q"
        ];
      }
    );

    # One attribute, its definition split across both names.
    test-same-key-split-across-names = denTest (
      { den, igloo, ... }:
      {
        imports = [ (emitsP [ { login = "tux"; } ]) ];
        den.attributes.p.description = "probe";
        den.quirks.p.type = lib.types.submodule {
          options.login = lib.mkOption { type = lib.types.str; };
          options.shell = lib.mkOption {
            type = lib.types.str;
            default = "bash";
          };
        };
        expr = {
          names = builtins.attrNames den.attributes;
          inherit (den.quirks.p) name description;
          typed = den.attributes.p.type != null;
          seen = igloo.seenP;
        };
        expected = {
          names = [ "p" ];
          name = "p";
          description = "probe";
          typed = true;
          seen = [
            {
              login = "tux";
              shell = "bash";
            }
          ];
        };
      }
    );

    test-quirks-type-fills-defaults = denTest (
      { igloo, ... }:
      {
        imports = [ (emitsP [ { login = "tux"; } ]) ];
        den.quirks.p = {
          description = "probe";
          type = lib.types.submodule {
            options.login = lib.mkOption { type = lib.types.str; };
            options.shell = lib.mkOption {
              type = lib.types.str;
              default = "bash";
            };
          };
        };
        expr = igloo.seenP;
        expected = [
          {
            login = "tux";
            shell = "bash";
          }
        ];
      }
    );

    test-quirks-type-refuses-under-attributes-path = denTest (
      { igloo, ... }:
      {
        imports = [ (emitsP [ { login = 1; } ]) ];
        den.quirks.p = {
          description = "probe";
          type = lib.types.submodule { options.login = lib.mkOption { type = lib.types.str; }; };
        };
        expr = igloo.seenP;
        expectedError = {
          type = "ThrownError";
          msg = "den\\.attributes\\.p\\..*login.*is not of type";
        };
      }
    );

    # A declaration shows users its own fields only, under either name.
    test-declaration-fields-only = denTest (
      { den, ... }:
      {
        den.attributes.p = "probe";
        den.quirks.q.description = "probe";
        expr = map builtins.attrNames [
          den.attributes.p
          den.quirks.q
        ];
        expected = lib.replicate 2 [
          "description"
          "name"
          "type"
        ];
      }
    );

    test-declaration-unknown-field = denTest (
      { den, ... }:
      {
        den.attributes.p = {
          description = "probe";
          tpye = null;
        };
        expr = den.attributes.p.description;
        expectedError = {
          type = "ThrownError";
          msg = "den: den\\.attributes\\.p has no field `tpye`; a Den attribute declaration takes `description` and `type`\\.";
        };
      }
    );

    # Module-style declarations were never accepted (the old submodule refused
    # `config` and `imports` as unknown options) and still aren't.
    test-declaration-config-form-refused = denTest (
      { den, ... }:
      {
        den.attributes.p = {
          config.description = "probe";
        };
        expr = den.attributes.p.description;
        expectedError = {
          type = "ThrownError";
          msg = "den: den\\.attributes\\.p has no field `config`";
        };
      }
    );
    test-declaration-imports-form-refused = denTest (
      { den, ... }:
      {
        den.attributes.p = {
          imports = [ { description = "probe"; } ];
        };
        expr = den.attributes.p.description;
        expectedError = {
          type = "ThrownError";
          msg = "den: den\\.attributes\\.p has no field `imports`";
        };
      }
    );
    # Controls: a function returning a declaration, and a plain one.
    test-declaration-function-form = denTest (
      { den, ... }:
      {
        den.attributes.p =
          { ... }:
          {
            description = "probe";
          };
        expr = {
          inherit (den.attributes.p) name description type;
        };
        expected = {
          name = "p";
          description = "probe";
          type = null;
        };
      }
    );
    test-declaration-plain-form = denTest (
      { den, ... }:
      {
        den.attributes.p.description = "probe";
        expr = {
          inherit (den.attributes.p) name description type;
        };
        expected = {
          name = "p";
          description = "probe";
          type = null;
        };
      }
    );

    test-quirks-collision-with-class = denTest (
      { den, ... }:
      {
        den.quirks.nixos = "clashes";
        expr = den.attributes;
        expectedError = {
          type = "ThrownError";
          msg = "den: den.classes and den.attributes both define 'nixos'; use distinct names.";
        };
      }
    );

    # The user registry reads raw definitions inside `den`, where the alias
    # also lives.
    test-user-registry-beside-alias = denTest (
      { den, ... }:
      {
        den.quirks.p = "probe";
        den.hosts.${h}.igloo = { };
        den.users.tux = {
          hosts = [ "igloo" ];
          email = "tux@example.com";
        };
        den.homes.${h}.tux = { };
        expr = {
          inherit (den.homes.${h}.tux.user) email;
          hostUsers = builtins.attrNames den.hosts.${h}.igloo.users;
          attributes = builtins.attrNames den.attributes;
        };
        expected = {
          email = "tux@example.com";
          hostUsers = [ "tux" ];
          attributes = [ "p" ];
        };
      }
    );
  };
}
