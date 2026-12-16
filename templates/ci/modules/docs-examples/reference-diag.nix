# Backs docs/src/content/docs/reference/diag.mdx (Den's den.lib.capture API on
# real defaults; den-diagram entries are verified against real den-diagram in
# the review/author probe since CI has no den-diagram input).
{ inputs, lib, ... }:
let
  evaluate =
    modules:
    (lib.evalModules {
      specialArgs.inputs = { inherit (inputs) den nixpkgs home-manager; };
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;

  cfg = evaluate [
    (
      { den, ... }:
      let
        inherit (den.lib.policy) pipe;
      in
      {
        den.default.nixos.system.stateVersion = "25.11";
        den.default.homeManager.home.stateVersion = "25.11";
        den.schema.user.classes = [ "homeManager" ];
        den.default.includes = [ den.batteries.define-user ];

        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.attributes.demo-q.description = "Demo attribute";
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
      }
    )
  ];

  inherit (cfg) den;
  host = den.hosts.x86_64-linux.igloo;
  user = host.users.tux;
  hostRoot = den.lib.resolveEntity "host" { inherit host; };
  userRoot = den.lib.resolveEntity "user" { inherit host user; };
in
{
  flake.tests.docs-reference-diag = {
    test-capture-exports = {
      expr = builtins.attrNames den.lib.capture;
      expected = [
        "capture"
        "captureAll"
        "captureFleet"
        "captureWithPaths"
        "captureWithPathsWith"
      ];
    };

    test-capture-and-capture-all = {
      expr =
        let
          n = den.lib.capture.capture "nixos" hostRoot;
          h = den.lib.capture.capture "homeManager" hostRoot;
          both = den.lib.capture.captureAll [
            "nixos"
            "homeManager"
          ] hostRoot;
        in
        {
          nixosNonEmpty = builtins.length n > 0;
          sumMatches = builtins.length both == builtins.length n + builtins.length h;
        };
      expected = {
        nixosNonEmpty = true;
        sumMatches = true;
      };
    };

    test-capture-with-paths-and-with = {
      expr =
        let
          basic = den.lib.capture.captureWithPaths [ "nixos" ] hostRoot;
          withCtx = den.lib.capture.captureWithPathsWith {
            classes = [ "homeManager" ];
            root = userRoot;
            ctx = { inherit host user; };
          };
        in
        {
          basicKeys = builtins.attrNames basic;
          basicHasBase = basic.pathsByClass.nixos ? base;
          basicHasMissing = basic.pathsByClass.nixos ? missing;
          withCtxKeys = builtins.attrNames withCtx;
          withCtxHasTux = withCtx.pathsByClass.homeManager ? tux;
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
      };
    };

    test-capture-fleet-return-shape = {
      expr =
        let
          fleet = den.lib.capture.captureFleet { };
        in
        {
          keys = builtins.attrNames fleet;
          hasEntries = builtins.length fleet.entries > 0;
          hasProducers = builtins.length fleet.pipeProducers > 0;
          hasConsumers = builtins.length fleet.pipeConsumers > 0;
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
        hasEntries = true;
        hasProducers = true;
        hasConsumers = true;
      };
    };
  };
}
