{ inputs, lib, ... }:
let
  example =
    {
      den,
      inputs,
      __findFile,
      ...
    }:
    {
      imports = [ (inputs.den.namespace "tools" false) ];
      _module.args.__findFile = den.lib.__findFile;

      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.hostName = "lab-igloo";

      den.aspects.base.nixos.environment.etc."base.txt".text = "base";
      den.aspects.profile.editor.nixos.environment.etc."profile.txt".text = "profile editor";
      tools.editor.nixos.environment.etc."tools.txt".text = "namespace editor";

      den.aspects.igloo.includes = [
        <base>
        <profile/editor>
        <tools/editor>
        <den/hostname>
      ];
    };
  inspect =
    modules:
    let
      host =
        (lib.evalModules {
          specialArgs.inputs = { inherit (inputs) den nixpkgs; };
          modules = [
            inputs.den.flakeModule
            example
          ]
          ++ modules;
        }).config.flake.nixosConfigurations.igloo.config;
      inherit (host.environment) etc;
    in
    {
      inherit (host.networking) hostName;
      base = etc."base.txt".text or null;
      profile = etc."profile.txt".text or null;
      tools = etc."tools.txt".text or null;
    };
  selected = {
    hostName = "lab-igloo";
    base = "base";
    profile = "profile editor";
    tools = "namespace editor";
  };
in
{
  flake.tests.docs-angle-brackets = {
    test-lookup = {
      expr = inspect [ ];
      expected = selected;
    };
    test-aspect-precedes-namespace = {
      expr = inspect [
        {
          den.aspects.tools.editor.nixos.environment.etc."tools.txt".text = "top-level aspect editor";
        }
      ];
      expected = selected // {
        tools = "top-level aspect editor";
      };
    };
    test-declarations-alone-do-not-apply = {
      expr = inspect [ { den.aspects.igloo.includes = lib.mkForce [ ]; } ];
      expected = {
        hostName = "nixos";
        base = null;
        profile = null;
        tools = null;
      };
    };
    test-missing-namespace-aspect = {
      expr =
        (inspect [
          (
            { __findFile, ... }:
            {
              den.aspects.igloo.includes = lib.mkForce [ <tools/missing> ];
            }
          )
        ]).tools;
      expectedError = {
        type = "ThrownError";
        msg = "Namespace 'tools' has no aspect 'missing'";
      };
    };
    test-missing-child = {
      expr =
        (inspect [
          (
            { __findFile, ... }:
            {
              den.aspects.igloo.includes = lib.mkForce [ <profile/missing> ];
            }
          )
        ]).profile;
      expectedError = {
        type = "ThrownError";
        msg = "Aspect 'profile' has no key 'missing'";
      };
    };
  };
}
