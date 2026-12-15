{ inputs, lib, ... }:
let
  ports =
    modules:
    let
      cfg =
        (lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [ inputs.den.flakeModule ] ++ modules;
        }).config;
    in
    cfg.flake.nixosConfigurations.igloo.config.networking.firewall.allowedTCPPorts;

  local =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.requestedPorts.description = "TCP ports requested by features";

      den.aspects.web.requestedPorts = [
        80
        443
      ];
      den.aspects.database.requestedPorts = 5432;
      den.aspects.firewall.nixos =
        { requestedPorts, ... }:
        {
          networking.firewall.allowedTCPPorts = lib.sort builtins.lessThan requestedPorts;
        };

      den.aspects.igloo.includes = [
        den.aspects.firewall
        den.aspects.web
        den.aspects.database
      ];
    };
  exposed =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.attributes.requestedPorts.description = "TCP ports requested by features";

      den.aspects.tux.requestedPorts = [
        8080
        9090
      ];
      den.policies.expose-app-port =
        { user, ... }:
        [
          (pipe.from "requestedPorts" [
            (pipe.filter (port: port == 8080))
            pipe.expose
          ])
        ];
      den.aspects.tux.includes = [ den.policies.expose-app-port ];

      den.aspects.igloo = {
        requestedPorts = 443;
        nixos =
          { requestedPorts, ... }:
          {
            networking.firewall.allowedTCPPorts = lib.sort builtins.lessThan requestedPorts;
          };
      };
    };

  # "Use data during resolution": an aspect function chooses an include from
  # the pool.
  duringResolution =
    withWeb:
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.attributes.requestedPorts.description = "TCP ports requested by features";

      den.aspects.web.requestedPorts = [
        80
        443
      ];
      den.aspects.audit.nixos.environment.etc."port-audit".text = "ports requested";

      den.aspects.igloo.includes = lib.optional withWeb den.aspects.web ++ [
        (
          { requestedPorts, ... }:
          {
            includes = lib.optional (requestedPorts != [ ]) den.aspects.audit;
          }
        )
      ];
    };
  etcOf =
    modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config.flake.nixosConfigurations.igloo.config.environment.etc;
in
{
  flake.tests.docs-attributes-and-pipes = {
    test-aspect-function-reads-pool = {
      expr = map (withWeb: (etcOf [ (duringResolution withWeb) ]) ? "port-audit") [
        true
        false
      ];
      expected = [
        true
        false
      ];
    };

    test-local-producers = {
      expr = ports [ local ];
      expected = [
        80
        443
        5432
      ];
    };

    test-local-consumer-without-producers = {
      expr = ports [
        local
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = lib.mkForce [ den.aspects.firewall ];
          }
        )
      ];
      expected = [ ];
    };

    test-filtered-exposure = {
      expr = ports [ exposed ];
      expected = [
        443
        8080
      ];
    };

    test-user-pool-is-isolated-without-exposure = {
      expr = ports [
        exposed
        { den.aspects.tux.includes = lib.mkForce [ ]; }
      ];
      expected = [ 443 ];
    };
  };
}
