# Backed examples and transition-vs-acknowledged tests for
# docs/src/content/docs/explanation/crossing-scopes.mdx.
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        {
          den.default.nixos.system.stateVersion = "25.11";
          den.default.homeManager.home.stateVersion = "25.11";
        }
      ]
      ++ modules;
    }).config;

  sharedSetup =
    {
      ack ? true,
    }:
    {
      den.migrations.user-host-content.acknowledged = ack;
      den.hosts.x86_64-linux.igloo.users.tux = { };
    };

  mods = igloo: builtins.filter (m: m == "own" || m == "provided") igloo.boot.kernelModules;

  # "Quirk values stay where they are emitted": a quirk `ports`; tux emits
  # [ 22 ], the host none of its own. `seen` is the host's ports pool;
  # `userModule` is what tux's own nixos module, reading its own pool, put on
  # the host.
  quirkCrossing =
    extra:
    let
      igloo =
        (evaluate [
          (sharedSetup { })
          (
            { den, lib, ... }:
            {
              den.attributes.ports.description = "Ports to open";
              den.aspects.tux.ports = [ 22 ];
              den.aspects.tux.nixos =
                { ports, ... }:
                {
                  environment.etc."tux-ports".text = builtins.toJSON ports;
                };
              den.aspects.igloo.nixos =
                { ports, ... }:
                {
                  environment.etc."host-ports".text = builtins.toJSON ports;
                };
            }
          )
          extra
        ]).flake.nixosConfigurations.igloo.config;
    in
    {
      seen = builtins.fromJSON igloo.environment.etc."host-ports".text;
      userModule = igloo.environment.etc."tux-ports".text or null;
    };
in
{
  flake.tests.docs-crossing-scopes = {
    # user-aspects lifts tux's own nixos module (which reads tux's ports) to
    # the host, but not tux's ports into the host's pool; mutual-provider's
    # provides.to-hosts doesn't carry them either. expose does.
    test-quirk-values-stay-in-their-scope = {
      expr = {
        none = quirkCrossing { };
        userAspects = quirkCrossing (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.user-aspects ];
          }
        );
        mutualProvider = quirkCrossing (
          { den, ... }:
          {
            den.aspects.igloo.includes = [ den.batteries.mutual-provider ];
            den.aspects.tux.provides.to-hosts.ports = [ 8080 ];
          }
        );
        expose = quirkCrossing (
          { den, ... }:
          {
            den.policies.share-ports =
              { user, ... }:
              [
                (den.lib.policy.pipe.from "ports" [ den.lib.policy.pipe.expose ])
              ];
            den.schema.user.includes = [ den.policies.share-ports ];
          }
        );
      };
      expected = {
        none = {
          seen = [ ];
          userModule = null;
        };
        userAspects = {
          seen = [ ];
          userModule = "[22]";
        };
        mutualProvider = {
          seen = [ ];
          userModule = null;
        };
        expose = {
          seen = [ 22 ];
          userModule = null;
        };
      };
    };
    # A route naming a quirk is refused, for route and for a class-source
    # deliver. Needs den's quirk-route refusal.
    test-route-naming-a-quirk-is-an-error = {
      expr =
        map
          (
            effect:
            !(builtins.tryEval (
              builtins.deepSeq
                (quirkCrossing (
                  { den, lib, ... }:
                  {
                    den.policies.route-ports = { host, user, ... }: [ (effect den host) ];
                    den.schema.user.includes = [ den.policies.route-ports ];
                  }
                )).seen
                true
            )).success
          )
          [
            (
              den: host:
              den.lib.policy.route {
                fromClass = "ports";
                intoClass = "nixos";
                path = [
                  "networking"
                  "firewall"
                  "allowedTCPPorts"
                ];
                receiver = host;
              }
            )
            (
              den: host:
              den.lib.policy.deliver {
                from = "ports";
                to = "nixos";
                at = [
                  "networking"
                  "firewall"
                  "allowedTCPPorts"
                ];
              }
            )
          ];
      expected = [
        true
        true
      ];
    };
    # Content stays where it was written: acknowledged vs transition defaults.
    test-content-stays-acknowledged-vs-transition =
      let
        run =
          ack:
          let
            cfg = evaluate [
              (sharedSetup { inherit ack; })
              {
                den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
                den.aspects.tux = {
                  homeManager.programs.git.enable = true;
                  user.extraGroups = [ "wheel" ];
                  nixos.services.openssh.enable = true;
                };
              }
            ];
            ig = cfg.flake.nixosConfigurations.igloo.config;
          in
          {
            git = ig.home-manager.users.tux.programs.git.enable;
            wheel = builtins.elem "wheel" ig.users.users.tux.extraGroups;
            ssh = ig.services.openssh.enable;
          };
      in
      {
        expr = {
          acknowledged = run true;
          transition = run false;
        };
        expected = {
          acknowledged = {
            git = true;
            wheel = true;
            ssh = false;
          };
          transition = {
            git = true;
            wheel = true;
            ssh = true;
          };
        };
      };

    # Host-registered policy and den.default { host, user, ... } land on host even when acknowledged.
    test-registrant-host-policy-and-default =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];
              den.hosts.x86_64-linux.igloo.users.pingu = { };
              den.default.includes = [
                (
                  { host, user, ... }:
                  {
                    nixos.environment.etc."def-${user.name}".text = host.name;
                  }
                )
              ];
              den.policies.host-and-user =
                { host, user, ... }:
                [
                  (den.lib.policy.include {
                    nixos.environment.etc."host-${user.name}".text = host.name;
                    homeManager.home.sessionVariables.FROM_HOST_POL = user.name;
                  })
                ];
              den.schema.host.includes = [ den.policies.host-and-user ];
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          defTux = ig.environment.etc."def-tux".text;
          defPingu = ig.environment.etc."def-pingu".text;
          hostTux = ig.environment.etc."host-tux".text;
          userHm = ig.home-manager.users.tux.home.sessionVariables.FROM_HOST_POL;
        };
        expected = {
          defTux = "igloo";
          defPingu = "igloo";
          hostTux = "igloo";
          userHm = "tux";
        };
      };

    # policy.provide: with vs without receiver, acknowledged vs transition.
    test-policy-provide-receiver =
      let
        run =
          { ack, withReceiver }:
          let
            cfg = evaluate [
              (sharedSetup { inherit ack; })
              (
                { den, ... }:
                {
                  den.hosts.x86_64-linux.igloo.users.pingu = { };
                  den.policies.user-motd =
                    { host, user, ... }:
                    [
                      (den.lib.policy.provide (
                        {
                          class = host.class;
                          module.environment.etc."motd.d/${user.userName}".text = "Hello, ${user.userName}";
                        }
                        // lib.optionalAttrs withReceiver { receiver = host; }
                      ))
                    ];
                  den.schema.user.includes = [ den.policies.user-motd ];
                }
              )
            ];
            ig = cfg.flake.nixosConfigurations.igloo.config;
          in
          {
            tux = ig.environment.etc."motd.d/tux".text or null;
            pingu = ig.environment.etc."motd.d/pingu".text or null;
          };
      in
      {
        expr = {
          ackWith = run {
            ack = true;
            withReceiver = true;
          };
          transWith = run {
            ack = false;
            withReceiver = true;
          };
          ackWithout = run {
            ack = true;
            withReceiver = false;
          };
        };
        expected = {
          ackWith = {
            tux = "Hello, tux";
            pingu = "Hello, pingu";
          };
          transWith = {
            tux = "Hello, tux";
            pingu = "Hello, pingu";
          };
          ackWithout = {
            tux = null;
            pingu = null;
          };
        };
      };

    # policy.route: firewall class with and without receiver, plus standalone home guard.
    test-policy-route-firewall =
      let
        run =
          withReceiver:
          let
            cfg = evaluate [
              (sharedSetup { ack = true; })
              (
                { den, ... }:
                {
                  den.homes.x86_64-linux."tux@igloo" = { };
                  den.classes.firewall.description = "Firewall ports a user needs on its host";
                  den.policies.firewall-to-host =
                    {
                      host,
                      user,
                      home ? null,
                      ...
                    }:
                    lib.optional (host ? class && home == null) (
                      den.lib.policy.route (
                        {
                          fromClass = "firewall";
                          intoClass = host.class;
                          path = [
                            "networking"
                            "firewall"
                          ];
                        }
                        // lib.optionalAttrs withReceiver { receiver = host; }
                      )
                    );
                  den.default.includes = [
                    den.batteries.define-user
                  ];
                  den.aspects.tux.includes = [ den.policies.firewall-to-host ];
                  den.aspects.tux.firewall.allowedTCPPorts = [ 8080 ];
                }
              )
            ];
          in
          {
            ports = cfg.flake.nixosConfigurations.igloo.config.networking.firewall.allowedTCPPorts;
            homeUser = cfg.flake.homeConfigurations."tux@igloo".config.home.username;
          };
      in
      {
        expr = {
          withReceiver = run true;
          withoutReceiver = run false;
        };
        expected = {
          withReceiver = {
            ports = [ 8080 ];
            homeUser = "tux";
          };
          withoutReceiver = {
            ports = [ ];
            homeUser = "tux";
          };
        };
      };

    # Unguarded route in den.aspects.tux.includes throws on standalone home tux@igloo.
    test-policy-route-unguarded-standalone-home-throws =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.homes.x86_64-linux."tux@igloo" = { };
              den.classes.firewall.description = "Firewall ports a user needs on its host";
              den.policies.firewall-to-host =
                { host, user, ... }:
                [
                  (den.lib.policy.route {
                    fromClass = "firewall";
                    intoClass = host.class;
                    path = [
                      "networking"
                      "firewall"
                    ];
                    receiver = host;
                  })
                ];
              den.default.includes = [
                den.batteries.define-user
              ];
              den.aspects.tux.includes = [ den.policies.firewall-to-host ];
              den.aspects.tux.firewall.allowedTCPPorts = [ 8080 ];
            }
          )
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "delivery receiver 'igloo' is not an entity on the chain of scope 'home=tux@igloo";
        };
        expr = cfg.flake.homeConfigurations."tux@igloo".config.home.username;
      };

    # Receiver-less provide: host-registered lands on host; user-registered stays in user scope.
    test-receiverless-host-vs-user-registrant =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.policies.host-reg =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.from-host-reg.text = user.name;
                  })
                ];
              den.policies.user-reg =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.from-user-reg.text = user.name;
                  })
                ];
              den.schema.host.includes = [ den.policies.host-reg ];
              den.schema.user.includes = [ den.policies.user-reg ];
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          hostRegLands = ig.environment.etc ? from-host-reg;
          userRegLands = ig.environment.etc ? from-user-reg;
        };
        expected = {
          hostRegLands = true;
          userRegLands = false;
        };
      };

    # den.batteries.forward: account submodule + firewall plain attrset with adaptArgs = lib.id.
    test-forward-with-receiver-and-adapt-args =
      let
        run =
          withReceiver:
          let
            cfg = evaluate [
              (sharedSetup { ack = true; })
              (
                { den, ... }:
                {
                  den.classes.account.description = "Settings for the user's account on its host";
                  den.classes.fw.description = "Firewall ports";
                  den.schema.user.includes = [
                    (
                      { host, user }:
                      den.batteries.forward (
                        {
                          each = [ user ];
                          fromClass = _: "account";
                          intoClass = _: host.class;
                          intoPath = u: [
                            "users"
                            "users"
                            u.userName
                          ];
                        }
                        // lib.optionalAttrs withReceiver { receiver = host; }
                      )
                    )
                    (
                      { host, user }:
                      den.batteries.forward (
                        {
                          each = [ user ];
                          fromClass = _: "fw";
                          intoClass = _: host.class;
                          intoPath = _: [
                            "networking"
                            "firewall"
                          ];
                          adaptArgs = lib.id;
                        }
                        // lib.optionalAttrs withReceiver { receiver = host; }
                      )
                    )
                  ];
                  den.aspects.tux.account.description = "Tux";
                  den.aspects.tux.fw.allowedTCPPorts = [ 9090 ];
                }
              )
            ];
            ig = cfg.flake.nixosConfigurations.igloo.config;
          in
          {
            desc = ig.users.users.tux.description;
            ports = ig.networking.firewall.allowedTCPPorts;
          };
      in
      {
        expr = {
          withReceiver = run true;
          withoutReceiver = run false;
        };
        expected = {
          withReceiver = {
            desc = "Tux";
            ports = [ 9090 ];
          };
          withoutReceiver = {
            desc = "";
            ports = [ ];
          };
        };
      };

    # Receiver matching: copied record keeps id_hash; sibling host and non-record throw.
    test-receiver-copy-succeeds =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.policies.p =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.copied.text = "ok";
                    receiver = host // {
                      extra = 1;
                    };
                  })
                ];
              den.schema.user.includes = [ den.policies.p ];
            }
          )
        ];
      in
      {
        expr = cfg.flake.nixosConfigurations.igloo.config.environment.etc.copied.text;
        expected = "ok";
      };

    test-receiver-sibling-host-throws =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { config, den, ... }:
            {
              den.hosts.x86_64-linux.iceberg = { };
              den.policies.p =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.bad.text = "x";
                    receiver = config.den.hosts.x86_64-linux.iceberg;
                  })
                ];
              den.schema.user.includes = [ den.policies.p ];
            }
          )
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "delivery receiver 'iceberg' is not an entity on the chain of scope";
        };
        expr = cfg.flake.nixosConfigurations.igloo.config.environment.etc;
      };

    test-receiver-non-record-throws =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.policies.p =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.bad.text = "x";
                    receiver = "igloo";
                  })
                ];
              den.schema.user.includes = [ den.policies.p ];
            }
          )
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "is not an entity record";
        };
        expr = cfg.flake.nixosConfigurations.igloo.config.environment.etc;
      };

    test-receiver-plain-attrset-elsewhere-throws =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.policies.p =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.bad.text = "x";
                    receiver = {
                      name = "elsewhere";
                    };
                  })
                ];
              den.schema.user.includes = [ den.policies.p ];
            }
          )
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "delivery receiver 'elsewhere' is not an entity on the chain of scope";
        };
        expr = cfg.flake.nixosConfigurations.igloo.config.environment.etc;
      };

    test-receiver-plain-attrset-name-collision-throws =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.policies.p =
                { host, user, ... }:
                [
                  (den.lib.policy.provide {
                    class = host.class;
                    module.environment.etc.bad.text = "x";
                    receiver = {
                      name = "igloo";
                    };
                  })
                ];
              den.schema.user.includes = [ den.policies.p ];
            }
          )
        ];
      in
      {
        expectedError = {
          type = "ThrownError";
          msg = "share a name but only one carries an id_hash";
        };
        expr = cfg.flake.nixosConfigurations.igloo.config.environment.etc;
      };

    # Guests that rebind host: capture parent record so guest routes to igloo.
    test-guest-rebinds-host =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            let
              cuda = {
                name = "cuda";
                class = "nixos";
                id_hash = "guest:cuda";
                aspect = den.aspects.cuda;
              };
              deliverGuest =
                parent:
                den.lib.policy.mkPolicy "deliver-guest" (
                  { ... }@args:
                  lib.optionals (!(args ? user) && !(args ? home)) [
                    (den.lib.policy.route {
                      fromClass = "nixos";
                      intoClass = "nixos";
                      collectSubtree = true;
                      reinstantiate = true;
                      path = [
                        "microvm"
                        "vms"
                        "cuda"
                        "config"
                      ];
                      receiver = parent;
                    })
                  ]
                );
            in
            {
              den.schema.guest = {
                isEntity = true;
                parent = "host";
              };
              den.aspects.igloo.nixos =
                { lib, ... }:
                {
                  options.microvm.vms.cuda.config = lib.mkOption {
                    type = lib.types.deferredModule;
                    default = { };
                  };
                };
              den.aspects.cuda.nixos.guestMsg = "from-cuda";
              den.policies.resolve-guests =
                { host, ... }:
                lib.optionals (host.name == "igloo") [
                  (den.lib.policy.resolve.to.withIncludes "guest" [ (deliverGuest host) ] {
                    guest = cuda;
                    host = cuda;
                  })
                ];
              den.schema.host.includes = [ den.policies.resolve-guests ];
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
        guestEval = lib.evalModules {
          modules = [
            {
              options.guestMsg = lib.mkOption {
                type = lib.types.str;
                default = "";
              };
            }
            ig.microvm.vms.cuda.config
          ];
        };
      in
      {
        expr = {
          guestMsg = guestEval.config.guestMsg;
          iglooUnpolluted = !(ig ? guestMsg);
        };
        expected = {
          guestMsg = "from-cuda";
          iglooUnpolluted = true;
        };
      };

    # Crossing down: policy.resolve { site = "office"; } reaches child users on igloo only.
    test-crossing-down-policy-resolve =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.schema.user.classes = lib.mkDefault [ "homeManager" ];
              den.hosts.x86_64-linux.iceberg.users.tux = { };
              den.policies.office-site =
                { host, ... }: lib.optional (host.name == "igloo") (den.lib.policy.resolve { site = "office"; });
              den.schema.host.includes = [ den.policies.office-site ];
              den.aspects.tux.includes = [
                (
                  { site, ... }:
                  {
                    homeManager.home.sessionVariables.SITE = site;
                  }
                )
              ];
            }
          )
        ];
      in
      {
        expr = {
          igloo =
            cfg.flake.nixosConfigurations.igloo.config.home-manager.users.tux.home.sessionVariables.SITE
              or null;
          iceberg =
            cfg.flake.nixosConfigurations.iceberg.config.home-manager.users.tux.home.sessionVariables.SITE
              or null;
        };
        expected = {
          igloo = "office";
          iceberg = null;
        };
      };

    # mutual-provider: acknowledged with/without battery, and transition-default excludes.
    test-mutual-provider-explicit-and-absent =
      let
        run =
          includeBattery:
          let
            cfg = evaluate [
              (sharedSetup { ack = true; })
              (
                { den, ... }:
                {
                  den.schema.host.includes = lib.optional includeBattery den.batteries.mutual-provider;
                  den.aspects.tux = {
                    provides.to-hosts.nixos.services.openssh.enable = true;
                    provides.igloo.nixos.programs.neovim.enable = true;
                  };
                }
              )
            ];
            ig = cfg.flake.nixosConfigurations.igloo.config;
          in
          {
            ssh = ig.services.openssh.enable;
            neovim = ig.programs.neovim.enable;
          };
      in
      {
        expr = {
          withBattery = run true;
          withoutBattery = run false;
        };
        expected = {
          withBattery = {
            ssh = true;
            neovim = true;
          };
          withoutBattery = {
            ssh = false;
            neovim = false;
          };
        };
      };

    # Excluding mutual-provider during the transition vs excluding both vs acknowledged.
    test-exclude-mutual-provider-transition-and-acknowledged =
      let
        run =
          {
            ack,
            includeMutual ? false,
            excludes,
          }:
          (evaluate [
            (sharedSetup { inherit ack; })
            (
              { den, ... }:
              {
                den.schema.host.includes = lib.optional includeMutual den.batteries.mutual-provider;
                den.aspects.tux.provides.to-hosts.nixos.environment.etc.prov.text = "x";
                den.aspects.igloo.excludes = excludes den;
              }
            )
          ]).flake.nixosConfigurations.igloo.config.environment.etc ? prov;
      in
      {
        expr = {
          excludeMutualAloneTransition = run {
            ack = false;
            excludes = den: [ den.batteries.mutual-provider ];
          };
          excludeBothTransition = run {
            ack = false;
            excludes = den: [
              den.batteries.mutual-provider
              den.batteries.user-aspects
            ];
          };
          excludeMutualAcknowledged = run {
            ack = true;
            includeMutual = true;
            excludes = den: [ den.batteries.mutual-provider ];
          };
        };
        expected = {
          excludeMutualAloneTransition = true;
          excludeBothTransition = false;
          excludeMutualAcknowledged = false;
        };
      };

    # user-aspects: filtered { users = [ "tux" ]; } and inert when included on a user.
    test-user-aspects-filtered-and-inert-on-user =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.hosts.x86_64-linux.igloo.users.pingu = { };
              den.hosts.x86_64-linux.iceberg.users.tux = { };
              den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
              den.aspects.tux.includes = [ den.batteries.user-aspects ];
              den.aspects.tux.nixos.environment.etc.from-tux.text = "t";
              den.aspects.pingu.nixos.environment.etc.from-pingu.text = "p";
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
        ic = cfg.flake.nixosConfigurations.iceberg.config;
      in
      {
        expr = {
          iglooTux = ig.environment.etc ? from-tux;
          iglooPingu = ig.environment.etc ? from-pingu;
          icebergTuxInertOnUser = ic.environment.etc ? from-tux;
        };
        expected = {
          iglooTux = true;
          iglooPingu = false;
          icebergTuxInertOnUser = false;
        };
      };

    # "A migration that works both ways": identical result with transition defaults on and acknowledged.
    test-migration-both-ways =
      let
        run =
          ack:
          let
            cfg = evaluate [
              (sharedSetup { inherit ack; })
              (
                { den, ... }:
                {
                  den.schema.host.includes = [
                    den.batteries.user-aspects
                    den.batteries.mutual-provider
                  ];
                  den.aspects.tux = {
                    nixos.boot.kernelModules = [ "own" ];
                    provides.to-hosts.nixos.boot.kernelModules = [ "provided" ];
                  };
                }
              )
            ];
          in
          mods cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          transition = run false;
          acknowledged = run true;
        };
        expected = {
          transition = [
            "own"
            "provided"
          ];
          acknowledged = [
            "own"
            "provided"
          ];
        };
      };

    # A user's policies.to-hosts: stays in tux when acknowledged; lands under transition or user-aspects.
    test-user-policies-to-hosts =
      let
        run =
          { ack, withUA }:
          (evaluate [
            (sharedSetup { inherit ack; })
            (
              { den, ... }:
              {
                den.aspects.igloo.includes = lib.optional withUA den.batteries.user-aspects;
                den.aspects.tux.policies.to-hosts =
                  { host, user, ... }: [ (den.lib.policy.include { nixos.services.openssh.enable = true; }) ];
                den.aspects.tux.includes = [ den.aspects.tux.policies.to-hosts ];
              }
            )
          ]).flake.nixosConfigurations.igloo.config.services.openssh.enable;
      in
      {
        expr = {
          acknowledgedNoUA = run {
            ack = true;
            withUA = false;
          };
          transitionNoUA = run {
            ack = false;
            withUA = false;
          };
          acknowledgedWithUA = run {
            ack = true;
            withUA = true;
          };
        };
        expected = {
          acknowledgedNoUA = false;
          transitionNoUA = true;
          acknowledgedWithUA = true;
        };
      };

    # Known limit: nested policy.exclude removes nothing; aspect excludes and direct policy work.
    test-known-limit-nested-policy-exclude =
      let
        hasPlain =
          extra:
          (evaluate [
            (sharedSetup { ack = true; })
            { den.aspects.plain.nixos.environment.etc.plain.text = "yes"; }
            extra
          ]).flake.nixosConfigurations.igloo.config.environment.etc ? plain;
      in
      {
        expr = {
          nestedPolicyExclude = hasPlain (
            { den, ... }:
            {
              den.aspects.igloo.includes = [
                den.aspects.plain
                (den.lib.policy.mkPolicy "outer" (
                  { host, ... }:
                  [
                    (den.lib.policy.include (
                      den.lib.policy.mkPolicy "ex" ({ host, ... }: [ (den.lib.policy.exclude den.aspects.plain) ])
                    ))
                  ]
                ))
              ];
            }
          );
          aspectExcludes = hasPlain (
            { den, ... }:
            {
              den.aspects.igloo.includes = [ den.aspects.plain ];
              den.aspects.igloo.excludes = [ den.aspects.plain ];
            }
          );
          directPolicyExclude = hasPlain (
            { den, ... }:
            {
              den.aspects.igloo.includes = [
                den.aspects.plain
                (den.lib.policy.mkPolicy "ex" ({ host, ... }: [ (den.lib.policy.exclude den.aspects.plain) ]))
              ];
            }
          );
        };
        expected = {
          nestedPolicyExclude = true;
          aspectExcludes = false;
          directPolicyExclude = false;
        };
      };

    # Deprecated isolated flag: prevents user-aspects lift, never blocks receiver = host.
    test-isolated-deprecated-behavior =
      let
        cfg = evaluate [
          (sharedSetup { ack = true; })
          (
            { den, ... }:
            {
              den.schema.user.isolated = true;
              den.aspects.igloo.includes = [ den.batteries.user-aspects ];
              den.aspects.tux = {
                nixos.environment.etc.from-tux.text = "x";
                user.extraGroups = [ "wheel" ];
              };
            }
          )
        ];
        ig = cfg.flake.nixosConfigurations.igloo.config;
      in
      {
        expr = {
          liftedByUserAspects = ig.environment.etc ? from-tux;
          userClassStillCrosses = builtins.elem "wheel" ig.users.users.tux.extraGroups;
        };
        expected = {
          liftedByUserAspects = false;
          userClassStillCrosses = true;
        };
      };
  };
}
