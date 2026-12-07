# `den.homes.<system>.<home>.host` is the host the home binds, derived from its name.
# It used to be an untyped option whose default was that host, so any definition
# replaced it wholesale: the host lost its name, `provides.<host>` broke, a declared
# host was replaced and a plain home gained a host. Each W cell is one form of that
# write (W1-W5, plus `null`), now refused naming the home and `den.hosts`. A definition
# under `mkIf false` is no write, and the controls pin the binding itself.
{ denTest, lib, ... }:
let
  show = builtins.toJSON;
  schema.den.schema.host.options.isGraphical = lib.mkOption {
    type = lib.types.bool;
    default = false;
  };
  # The three readings of the host: the aspect context's, the home's and the user's.
  probe = {
    den.aspects.tux.homeManager.home = {
      username = "tux";
      homeDirectory = "/home/tux";
    };
    den.aspects.tux.includes = [
      (
        { host, ... }:
        {
          homeManager.home.sessionVariables.G = show (host.isGraphical or "absent");
          homeManager.home.sessionVariables.N = show (host.name or "absent");
        }
      )
      (
        { home, user, ... }:
        {
          homeManager.home.sessionVariables.GH = show (
            if home.host == null then "null" else home.host.isGraphical or "absent"
          );
          homeManager.home.sessionVariables.GU = show (
            if (user.host or null) == null then "null" else user.host.isGraphical or "absent"
          );
        }
      )
    ];
  };
  sv = config: n: config.flake.homeConfigurations.${n}.config.home.sessionVariables;
  pick = keys: v: lib.genAttrs keys (k: v.${k} or "<unset>");
  hostOf = den: n: den.homes.x86_64-linux.${n}.host;
  thrown = msg: {
    type = "ThrownError";
    inherit msg;
  };
  refusedAt =
    home:
    thrown ''den: den\.homes\.x86_64-linux\."${home}"\.host is derived from the home's name and cannot be set.*den\.hosts\.x86_64-linux'';
in
{
  flake.tests.home-host-overwrite = {

    # W1: a fact on an undeclared host would drop the host's name; refused.
    test-w1-fact-refused = denTest (
      { config, ... }:
      {
        imports = [
          schema
          probe
        ];
        den.homes.x86_64-linux."tux@work".host.isGraphical = true;
        expr = sv config "tux@work";
        expectedError = thrown ''cannot be set\. To give host 'work' options, declare it in den\.hosts\.x86_64-linux\.work \(with class = "external" if it should build no OS configuration, or intoAttr = \[ \]'';
      }
    );

    # W2: with `provides.<host>` present the write used to fail evaluation obscurely;
    # it is now the same refusal.
    test-w2-provides-with-write-refused = denTest (
      { config, ... }:
      {
        imports = [
          schema
          probe
        ];
        den.aspects.tux.provides.work.homeManager.home.sessionVariables.P = "fired";
        den.homes.x86_64-linux."tux@work".host.isGraphical = true;
        expr = sv config "tux@work";
        expectedError = refusedAt "tux@work";
      }
    );

    # W3: a write on a declared host's home would replace the declared host; refused,
    # pointing at the declaration that already exists.
    test-w3-declared-write-refused = denTest (
      { config, ... }:
      {
        imports = [
          schema
          probe
        ];
        den.hosts.x86_64-linux.work = {
          isGraphical = false;
          intoAttr = [ ];
        };
        den.homes.x86_64-linux."tux@work".host.isGraphical = true;
        expr = sv config "tux@work";
        expectedError = thrown ''den: den\.homes\.x86_64-linux\."tux@work"\.host is derived from the home's name and cannot be set\. Host 'work' is declared: set its options on den\.hosts\.x86_64-linux\.work\.'';
      }
    );

    # W4: a plain home has no host to write; refused, even when nothing reads `host`.
    test-w4-plain-home-write-refused = denTest (
      { config, ... }:
      {
        imports = [ probe ];
        den.homes.x86_64-linux.tux.host.isGraphical = true;
        expr = config.flake.homeConfigurations.tux.config.home.username;
        expectedError = thrown ''A plain home has no host: name the home 'tux@<host>' and declare that host in den\.hosts\.x86_64-linux'';
      }
    );

    # W5: a write naming `name` would rename the host; refused.
    test-w5-name-refused = denTest (
      { config, ... }:
      {
        imports = [
          schema
          probe
        ];
        den.homes.x86_64-linux."tux@work".host = {
          isGraphical = true;
          name = "other";
        };
        expr = sv config "tux@work";
        expectedError = refusedAt "tux@work";
      }
    );

    # `null` is an effective definition too: it used to unbind the host.
    test-null-refused = denTest (
      { den, ... }:
      {
        den.homes.x86_64-linux."tux@work".host = null;
        expr = hostOf den "tux@work";
        expectedError = refusedAt "tux@work";
      }
    );

    # A write at the default's own priority ties with the binding instead of
    # outranking it; still refused.
    test-option-default-write-refused = denTest (
      { den, ... }:
      {
        imports = [ schema ];
        den.homes.x86_64-linux."tux@work".host = lib.mkOptionDefault { isGraphical = true; };
        expr = hostOf den "tux@work";
        expectedError = refusedAt "tux@work";
      }
    );

    # A definition under `mkIf false` is no write: the stand-in is untouched, no error.
    test-mkif-false-keeps-binding = denTest (
      { den, config, ... }:
      {
        imports = [
          schema
          probe
        ];
        den.homes.x86_64-linux."tux@work".host = lib.mkIf false { isGraphical = true; };
        expr = show {
          host = hostOf den "tux@work";
          readings = pick [ "G" "N" ] (sv config "tux@work");
        };
        expected = show {
          host = {
            name = "work";
            system = "x86_64-linux";
          };
          readings = {
            G = show "absent";
            N = show "work";
          };
        };
      }
    );

    # Control: a plain home binds no host.
    test-control-plain-home-no-host = denTest (
      { den, ... }:
      {
        den.homes.x86_64-linux.tux = { };
        expr = hostOf den "tux";
        expected = null;
      }
    );

    # Control: a declared @host binds the declared host.
    test-control-declared-host = denTest (
      { den, ... }:
      {
        imports = [ schema ];
        den.hosts.x86_64-linux.work = {
          isGraphical = true;
          intoAttr = [ ];
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr =
          let
            h = hostOf den "tux@work";
          in
          {
            inherit (h) name class isGraphical;
            same = h.id_hash == den.hosts.x86_64-linux.work.id_hash;
          };
        expected = {
          name = "work";
          class = "nixos";
          isGraphical = true;
          same = true;
        };
      }
    );

    # Control: an undeclared @host binds exactly the `{ name; system; }` stand-in.
    test-control-stand-in = denTest (
      { den, ... }:
      {
        den.homes.x86_64-linux."tux@work" = { };
        expr = show (hostOf den "tux@work");
        expected = show {
          name = "work";
          system = "x86_64-linux";
        };
      }
    );

    # Control: `provides.<host>` fires for an undeclared @host's home.
    test-control-provides-fires = denTest (
      { config, ... }:
      {
        imports = [ probe ];
        den.aspects.tux.provides.work.homeManager.home.sessionVariables.P = "fired";
        den.homes.x86_64-linux."tux@work" = { };
        expr = pick [ "P" "N" ] (sv config "tux@work");
        expected = {
          P = "fired";
          N = show "work";
        };
      }
    );
  };
}
