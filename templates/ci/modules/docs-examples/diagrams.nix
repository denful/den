# Backs docs/src/content/docs/fleets-and-diagrams/diagrams.mdx. Evaluates the printed
# capture module and all five den.lib.capture.* functions on den's real defaults
# (plain evalModules, no denTest, no den-diagram input required).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs.inputs = { inherit (inputs) den nixpkgs home-manager; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  # Verbatim printed runnable module from "Capturing traces in Den".
  printedCaptureModule =
    { den, ... }:
    let
      inherit (den.lib.policy) pipe;
      host = den.hosts.x86_64-linux.igloo;
      hostRoot = den.lib.resolveEntity "host" { inherit host; };
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.default.includes = [ den.batteries.define-user ];

      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.quirks.demo-q.description = "Demo quirk for fleet capture";

      den.aspects.base.nixos.environment.etc."base.txt".text = "base";
      den.aspects.igloo = {
        includes = [ den.aspects.base ];
        demo-q = "from-igloo";
        nixos =
          { demo-q, ... }:
          {
            environment.etc."q.txt".text = builtins.concatStringsSep "," demo-q;
          };
      };
      den.aspects.tux.homeManager.programs.vim.enable = true;

      den.policies.collect-q =
        { host, ... }:
        [
          (pipe.from "demo-q" [ (pipe.collect ({ host, ... }: true)) ])
        ];
      den.schema.host.includes = [ den.policies.collect-q ];

      flake.captureSummary =
        let
          fleet = den.lib.capture.captureFleet { };
          hostCap = den.lib.capture.captureWithPathsWith {
            classes = [ "nixos" ];
            root = hostRoot;
            ctx = { inherit host; };
          };
        in
        {
          hostHasBase = hostCap.pathsByClass.nixos ? base;
          hostHasMissing = hostCap.pathsByClass.nixos ? missing;
          fleetHasEntries = builtins.length fleet.entries > 0;
          fleetHasPipeProducers = builtins.length fleet.pipeProducers > 0;
          fleetHasPipeConsumers = builtins.length fleet.pipeConsumers > 0;
        };
    };

  cfg = evaluate [ printedCaptureModule ];
  inherit (cfg) den;
  host = den.hosts.x86_64-linux.igloo;
  user = host.users.tux;
  hostRoot = den.lib.resolveEntity "host" { inherit host; };
  userRoot = den.lib.resolveEntity "user" { inherit host user; };
in
{
  flake.tests.docs-diagrams = {
    test-printed-capture-module = {
      expr = cfg.flake.captureSummary;
      expected = {
        hostHasBase = true;
        hostHasMissing = false;
        fleetHasEntries = true;
        fleetHasPipeProducers = true;
        fleetHasPipeConsumers = true;
      };
    };

    test-capture-and-capture-all = {
      expr =
        let
          nixosEntries = den.lib.capture.capture "nixos" hostRoot;
          hmEntries = den.lib.capture.capture "homeManager" hostRoot;
          allEntries = den.lib.capture.captureAll [
            "nixos"
            "homeManager"
          ] hostRoot;
        in
        {
          exportedNames = builtins.attrNames den.lib.capture;
          nonEmpty = builtins.length nixosEntries > 0;
          concatMatches =
            builtins.length allEntries == builtins.length nixosEntries + builtins.length hmEntries;
        };
      expected = {
        exportedNames = [
          "capture"
          "captureAll"
          "captureFleet"
          "captureWithPaths"
          "captureWithPathsWith"
        ];
        nonEmpty = true;
        concatMatches = true;
      };
    };

    test-capture-with-paths-and-ctx = {
      expr =
        let
          basic = den.lib.capture.captureWithPaths [ "nixos" ] hostRoot;
          withoutCtx = den.lib.capture.captureWithPaths [ "homeManager" ] userRoot;
          withCtx = den.lib.capture.captureWithPathsWith {
            classes = [ "homeManager" ];
            root = userRoot;
            ctx = { inherit host user; };
          };
          userInstances =
            entries:
            lib.sort builtins.lessThan (
              lib.unique (builtins.filter (x: x != null) (map (e: e.entityInstance or null) entries))
            );
        in
        {
          basicKeys = builtins.attrNames basic;
          basicHasBase = basic.pathsByClass.nixos ? base;
          basicHasMissing = basic.pathsByClass.nixos ? missing;
          withCtxKeys = builtins.attrNames withCtx;
          withCtxHasTux = withCtx.pathsByClass.homeManager ? tux;
          withoutCtxInstances = userInstances withoutCtx.entries;
          withCtxInstances = userInstances withCtx.entries;
        };
      expected = {
        basicKeys = [
          "ctxTrace"
          "entries"
          "pathsByClass"
        ];
        basicHasBase = true;
        basicHasMissing = false;
        withCtxKeys = [
          "ctxTrace"
          "entries"
          "pathsByClass"
        ];
        withCtxHasTux = true;
        withoutCtxInstances = [ "user:user" ];
        withCtxInstances = [ "user:tux" ];
      };
    };

    test-capture-fleet-shape-and-negative-pipe = {
      expr =
        let
          fleet = den.lib.capture.captureFleet { };
          noCollector = evaluate [
            printedCaptureModule
            { den.schema.host.includes = lib.mkForce [ ]; }
          ];
          fleetNoCollector = noCollector.den.lib.capture.captureFleet { };
        in
        {
          keys = builtins.attrNames fleet;
          scopeKinds = lib.sort builtins.lessThan (lib.unique (builtins.attrValues fleet.scopeEntityKind));
          hasConsumers = builtins.length fleet.pipeConsumers > 0;
          noCollectorConsumers = builtins.length fleetNoCollector.pipeConsumers;
        };
      expected = {
        keys = [
          "ctxTrace"
          "entries"
          "pipeConsumers"
          "pipeProducers"
          "scopeContexts"
          "scopeEntityKind"
          "scopeParent"
          "scopeSourcePolicy"
          "scopedClassImports"
          "scopedPipeEffects"
        ];
        scopeKinds = [
          "flake-system"
          "host"
          "user"
        ];
        hasConsumers = true;
        noCollectorConsumers = 0;
      };
    };
  };
}
