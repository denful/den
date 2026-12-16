# Examples from docs/src/content/docs/reference/batteries.mdx.
{
  denTest,
  inputs,
  lib,
  ...
}:
let
  osConfig =
    extraInputs: module:
    (lib.evalModules {
      specialArgs.inputs = inputs // extraInputs;
      modules = [
        inputs.den.flakeModule
        module
      ];
    }).config;
  moduleBody =
    {
      class,
      native ? false,
    }:
    { den, ... }:
    {
      den.default.includes = [ den.batteries.flake-scope ];
      den.hosts.x86_64-linux.igloo = { };
      den.aspects.igloo.nixos = [
        class
        (lib.optionalAttrs native {
          _module.args.inputs.marker = "native";
        })
      ];
    };
  mixedInputs =
    { inputs, pkgs, ... }:
    {
      environment.etc.flake-scope.text = inputs.marker or pkgs.system;
    };
  configFor = args: (osConfig { } (moduleBody args)).flake.nixosConfigurations.igloo.config;
  loose = lib.types.submodule {
    freeformType = lib.types.lazyAttrsOf lib.types.unspecified;
  };
  hjemModule =
    { lib, ... }:
    {
      options.hjem.users = lib.mkOption {
        type = lib.types.attrsOf loose;
        default = { };
      };
    };
  maidModule =
    { lib, ... }:
    {
      options.users.users = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.maid = lib.mkOption {
              type = loose;
              default = { };
            };
          }
        );
      };
    };
  selectedUsers =
    { den, ... }:
    {
      den.migrations.user-host-content.acknowledged = true;
      den.hosts.x86_64-linux.igloo.users = {
        tux = { };
        pingu = { };
      };
      den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
      den.aspects.tux.os.environment.etc.from-tux.text = "tux";
      den.aspects.pingu.nixos.environment.etc.from-pingu.text = "pingu";
    };
  mutual =
    accept:
    denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.migrations.user-host-content.acknowledged = true;
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo = {
          includes = lib.optional accept den.batteries.mutual-provider;
          provides.to-users.homeManager.home.sessionVariables.FROM_HOST = "igloo";
        };
        den.aspects.tux.provides.igloo.nixos.environment.etc.from-user.text = "tux";
        expr = {
          host = igloo.environment.etc.from-user.text or null;
          home = tuxHm.home.sessionVariables.FROM_HOST;
        };
        expected = {
          host = if accept then "tux" else null;
          home = "igloo";
        };
      }
    );
in
{
  flake.tests.docs-batteries = {
    test-flake-scope = denTest (
      { den, igloo, ... }:
      {
        den.default.includes = [ den.batteries.flake-scope ];
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.includes = [
          (
            {
              host,
              inputs,
              lib,
              ...
            }:
            {
              nixos =
                { pkgs, ... }:
                lib.mkIf (pkgs ? hello) {
                  environment.etc.version.text = inputs.nixpkgs.lib.version;
                };
            }
          )
        ];
        den.aspects.igloo.nixos =
          { den, ... }:
          {
            environment.etc.direct.text = if den ? lib then "available" else "missing";
          };
        expr = {
          version = igloo.environment.etc.version.text;
          direct = igloo.environment.etc.direct.text;
        };
        expected = {
          version = inputs.nixpkgs.lib.version;
          direct = "available";
        };
      }
    );

    test-flake-scope-native-arguments = {
      expr =
        let
          native = configFor {
            class = mixedInputs;
            native = true;
          };
          special = configFor {
            class =
              { lib, pkgs, ... }:
              {
                environment.etc.flake-scope.text = if lib ? mkIf && pkgs ? hello then "nixos" else "missing";
              };
          };
          collisions = cfg: builtins.filter (lib.hasInfix "collision — class-wins") cfg.warnings;
        in
        {
          moduleArg = native.environment.etc.flake-scope.text;
          moduleWarnings = builtins.length (collisions native);
          specialArg = special.environment.etc.flake-scope.text;
          specialWarnings = builtins.length (collisions special);
        };
      expected = {
        moduleArg = "native";
        moduleWarnings = 1;
        specialArg = "nixos";
        specialWarnings = 0;
      };
    };

    test-class-integrations = {
      expr =
        let
          config =
            osConfig
              {
                hjem.nixosModules.default = hjemModule;
                nix-maid.nixosModules.default = maidModule;
              }
              (
                { den, ... }:
                {
                  den.hosts.x86_64-linux.igloo.users.alice.classes = [
                    "user"
                    "homeManager"
                    "hjem"
                    "maid"
                  ];
                  den.hosts.x86_64-linux.iceberg.users.alice = { };
                  den.hosts.x86_64-linux.off = {
                    users.alice.classes = [
                      "user"
                      "homeManager"
                      "hjem"
                      "maid"
                    ];
                    home-manager.enable = false;
                    hjem.enable = false;
                    nix-maid.enable = false;
                  };
                  den.schema.hm-host.includes = [ { nixos.environment.etc.hm-host-hook.text = "enabled"; } ];
                  den.default.includes = [ den.batteries.define-user ];
                  den.default.homeManager.home.stateVersion = "25.11";
                  den.default.nixos.system.stateVersion = "25.11";
                  den.aspects.alice = {
                    homeManager =
                      { osConfig, ... }:
                      {
                        programs.git.enable = true;
                        home.sessionVariables.HOST_MARK = osConfig.environment.etc.host-mark.text;
                      };
                    hjem.files.".config/demo".text = "hi";
                    maid.file.home.".demo".text = "hi";
                  };
                  den.aspects.igloo.nixos.environment.etc.host-mark.text = "igloo";
                  den.aspects.off.nixos.environment.etc.host-mark.text = "off";
                }
              );
          host = name: config.den.hosts.x86_64-linux.${name};
          os = name: config.flake.nixosConfigurations.${name}.config;
          enable =
            name:
            map (kind: (host name).${kind}.enable) [
              "home-manager"
              "hjem"
              "nix-maid"
            ];
          present =
            name:
            let
              cfg = os name;
            in
            [
              cfg.home-manager.users.alice.programs.git.enable
              cfg.home-manager.users.alice.home.sessionVariables.HOST_MARK
              cfg.hjem.users.alice.files.".config/demo".text
              cfg.users.users.alice.maid.file.home.".demo".text
              (cfg.environment.etc ? hm-host-hook)
            ];
        in
        {
          defaultClasses = (host "iceberg").users.alice.classes;
          defaultOn = enable "igloo";
          defaultOff = enable "iceberg";
          on = present "igloo";
          optedInWithHostPolicyOff = present "off";
        };
      expected = {
        defaultClasses = [ "user" ];
        defaultOn = [
          true
          true
          true
        ];
        defaultOff = [
          false
          false
          false
        ];
        on = [
          true
          "igloo"
          "hi"
          "hi"
          true
        ];
        optedInWithHostPolicyOff = [
          true
          "off"
          "hi"
          "hi"
          false
        ];
      };
    };

    test-host-aspects-and-insecure = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users = {
          tux.classes = [
            "user"
            "homeManager"
          ];
          pingu.classes = [
            "user"
            "homeManager"
          ];
        };
        den.aspects.igloo = {
          homeManager.home.sessionVariables.HOST_SETTING = "yes";
          user.description = "shared";
          nixos.home-manager.useGlobalPkgs = true;
        };
        den.aspects.tux.includes = [
          den.batteries.host-aspects
          (den.batteries.insecure [ "openssl-1.1.1w" ])
        ];
        expr = {
          hm = tuxHm.home.sessionVariables.HOST_SETTING;
          optedIn = igloo.users.users.tux.description;
          other = igloo.home-manager.users.pingu.home.sessionVariables ? HOST_SETTING;
          insecure = builtins.elem "openssl-1.1.1w" igloo.nixpkgs.config.permittedInsecurePackages;
        };
        expected = {
          hm = "yes";
          optedIn = "shared";
          other = false;
          insecure = true;
        };
      }
    );

    test-import-tree = denTest (
      { den, config, ... }:
      {
        den.hosts.x86_64-linux.rockhopper = { };
        den.schema.host.includes = [
          (den.batteries.import-tree.provides.host ../../non-dendritic/hosts)
        ];
        expr = config.flake.nixosConfigurations.rockhopper.config.auto-imported;
        expected = true;
      }
    );

    # Includes user-attributes (#879).
    test-exported-battery-catalog = denTest (
      { den, ... }:
      {
        expr = builtins.attrNames den.batteries;
        expected = [
          "define-user"
          "flake-scope"
          "forward"
          "host-aspects"
          "hostname"
          "import-tree"
          "inputs'"
          "insecure"
          "mutual-provider"
          "primary-user"
          "self'"
          "tty-autologin"
          "unfree"
          "user-aspects"
          "user-attributes"
          "user-shell"
          "vm-autologin"
        ];
      }
    );

    test-user-aspects-selected-and-allowed = denTest (
      { den, igloo, ... }:
      {
        imports = [ selectedUsers ];
        den.aspects.igloo.admits = {
          default = "deny";
          allow = [ den.batteries.user-aspects ];
        };
        expr = {
          tux = igloo.environment.etc.from-tux.text;
          pingu = igloo.environment.etc ? from-pingu;
        };
        expected = {
          tux = "tux";
          pingu = false;
        };
      }
    );

    test-user-aspects-not-allowed-by-default-deny = denTest (
      { igloo, ... }:
      {
        imports = [ selectedUsers ];
        den.aspects.igloo.admits.default = "deny";
        expr = igloo.environment.etc ? from-tux;
        expectedError = {
          type = "ThrownError";
          msg = "it is not in admits.allow";
        };
      }
    );

    test-user-aspects-explicit-deny = denTest (
      { den, igloo, ... }:
      {
        imports = [ selectedUsers ];
        den.aspects.igloo.admits.deny = [ den.batteries.user-aspects ];
        expr = igloo.environment.etc ? from-tux;
        expected = false;
      }
    );

    test-mutual-provider-receiver = mutual true;
    test-mutual-provider-opt-out = mutual false;

    test-system-specialized-arguments = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.default.includes = [
          den.batteries.inputs'
          den.batteries.self'
        ];
        den.aspects.igloo.nixos =
          { inputs', self', ... }:
          {
            environment.etc.from-input.text = lib.getName inputs'.nixpkgs.legacyPackages.hello;
            environment.etc.from-self.text = lib.getName self'.packages.hello;
          };
        expr = {
          input = igloo.environment.etc.from-input.text;
          self = igloo.environment.etc.from-self.text;
        };
        expected = {
          input = "hello";
          self = "hello";
        };
      }
    );

    test-forward-captures-context-on-callable-aspect = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        den.classes.probe-source.description = "Forwarding context fixture";
        den.aspects.source =
          { tag, ... }:
          {
            probe-source.environment.etc.forward-context.text = tag;
          };
        den.aspects.igloo.includes = [
          (den.batteries.forward {
            each = [ "source" ];
            fromClass = _: "probe-source";
            intoClass = _: "nixos";
            fromAspect = _: den.aspects.source;
            fromCtx = _: { tag = "hello-tag"; };
          })
        ];
        expr = {
          callable = lib.isFunction den.aspects.source;
          wrappedAspect = builtins.isAttrs den.aspects.source;
          tag = igloo.environment.etc.forward-context.text;
        };
        expected = {
          callable = true;
          wrappedAspect = true;
          tag = "hello-tag";
        };
      }
    );

    test-forward-parameter-defaults = denTest (
      { den, ... }:
      let
        make =
          fromClass: args:
          (builtins.head
            (den.batteries.forward (
              {
                each = [ { resolved.name = "source"; } ];
                inherit fromClass;
              }
              // args
            )).includes
          ).meta.__forward;
        spec = make (_: "probe") { };
        adapted = make (_: "probe") {
          intoPath = _: [ "explicit" ];
          guard = { allow, ... }: allow;
          adaptArgs = args: args // { marker = "adapter"; };
          evalConfig = true;
        };
      in
      {
        den.classes.probe = {
          description = "Source class";
          forwardTo = {
            class = "nixos";
            path = [ "default" ];
          };
        };
        expr = {
          inherit (spec) intoClass staticIntoPath evalConfig;
          source = spec.sourceAspect.name;
          missingDestination = !(builtins.tryEval (make (_: "unknown") { }).intoClass).success;
          explicitPath = adapted.staticIntoPath;
          guarded = map (allow: adapted.guardFn { inherit allow; } { ok = true; }) [
            false
            true
          ];
          argument = (adapted.adaptArgsFn { }).marker;
        };
        expected = {
          intoClass = "nixos";
          staticIntoPath = [ "default" ];
          evalConfig = false;
          source = "source";
          missingDestination = true;
          explicitPath = [ "explicit" ];
          guarded = [
            { }
            { ok = true; }
          ];
          argument = "adapter";
        };
      }
    );

    test-user-class-and-composed-batteries = denTest (
      {
        den,
        igloo,
        tuxHm,
        ...
      }:
      {
        den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
        den.aspects.igloo.includes = [ den.batteries.hostname ];
        den.aspects.tux = {
          includes = [
            den.batteries.define-user
            den.batteries.primary-user
            (den.batteries.user-shell "fish")
            { homeManager.home.sessionVariables.EDITOR = "vim"; }
          ];
          user.description = "Account supplied through the user class";
        };
        expr = {
          inherit (igloo.networking) hostName;
          inherit (igloo.users.users.tux) description home isNormalUser;
          shell = lib.getName igloo.users.users.tux.shell;
          hmFish = tuxHm.programs.fish.enable;
          hmUser = tuxHm.home.username;
          groups = lib.sort builtins.lessThan igloo.users.users.tux.extraGroups;
          editor = tuxHm.home.sessionVariables.EDITOR;
        };
        expected = {
          hostName = "igloo";
          description = "Account supplied through the user class";
          home = "/home/tux";
          isNormalUser = true;
          shell = "fish";
          hmFish = true;
          hmUser = "tux";
          groups = [
            "networkmanager"
            "wheel"
          ];
          editor = "vim";
        };
      }
    );
  };
  flake.tests.docs-batteries-nix-unit = {
    test-mixed-flake-scope-inputs-missing = {
      expr = (configFor { class = mixedInputs; }).environment.etc.flake-scope.text;
      expectedError = {
        type = "EvalError";
        msg = "attribute '[^']*inputs[^']*' missing";
      };
    };
    test-mixed-flake-scope-den-missing = {
      expr =
        (configFor {
          class =
            { den, pkgs, ... }:
            {
              environment.etc.flake-scope.text = if den ? lib then pkgs.system else "missing";
            };
        }).environment.etc.flake-scope.text;
      expectedError = {
        type = "EvalError";
        msg = "attribute '[^']*den[^']*' missing";
      };
    };
  };
}
