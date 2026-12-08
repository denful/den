{ inputs, lib, ... }:
let
  chooseEditor =
    { den, lib, ... }:
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.iceberg = { };

      den.aspects.editor.nixos.programs.vim.enable = true;
      den.aspects.choose-editor =
        { host, ... }:
        {
          includes = lib.optional (host.name == "igloo") den.aspects.editor;
        };
      den.schema.host.includes = [ den.aspects.choose-editor ];
    };
in
{
  flake.tests.docs-coming-from.test-choose-aspect-with-host-context = {
    expr =
      let
        cfg =
          (lib.evalModules {
            specialArgs.inputs = { inherit (inputs) den nixpkgs; };
            modules = [
              inputs.den.flakeModule
              chooseEditor
            ];
          }).config;
      in
      map (name: cfg.flake.nixosConfigurations.${name}.config.programs.vim.enable) [
        "igloo"
        "iceberg"
      ];
    expected = [
      true
      false
    ];
  };
}
