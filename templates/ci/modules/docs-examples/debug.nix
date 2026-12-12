{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs.inputs = { inherit (inputs) den nixpkgs; };
      modules = [
        inputs.den.flakeModule
        fixture
      ]
      ++ modules;
    }).config;
  fixture =
    { den, ... }:
    {
      flake.den = den;

      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.aspects.debug-marker.nixos.environment.etc."den-debug".text = "ready";
      den.aspects.igloo.includes = [
        den.batteries.hostname
        den.aspects.debug-marker
      ];
    };
  traceModule = {
    den.aspects.igloo.includes = [
      (
        { host, ... }@ctx:
        builtins.trace (builtins.attrNames ctx) {
          nixos.environment.etc."den-debug-context".text = host.name;
        }
      )
    ];
  };
  breakModule = {
    den.aspects.igloo.includes = [
      (
        { host, ... }:
        builtins.break {
          nixos.environment.etc."den-debug-context".text = host.name;
        }
      )
    ];
  };
  cfg = evaluate [ ];
  inherit (cfg.flake) den;
  host = den.hosts.x86_64-linux.igloo;
  marker = system: system.config.environment.etc.den-debug.text;
  local =
    module:
    host.instantiate {
      modules = [
        module
        {
          nixpkgs.hostPlatform = host.system;
          system.stateVersion = "25.11";
        }
      ];
    };
  pathCheck =
    (den.lib.capture.captureWithPathsWith {
      classes = [ "nixos" ];
      root = den.lib.resolveEntity "host" { inherit host; };
      ctx = { inherit host; };
    }).pathsByClass.nixos ? debug-marker;
in
{
  flake.tests.docs-debug = {
    test-generated-values = {
      expr = {
        marker = marker cfg.flake.nixosConfigurations.igloo;
        hostname = cfg.flake.nixosConfigurations.igloo.config.networking.hostName;
        inherit (host) class;
      };
      expected = {
        marker = "ready";
        hostname = "igloo";
        class = "nixos";
      };
    };
    test-policy-targets-and-captured-path = {
      expr = {
        targets =
          map (target: target.user.name)
            (den.lib.policyInspect.inspect {
              kind = "host";
              context = { inherit host; };
            }).host-to-users.targets;
        hasMarker = pathCheck;
      };
      expected = {
        targets = [ "tux" ];
        hasMarker = true;
      };
    };
    test-isolated-resolutions = {
      expr = [
        (marker (local (den.lib.aspects.resolve "nixos" den.aspects.debug-marker)))
        (marker (
          host.instantiate {
            modules = [
              host.mainModule
              { nixpkgs.hostPlatform = host.system; }
            ];
          }
        ))
      ];
      expected = [
        "ready"
        "ready"
      ];
    };
    test-trace-and-break-preserve-value = {
      expr =
        map
          (
            module:
            (evaluate [ module ]).flake.nixosConfigurations.igloo.config.environment.etc.den-debug-context.text
          )
          [
            traceModule
            breakModule
          ];
      expected = [
        "igloo"
        "igloo"
      ];
    };
  };
}
