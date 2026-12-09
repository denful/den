# The examples in docs/src/content/docs/hosts-and-users/standalone-home-manager.mdx
# ("Describing the machine a home runs on"). `gui` appends to a list, so a double
# include would count 2.
{ denTest, ... }:
let
  count = hm: builtins.length (builtins.filter (p: p == "gui") hm.home.sessionPath);
  hc = config: n: config.flake.homeConfigurations.${n}.config;
  outputs = config: builtins.attrNames (config.flake.nixosConfigurations or { });
  base =
    { den, lib, ... }:
    {
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [ den._.define-user ];
      den.aspects.gui.homeManager.home.sessionPath = [ "gui" ];
      den.schema.host.options.isGraphical = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };
      den.aspects.tux.includes = [
        ({ host, ... }: lib.optionalAttrs host.isGraphical { includes = [ den.aspects.gui ]; })
      ];
      den.aspects.tux.homeManager =
        {
          osConfig ? null,
          ...
        }:
        {
          home.file."OS".text = if osConfig == null then "none" else "some";
        };
    };
in
{
  flake.tests.docs-standalone-home-machine = {
    # The guide's lead form.
    test-external-host = denTest (
      { config, ... }:
      {
        imports = [ base ];
        den.hosts.x86_64-linux.work = {
          class = "external";
          isGraphical = true;
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr = {
          gui = count (hc config "tux@work");
          outputs = outputs config;
          os = (hc config "tux@work").home.file."OS".text;
        };
        expected = {
          gui = 1;
          outputs = [ ];
          os = "none";
        };
      }
    );
    # The alternative: intoAttr = [ ] on a host of any class.
    test-described-host = denTest (
      { config, ... }:
      {
        imports = [ base ];
        den.hosts.x86_64-linux.work = {
          isGraphical = true;
          intoAttr = [ ];
        };
        den.homes.x86_64-linux."tux@work" = { };
        expr = {
          gui = count (hc config "tux@work");
          outputs = outputs config;
          os = (hc config "tux@work").home.file."OS".text;
        };
        expected = {
          gui = 1;
          outputs = [ ];
          os = "none";
        };
      }
    );
    # Control: a declared host without either is built.
    test-control-declared-host-builds = denTest (
      { config, ... }:
      {
        imports = [ base ];
        den.hosts.x86_64-linux.work.isGraphical = true;
        den.homes.x86_64-linux."tux@work" = { };
        expr = outputs config;
        expected = [ "work" ];
      }
    );
  };
}
