{ inputs, lib, ... }:
let
  example =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.iceberg = { };
      den.hosts.aarch64-linux.floe = { };

      den.attributes.backends.description = "HTTP endpoints for the load balancer";
      den.aspects.igloo.backends = "10.0.0.1:8080";
      den.aspects.iceberg.backends = "10.0.0.2:80";
      den.aspects.floe.backends = "10.0.0.3:8080";

      den.policies.collect-backends =
        { host, ... }:
        [
          (pipe.from "backends" [
            (pipe.collect ({ host, ... }: true))
            pipe.withProvenance
          ])
        ];

      den.aspects.igloo.includes = [ den.policies.collect-backends ];
      den.aspects.igloo.nixos =
        { backends, ... }:
        {
          environment.etc."backends.txt".text = lib.concatStringsSep "\n" (
            lib.sort builtins.lessThan (map (entry: "${entry.source.host.name} ${entry.value}") backends)
          );
        };
    };
  report =
    modules:
    let
      cfg =
        (lib.evalModules {
          specialArgs.inputs = { inherit (inputs) den nixpkgs; };
          modules = [
            inputs.den.flakeModule
            example
          ]
          ++ modules;
        }).config;
    in
    cfg.flake.nixosConfigurations.igloo.config.environment.etc."backends.txt".text;
  collectAll =
    predicate:
    { den, ... }:
    {
      den.policies.collect-backends = lib.mkForce (
        { host, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        [
          (pipe.from "backends" [
            (pipe.collectAll predicate)
            pipe.withProvenance
          ])
        ]
      );
    };
in
{
  flake.tests.docs-fleet = {
    test-siblings = {
      expr = report [ ];
      expected = "iceberg 10.0.0.2:80\nigloo 10.0.0.1:8080";
    };
    test-across-systems = {
      expr = report [ (collectAll ({ host, ... }: true)) ];
      expected = "floe 10.0.0.3:8080\niceberg 10.0.0.2:80\nigloo 10.0.0.1:8080";
    };
    test-filter-keeps-local-entry = {
      expr = report [ (collectAll ({ host, ... }: host.system == "aarch64-linux")) ];
      expected = "floe 10.0.0.3:8080\nigloo 10.0.0.1:8080";
    };
  };
}
