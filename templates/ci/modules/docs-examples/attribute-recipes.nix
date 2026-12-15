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

      den.attributes.editor-extensions.description = "Language extension packages";
      den.attributes.editor-settings.description = "Editor settings by feature";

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

      den.attributes.persist.description = "System paths to keep";
      den.attributes.persistHome.description = "User paths to keep";

      den.aspects.docker = {
        nixos.virtualisation.docker.enable = true;
        persist = {
          directories = [ "/var/lib/docker" ];
        };
      };
      den.aspects.ssh = {
        nixos.services.openssh.enable = true;
        persist = {
          directories = [ "/etc/ssh" ];
          files = [ "/etc/machine-id" ];
        };
      };
      den.aspects.editor.persistHome = {
        directories = [
          ".config/VSCodium"
          ".vscode-oss"
        ];
      };

      den.aspects.system-persistence.persist = {
        directories = [ "/var/lib/nixos" ];
      };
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

      den.attributes.nixpkgs-overlays.description = "Overlays requested by included features";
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
  # "Per-user paths in a host option", on the real Preservation module, pinned
  # by rev and evaluated only (nothing boots). Den user tux logs in as alice
  # (userName), so a key taken from Den's `name` would land on a missing
  # account. pingu contributes nothing.
  preservationSrc = builtins.fetchTree {
    type = "github";
    owner = "nix-community";
    repo = "preservation";
    rev = "00be7f7dd1a11ae0605386f2272288de7cf33abe";
    narHash = "sha256-s/A2rSO2Ndf8Y5yiouesnI/3Zkn9pmVGF2NxFxOUvx8=";
  };
  perUserPaths =
    {
      # "battery": den.batteries.user-attributes on the host (the recipe's form).
      # "policy": the hand-written expose policy that replaces it.
      # "provenance": the policy, with the host grouping by source instead.
      # "none": no sharing at all.
      form ? "policy",
      withLogin ? true,
    }:
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos = {
        system.stateVersion = "25.11";
        imports = [ "${preservationSrc}/module.nix" ];
      };
      den.hosts.x86_64-linux.igloo.users = {
        tux.userName = "alice";
        pingu = { };
      };
      den.attributes.preserveHome = {
        description = "Home paths a user keeps";
        type = lib.types.submodule {
          options.login = lib.mkOption { type = lib.types.str; };
          options.directories = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
          options.files = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
          };
        };
      };
      den.aspects.tux.preserveHome =
        { user, ... }:
        lib.optionalAttrs withLogin { login = user.userName; }
        // {
          directories = [ ".ssh" ];
          files = [ ".bash_history" ];
        };
      den.policies.share-preserve-home =
        { user, ... }:
        [
          (pipe.from "preserveHome" [ pipe.expose ])
        ];
      den.schema.user.includes = lib.optional (
        form == "policy" || form == "provenance"
      ) den.policies.share-preserve-home;
      den.policies.read-preserve-home =
        { host, ... }:
        [
          (pipe.from "preserveHome" [ pipe.withProvenance ])
        ];
      den.aspects.igloo.includes =
        lib.optional (form == "battery") (
          den.batteries.user-attributes { attributes = [ "preserveHome" ]; }
        )
        ++ lib.optional (form == "provenance") den.policies.read-preserve-home;
      den.aspects.igloo.nixos =
        { preserveHome, ... }:
        let
          byLogin =
            if form == "provenance" then
              lib.mapAttrs (_: map (e: e.value)) (lib.groupBy (e: e.source.user.userName) preserveHome)
            else
              lib.groupBy (e: e.login) preserveHome;
        in
        {
          preservation.preserveAt."/persist".users = lib.mapAttrs (_: entries: {
            directories = lib.concatMap (e: e.directories) entries;
            files = lib.concatMap (e: e.files) entries;
          }) byLogin;
        };
    };
  # What Preservation derives for each user: paths made absolute against
  # config.users.users.<login>.home.
  preservedUsers =
    modules:
    let
      config = (evaluate runtimeInputs modules).flake.nixosConfigurations.igloo.config;
    in
    {
      users = lib.mapAttrs (_: u: {
        directories = map (d: d.directory) u.directories;
        files = map (f: f.file) u.files;
      }) config.preservation.preserveAt."/persist".users;
      aliceHome = config.users.users.alice.home or null;
    };
in
{
  flake.tests.docs-attribute-recipes = {
    # Runs on main: the user tags each entry with its login (user.userName),
    # and the host groups by it. Only alice gets an entry, and Preservation
    # resolves her paths against alice's home.
    # The hand-written expose policy: typed preserveHome, login filled in
    # from tux's context, the host grouping by login.
    test-per-user-paths-policy = {
      expr = preservedUsers [ (perUserPaths { }) ];
      expected = {
        aliceHome = "/home/alice";
        users.alice = {
          directories = [ "/home/alice/.ssh" ];
          files = [ "/home/alice/.bash_history" ];
        };
      };
    };
    # The same pool, grouped by provenance instead of login.
    test-per-user-paths-by-provenance = {
      expr = preservedUsers [ (perUserPaths { form = "provenance"; }) ];
      expected = {
        aliceHome = "/home/alice";
        users.alice = {
          directories = [ "/home/alice/.ssh" ];
          files = [ "/home/alice/.bash_history" ];
        };
      };
    };
    # A value without login fails at the user that emitted it.
    test-per-user-paths-missing-login = {
      expr = preservedUsers [ (perUserPaths { withLogin = false; }) ];
      expectedError = {
        type = "ThrownError";
        msg = "den\\.attributes\\.preserveHome\\.\"tux at host=igloo,[^\"]*user=tux\"\\.login.*has no value defined";
      };
    };
    # The recipe's form: den.batteries.user-attributes on the host. Needs a #879
    # that composes with typed quirks (pending a rebase).
    test-per-user-paths-with-user-attributes = {
      expr = preservedUsers [ (perUserPaths { form = "battery"; }) ];
      expected = {
        aliceHome = "/home/alice";
        users.alice = {
          directories = [ "/home/alice/.ssh" ];
          files = [ "/home/alice/.bash_history" ];
        };
      };
    };
    test-per-user-paths-stay-with-user = {
      expr = preservedUsers [ (perUserPaths { form = "none"; }) ];
      expected = {
        aliceHome = "/home/alice";
        users = { };
      };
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
