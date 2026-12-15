{ inputs, lib, ... }:
let
  baseInputs = { inherit (inputs) den nixpkgs; };
  evaluate =
    deps: modules:
    (lib.evalModules {
      specialArgs.inputs = deps;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  local =
    { inputs, tools, ... }:
    {
      imports = [ (inputs.den.namespace "tools" false) ];

      tools.editor.nixos.environment.etc."editor.txt".text = "local editor";

      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.aspects.igloo.includes = [ tools.editor ];
    };
  publish =
    { inputs, tools, ... }:
    {
      imports = [ (inputs.den.namespace "tools" true) ];

      tools.editor.nixos.environment.etc."editor.txt".text = "team editor";
      tools.workstation.includes = [ tools.editor ];
    };
  consume =
    reexport:
    { inputs, tools, ... }:
    {
      imports = [ (inputs.den.namespace "tools" ([ inputs.team-config ] ++ lib.optional reexport true)) ];

      tools.workstation.nixos.environment.etc."site.txt".text = "local setup";

      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo = { };
      den.aspects.igloo.includes = [ tools.workstation ];
    };
  publisher = (evaluate baseInputs [ publish ]).flake;
  host = cfg: cfg.flake.nixosConfigurations.igloo.config;
  selected =
    cfg:
    let
      inherit ((host cfg).environment) etc;
    in
    {
      editor = etc."editor.txt".text or null;
      site = etc."site.txt".text or null;
      exported = cfg.flake.denful ? tools;
    };
in
{
  flake.tests.docs-namespaces = {
    test-local-namespace = {
      expr = selected (evaluate baseInputs [ local ]);
      expected = {
        editor = "local editor";
        site = null;
        exported = false;
      };
    };
    test-local-namespace-needs-an-include = {
      expr = selected (
        evaluate baseInputs [
          local
          { den.aspects.igloo.includes = lib.mkForce [ ]; }
        ]
      );
      expected = {
        editor = null;
        site = null;
        exported = false;
      };
    };
    test-published-namespace = {
      expr = {
        inherit (publisher.denful.tools) classes;
        aspects = builtins.filter (
          key:
          builtins.elem key [
            "editor"
            "workstation"
          ]
        ) (builtins.attrNames publisher.denful.tools);
      };
      expected = {
        classes = { };
        aspects = [
          "editor"
          "workstation"
        ];
      };
    };
    test-import-and-extend = {
      expr = selected (evaluate (baseInputs // { team-config = publisher; }) [ (consume false) ]);
      expected = {
        editor = "team editor";
        site = "local setup";
        exported = false;
      };
    };
    test-reexport-and-import-again = {
      expr =
        let
          exported = evaluate (baseInputs // { team-config = publisher; }) [ (consume true) ];
          downstream = evaluate (baseInputs // { team-config = exported.flake; }) [
            (
              { inputs, tools, ... }:
              {
                imports = [ (inputs.den.namespace "tools" [ inputs.team-config ]) ];
                den.default.nixos.system.stateVersion = "25.11";
                den.hosts.x86_64-linux.igloo = { };
                den.aspects.igloo.includes = [ tools.workstation ];
              }
            )
          ];
        in
        {
          exported = exported.flake.denful ? tools;
          result = selected downstream;
        };
      expected = {
        exported = true;
        result = {
          editor = "team editor";
          site = "local setup";
          exported = false;
        };
      };
    };
  };
}
