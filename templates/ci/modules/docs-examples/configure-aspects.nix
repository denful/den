# Examples from docs/src/content/docs/aspects/configuring-aspects.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  os = config: name: config.flake.nixosConfigurations.${name}.config;
  state = {
    den.default.nixos.system.stateVersion = lib.mkDefault "25.11";
    den.default.homeManager.home.stateVersion = lib.mkDefault "25.11";
  };
  statesRequired =
    extra:
    evaluate [
      (
        { den, ... }:
        {
          den.schema.host =
            { lib, ... }:
            {
              options.stateVersion = lib.mkOption { type = lib.types.str; };
              config.includes = [ den.aspects.required-state-version ];
            };
          den.aspects.required-state-version =
            { host, ... }:
            {
              nixos.system.stateVersion = host.stateVersion;
            };
        }
      )
      extra
    ];
  kernelModule =
    { host, ... }:
    {
      boot.kernelPackages = inputs.nixpkgs.legacyPackages.${host.system}.linuxPackages;
    };
  kernelConfig =
    location:
    os (evaluate [
      state
      {
        den.hosts.x86_64-linux.igloo.users = {
          alice = { };
          tux = { };
        };
        den.internal.transitionDefaults = true;
      }
      location
    ]) "igloo";
  cross =
    accept:
    evaluate [
      state
      (
        { den, ... }:
        {
          den.migrations.user-host-content.acknowledged = true;
          den.hosts.x86_64-linux.igloo.users.alice.classes = [ "homeManager" ];
          den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];

          den.aspects.igloo = {
            includes = lib.optional accept den.batteries.mutual-provider;
            provides.to-users.homeManager.home.sessionVariables.FROM_HOST = "all";
            provides.alice.homeManager.home.sessionVariables.FROM_NAMED_HOST = "alice";
          };
          den.aspects.tux.provides.to-hosts.nixos.environment.etc.from-user.text = "tux";
          den.aspects.tux.provides.igloo.nixos.environment.etc.from-named-user.text = "igloo";
        }
      )
    ];
in
{
  flake.tests.docs-configure-aspects = {
    test-compose-and-include =
      let
        config = evaluate [
          state
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.laptop = { };
              den.hosts.x86_64-linux.other = { };
              den.aspects.tools.nixos =
                { pkgs, ... }:
                {
                  environment.systemPackages = [ pkgs.git ];
                };
              den.aspects.laptop = {
                includes = [ den.aspects.tools ];
                nixos = [
                  { networking.hostName = "laptop"; }
                  { environment.etc.local.text = "yes"; }
                ];
              };
            }
          )
        ];
        laptop = os config "laptop";
        hasGit = host: builtins.any (pkg: lib.getName pkg == "git") host.environment.systemPackages;
      in
      {
        expr = {
          name = laptop.networking.hostName;
          local = laptop.environment.etc.local.text;
          laptopGit = hasGit laptop;
          otherGit = hasGit (os config "other");
        };
        expected = {
          name = "laptop";
          local = "yes";
          laptopGit = true;
          otherGit = false;
        };
      };

    test-nested-and-direct-children =
      let
        config = evaluate [
          state
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.parent = { };
              den.hosts.x86_64-linux.bundle = { };
              den.hosts.x86_64-linux.leaf = { };
              den.hosts.x86_64-linux.alias = { };
              den.hosts.x86_64-linux.legacy = { };
              den.aspects.foo = {
                nixos.environment.etc.from-parent.text = "yes";
                bar.nixos.environment.etc.from-child.text = "yes";
                bar.baz.nixos.environment.etc.from-grandchild.text = "yes";
                provides.legacy.nixos.environment.etc.from-legacy.text = "yes";
              };
              den.aspects.parent.includes = [ den.aspects.foo ];
              den.aspects.bundle.includes = [ den.aspects.foo._ ];
              den.aspects.leaf.includes = [ den.aspects.foo.bar.baz ];
              den.aspects.alias.includes = [ den.aspects.foo.provides ];
              den.aspects.legacy.includes = [ den.aspects.foo._.legacy ];
            }
          )
        ];
        markers =
          name:
          builtins.attrNames (
            builtins.intersectAttrs {
              from-parent = null;
              from-child = null;
              from-grandchild = null;
              from-legacy = null;
            } (os config name).environment.etc
          );
      in
      {
        expr = map markers [
          "parent"
          "bundle"
          "leaf"
          "alias"
          "legacy"
        ];
        expected = [
          [ "from-parent" ]
          [ "from-child" ]
          [ "from-grandchild" ]
          [ "from-child" ]
          [ "from-legacy" ]
        ];
      };

    test-parametric-includes =
      let
        config = evaluate [
          state
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.laptop.hasVpn = true;
              den.hosts.x86_64-linux.other.hasVpn = false;
              den.aspects.tools.work-vpn =
                { host, ... }: lib.optionalAttrs host.hasVpn { nixos.environment.variables.WORK_VPN = "enabled"; };
              den.schema.host.includes = [ den.aspects.tools.work-vpn ];
            }
          )
        ];
      in
      {
        expr = [
          (os config "laptop").environment.variables.WORK_VPN
          ((os config "other").environment.variables ? WORK_VPN)
        ];
        expected = [
          "enabled"
          false
        ];
      };

    test-static-include-and-class-list-path =
      let
        config = evaluate [
          state
          {
            den.hosts.x86_64-linux.laptop = { };
            den.aspects.laptop.nixos = [ ./_configure-aspects-module.nix ];
            den.aspects.laptop.includes = [
              (
                { class, aspect-chain }:
                {
                  ${class}.environment.etc = {
                    resolved-class.text = class;
                    include-chain.text =
                      if builtins.isList aspect-chain && aspect-chain != [ ] then "present" else "missing";
                  };
                }
              )
            ];
          }
        ];
        inherit ((os config "laptop").environment) etc;
      in
      {
        expr = [
          etc.resolved-class.text
          etc.include-chain.text
          etc.from-class-path.text
        ];
        expected = [
          "nixos"
          "present"
          "loaded"
        ];
      };

    test-kernel-packages-host-scoped = {
      expr = [
        (
          (kernelConfig {
            den.schema.host.includes = [
              (
                { host, ... }:
                {
                  nixos = kernelModule { inherit host; };
                }
              )
            ];
          }).boot.kernelPackages.kernel ? drvPath
        )
        ((kernelConfig { den.default.nixos = kernelModule; }).boot.kernelPackages.kernel ? drvPath)
      ];
      expected = [
        true
        true
      ];
    };

    test-cross-entity-provides =
      let
        config = cross true;
        host = os config "igloo";
        alice = host.home-manager.users.alice.home.sessionVariables;
        tux = host.home-manager.users.tux.home.sessionVariables;
        blocked = (os (cross false) "igloo").environment.etc;
      in
      {
        expr = {
          all = [
            alice.FROM_HOST
            tux.FROM_HOST
          ];
          named = alice.FROM_NAMED_HOST;
          tuxNamed = tux ? FROM_NAMED_HOST;
          user = host.environment.etc.from-user.text;
          namedUser = host.environment.etc.from-named-user.text;
          blocked = [
            (blocked ? from-user)
            (blocked ? from-named-user)
          ];
        };
        expected = {
          all = [
            "all"
            "all"
          ];
          named = "alice";
          tuxNamed = false;
          user = "tux";
          namedUser = "igloo";
          blocked = [
            false
            false
          ];
        };
      };

    test-required-state-version = {
      expr =
        (os (statesRequired { den.hosts.x86_64-linux.igloo.stateVersion = "24.11"; }) "igloo")
        .system.stateVersion;
      expected = "24.11";
    };

    test-aspect-submodule-and-metadata =
      let
        config = evaluate [
          state
          (
            { den, ... }:
            {
              _file = toString ./configure-aspects.nix;
              den.hosts.x86_64-linux.laptop = { };
              den.aspects.tools =
                { config, lib, ... }:
                {
                  options.editor = lib.mkOption {
                    type = lib.types.str;
                    default = "vim";
                  };
                  config.meta.owner = "desktop";
                  config.nixos.environment.variables.EDITOR = config.editor;
                  config.nixos.environment.variables.ASPECT_OWNER = config.meta.owner;
                };
              den.aspects.laptop.includes = [ den.aspects.tools ];
            }
          )
        ];
        variables = (os config "laptop").environment.variables;
      in
      {
        expr = {
          inherit (variables) EDITOR ASPECT_OWNER;
          inherit (config.den.aspects.tools.meta) loc name;
          selfEditor = config.den.aspects.tools.meta.self.editor;
          file = lib.hasSuffix "/configure-aspects.nix" config.den.aspects.tools.meta.file;
        };
        expected = {
          EDITOR = "vim";
          ASPECT_OWNER = "desktop";
          loc = [
            "den"
            "aspects"
            "tools"
          ];
          name = "den.aspects.tools";
          selfEditor = "vim";
          file = true;
        };
      };
  };

  flake.tests.docs-configure-aspects-nix-unit.test-default-kernel-packages-collides = {
    expr =
      (kernelConfig {
        den.default.includes = [
          (
            { host, ... }:
            {
              nixos = kernelModule { inherit host; };
            }
          )
        ];
      }).boot.kernelPackages.kernel.drvPath;
    expectedError = {
      type = "ThrownError";
      msg = "is defined multiple times";
    };
  };

  flake.tests.docs-configure-aspects-nix-unit.test-missing-required-state-version = {
    expr = (os (statesRequired { den.hosts.x86_64-linux.igloo = { }; }) "igloo").system.stateVersion;
    expectedError = {
      type = "ThrownError";
      msg = "stateVersion' is used but not defined";
    };
  };
}
