{ inputs, lib, ... }:
let
  runtimeInputs = { inherit (inputs) den nixpkgs home-manager; };
  evaluate =
    deps: modules:
    (lib.evalModules {
      specialArgs.inputs = deps;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  editor =
    { den, lib, ... }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.homeManager.home.stateVersion = "25.11";
      den.homes.x86_64-linux.tux = { };

      den.quirks.editor-extensions.description = "Language extension packages";
      den.quirks.editor-settings.description = "Editor settings by feature";

      den.aspects.lang-go = {
        homeManager =
          { pkgs, ... }:
          {
            programs.go.enable = true;
            home.packages = [ pkgs.gopls ];
          };
        editor-extensions = { pkgs, ... }: [ pkgs.vscode-extensions.golang.go ];
        editor-settings = {
          "go.useLanguageServer" = true;
        };
      };

      den.aspects.lang-nix = {
        homeManager =
          { pkgs, ... }:
          {
            home.packages = [
              pkgs.nixd
              pkgs.nixfmt
            ];
          };
        editor-extensions = { pkgs, ... }: [ pkgs.vscode-extensions.jnoortheen.nix-ide ];
        editor-settings = {
          "nix.enableLanguageServer" = true;
        };
      };

      den.aspects.editor-core.editor-settings = {
        "editor.rulers" = [
          80
          120
        ];
      };
      den.aspects.codium.homeManager =
        { editor-settings, editor-extensions, ... }:
        {
          programs.vscodium = {
            enable = true;
            profiles.default = {
              userSettings = lib.mkMerge editor-settings;
              extensions = lib.unique editor-extensions;
            };
          };
        };

      den.aspects.tux.includes = [
        den.aspects.lang-go
        den.aspects.lang-nix
        den.aspects.editor-core
        den.aspects.codium
      ];
    };
  persistence =
    {
      den,
      inputs,
      lib,
      ...
    }:
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux.classes = [ "homeManager" ];

      den.quirks.persist.description = "System paths to keep";
      den.quirks.persistHome.description = "User paths to keep";

      den.aspects.docker = {
        nixos.virtualisation.docker.enable = true;
        persist.directories = [ "/var/lib/docker" ];
      };
      den.aspects.ssh = {
        nixos.services.openssh.enable = true;
        persist = {
          directories = [ "/etc/ssh" ];
          files = [ "/etc/machine-id" ];
        };
      };
      den.aspects.editor.persistHome.directories = [
        ".config/VSCodium"
        ".vscode-oss"
      ];

      den.aspects.system-persistence.persist.directories = [ "/var/lib/nixos" ];
      den.aspects.system-persistence.nixos =
        { persist, ... }:
        {
          imports = [ inputs.impermanence.nixosModules.impermanence ];
          environment.persistence."/persist" = {
            directories = lib.unique (lib.concatMap (entry: entry.directories or [ ]) persist);
            files = lib.unique (lib.concatMap (entry: entry.files or [ ]) persist);
          };
        };
      den.aspects.home-persistence.homeManager =
        { persistHome, ... }:
        {
          home.persistence."/persist".directories = lib.unique (
            lib.concatMap (entry: entry.directories or [ ]) persistHome
          );
        };

      den.aspects.igloo.includes = [
        den.aspects.docker
        den.aspects.ssh
        den.aspects.system-persistence
      ];
      den.aspects.tux.includes = [
        den.aspects.editor
        den.aspects.home-persistence
      ];
    };
  overlays =
    { den, lib, ... }:
    let
      overlay = _final: prev: {
        recipe-demo = prev.writeText "recipe-demo" "from the contributor";
      };
    in
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.schema.host.options.shareHomePkgs = lib.mkEnableOption "share the host package set";
      den.hosts.x86_64-linux.igloo = {
        shareHomePkgs = true;
        users.tux = { };
      };
      den.hosts.x86_64-linux.iceberg.users.tux = { };

      den.quirks.nixpkgs-overlays.description = "Overlays requested by included features";
      den.aspects.tux.nixpkgs-overlays = _: [ overlay ];
      den.policies.expose-overlays =
        { host, user, ... }:
        lib.optionals host.shareHomePkgs [
          (den.lib.policy.pipe.from "nixpkgs-overlays" [ den.lib.policy.pipe.expose ])
        ];

      den.aspects.host-overlays.nixos =
        {
          host,
          pkgs,
          nixpkgs-overlays,
          ...
        }:
        {
          home-manager.useGlobalPkgs = host.shareHomePkgs;
          nixpkgs.overlays = nixpkgs-overlays;
          environment.etc.overlay-check.text = if pkgs ? recipe-demo then "present" else "absent";
        };
      den.aspects.home-overlays.homeManager =
        {
          host,
          pkgs,
          nixpkgs-overlays,
          ...
        }:
        {
          nixpkgs.overlays = lib.mkIf (!host.shareHomePkgs) nixpkgs-overlays;
          home.sessionVariables.OVERLAY_PACKAGE = pkgs.recipe-demo.name;
        };

      den.schema.host.includes = [ den.aspects.host-overlays ];
      den.schema.user.includes = [
        den.aspects.home-overlays
        den.policies.expose-overlays
      ];
    };
  # Model the path-list options in CI; use upstream impermanence for its assertions and warnings.
  persistenceInput.nixosModules.impermanence =
    { lib, ... }:
    let
      pathLists = lib.types.attrsOf (
        lib.types.submodule {
          options.directories = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          options.files = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
        }
      );
    in
    {
      options.environment.persistence = lib.mkOption { type = pathLists; };
      config.home-manager.sharedModules = [
        { options.home.persistence = lib.mkOption { type = pathLists; }; }
      ];
    };
  editorResults =
    additional:
    let
      cfg = (evaluate runtimeInputs ([ editor ] ++ additional)).flake.homeConfigurations.tux.config;
      profile = cfg.programs.vscodium.profiles.default;
    in
    {
      inherit (profile) userSettings;
      extensions = lib.sort builtins.lessThan (
        map (extension: extension.vscodeExtUniqueId) profile.extensions
      );
      go = cfg.programs.go.enable;
      tools = lib.sort builtins.lessThan (
        builtins.filter (
          name:
          builtins.elem name [
            "gopls"
            "nixd"
            "nixfmt"
          ]
        ) (map lib.getName cfg.home.packages)
      );
    };
  os = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  persistenceResults =
    additional:
    let
      cfg = os (evaluate (runtimeInputs // { impermanence = persistenceInput; }) (
        [ persistence ] ++ additional
      )) "igloo";
      inherit (cfg.environment.persistence."/persist") directories files;
    in
    {
      system = lib.sort builtins.lessThan directories;
      inherit files;
      home =
        lib.sort builtins.lessThan
          cfg.home-manager.users.tux.home.persistence."/persist".directories;
    };
  # "Per-user paths in a host option": Preservation's option is stubbed here
  # with only the shape the host writes.
  preservationStub =
    { lib, ... }:
    {
      options.preservation.preserveAt = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.users = lib.mkOption {
              type = lib.types.attrsOf (
                lib.types.submodule {
                  options.directories = lib.mkOption {
                    type = lib.types.listOf lib.types.str;
                    default = [ ];
                  };
                }
              );
              default = { };
            };
          }
        );
        default = { };
      };
    };
  perUserPaths =
    {
      share ? true,
    }:
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos = {
        system.stateVersion = "25.11";
        imports = [ preservationStub ];
      };
      den.hosts.x86_64-linux.igloo.users = {
        alice = { };
        bob = { };
      };
      den.quirks.preserveHome.description = "Home paths each user keeps";
      den.aspects.alice.preserveHome = [ ".ssh" ];
      den.policies.share-preserve-home =
        { user, ... }:
        [
          (pipe.from "preserveHome" [
            pipe.withProvenance
            pipe.expose
          ])
        ];
      den.schema.user.includes = lib.optional share den.policies.share-preserve-home;
      den.policies.read-preserve-home =
        { host, ... }:
        [
          (pipe.from "preserveHome" [ pipe.withProvenance ])
        ];
      den.aspects.igloo.includes = [ den.policies.read-preserve-home ];
      den.aspects.igloo.nixos =
        { preserveHome, ... }:
        {
          preservation.preserveAt."/persist".users = lib.mapAttrs (_: entries: {
            directories = map (entry: entry.value) entries;
          }) (lib.groupBy (entry: entry.source.user.name) preserveHome);
        };
    };
  preservedUsers =
    modules:
    lib.mapAttrs (_: u: u.directories)
      (evaluate runtimeInputs modules)
      .flake.nixosConfigurations.igloo.config.preservation.preserveAt."/persist".users;
in
{
  flake.tests.docs-quirk-recipes = {
    # Pending den-42's pipe fix (withProvenance through expose): alice's path
    # lands under her name only.
    test-per-user-paths-by-provenance = {
      expr = preservedUsers [ (perUserPaths { }) ];
      expected = {
        alice = [ ".ssh" ];
      };
    };
    # Without the sharing policy, the host's pool is empty.
    test-per-user-paths-stay-with-user = {
      expr = preservedUsers [ (perUserPaths { share = false; }) ];
      expected = { };
    };
    test-editor-consumes-language-contributions = {
      expr = editorResults [ ];
      expected = {
        userSettings = {
          "editor.rulers" = [
            80
            120
          ];
          "go.useLanguageServer" = true;
          "nix.enableLanguageServer" = true;
        };
        extensions = [
          "golang.Go"
          "jnoortheen.nix-ide"
        ];
        go = true;
        tools = [
          "gopls"
          "nixd"
          "nixfmt"
        ];
      };
    };
    test-editor-without-go = {
      expr = editorResults [
        (
          { den, ... }:
          {
            den.aspects.tux.includes = lib.mkForce [
              den.aspects.lang-nix
              den.aspects.editor-core
              den.aspects.codium
            ];
          }
        )
      ];
      expected = {
        userSettings = {
          "editor.rulers" = [
            80
            120
          ];
          "nix.enableLanguageServer" = true;
        };
        extensions = [ "jnoortheen.nix-ide" ];
        go = false;
        tools = [
          "nixd"
          "nixfmt"
        ];
      };
    };
    test-persistence-per-scope = {
      expr = persistenceResults [ ];
      expected = {
        system = [
          "/etc/ssh"
          "/var/lib/docker"
          "/var/lib/nixos"
        ];
        files = [ "/etc/machine-id" ];
        home = [
          ".config/VSCodium"
          ".vscode-oss"
        ];
      };
    };
    test-persistence-without-docker = {
      expr = persistenceResults [
        (
          { den, ... }:
          {
            den.aspects.igloo.includes = lib.mkForce [
              den.aspects.ssh
              den.aspects.system-persistence
            ];
          }
        )
      ];
      expected = {
        system = [
          "/etc/ssh"
          "/var/lib/nixos"
        ];
        files = [ "/etc/machine-id" ];
        home = [
          ".config/VSCodium"
          ".vscode-oss"
        ];
      };
    };
    test-overlays-at-package-set-owner = {
      expr =
        let
          cfg = evaluate runtimeInputs [ overlays ];
        in
        map
          (
            name:
            let
              host = os cfg name;
            in
            {
              system = host.environment.etc.overlay-check.text;
              inherit (host.home-manager.users.tux.home.sessionVariables) OVERLAY_PACKAGE;
            }
          )
          [
            "igloo"
            "iceberg"
          ];
      expected = [
        {
          system = "present";
          OVERLAY_PACKAGE = "recipe-demo";
        }
        {
          system = "absent";
          OVERLAY_PACKAGE = "recipe-demo";
        }
      ];
    };
  };
}
