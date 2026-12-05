{ den, lib, ... }:
let
  inherit (den.lib) policy;

  description = ''
    Specialisations as den entities, for NixOS hosts and for home-manager
    users and homes. Each entry of a `specialisations` attrset is resolved in
    its own scope below its parent; the content of the aspects it includes
    (and of everything they include) lands in the parent's
    `specialisation.<name>.configuration`, never in the base configuration.

    ## Usage

      # NixOS specialisations of hosts, and home-manager ones of their users
      den.schema.host.includes = [ den.batteries.specialisations ];
      # home-manager specialisations of standalone homes
      den.schema.home.includes = [ den.batteries.specialisations ];

      den.hosts.x86_64-linux.igloo.specialisations.gaming.includes = [ den.aspects.steam ];
      den.hosts.x86_64-linux.igloo.users.tux.specialisations.dark.includes = [ den.aspects.dark ];
      den.homes.x86_64-linux.tux.specialisations.dark.includes = [ den.aspects.dark ];

    Put specialisation-only content in its own named aspect (a nested one such
    as `den.aspects.steam.gaming-mode` works) and include it in the
    specialisation.

    A host's specialisations hold `nixos` content and are refused on any other
    host class; a user's or home's hold `homeManager` content.
  '';

  # Verbatim, so a function module's `config` is the specialisation's, not the parent's.
  deliver =
    {
      parent,
      class,
      fires,
    }:
    spec:
    policy.mkPolicy "specialisations/deliver/${spec.name}" (
      args:
      lib.optional (fires args) (
        policy.route {
          fromClass = class;
          intoClass = class;
          reinstantiate = true;
          path = [
            "specialisation"
            spec.name
            "configuration"
          ];
          receiver = parent;
        }
      )
    );

  resolveEach =
    target: specs:
    lib.mapAttrsToList (
      _: spec:
      policy.resolve.to.withIncludes "specialisation" [ (deliver target spec) ] {
        specialisation = spec;
      }
    ) specs;

  # A non-inheriting child is a fresh system, so it gets hostPlatform and stateVersion back.
  hostSide = host: spec: {
    name = "specialisations-${spec.name}";
    ${host.class} =
      { config, ... }:
      {
        specialisation.${spec.name} = {
          inherit (spec) inheritParentConfig;
        }
        // lib.optionalAttrs (!spec.inheritParentConfig) {
          configuration = {
            nixpkgs.hostPlatform = lib.mkDefault host.system;
            system.stateVersion = lib.mkDefault config.system.stateVersion;
          };
        };
      };
  };

  hostSpecs =
    host: args:
    if args ? specialisation || args ? user || args ? home then { } else host.specialisations or { };

  hostPolicy =
    { host, ... }@args:
    let
      specs = hostSpecs host args;
    in
    if specs != { } && host.class != "nixos" then
      throw "den: host `${host.name}` declares specialisations (${lib.concatStringsSep ", " (builtins.attrNames specs)}), but NixOS specialisations need a nixos host and its class is `${host.class}`"
    else
      resolveEach {
        parent = host;
        class = host.class;
        fires = a: !(a ? user || a ? home);
      } specs;

  # Kept out of hostPolicy: includes emitted beside a resolve land in the new scope.
  hostSettingsPolicy =
    { host, ... }@args:
    map (spec: policy.include (hostSide host spec)) (
      lib.attrValues (lib.optionalAttrs (host.class == "nixos") (hostSpecs host args))
    );

  homeManagerSpecs =
    entity: args:
    let
      specs = if args ? specialisation then { } else entity.specialisations or { };
    in
    if
      specs != { }
      && !(builtins.elem "homeManager" (entity.classes or (lib.optional (entity ? class) entity.class)))
    then
      throw "den: `${entity.name}` declares specialisations (${lib.concatStringsSep ", " (builtins.attrNames specs)}), but home specialisations need the homeManager class"
    else
      specs;

  userPolicy =
    { user, ... }@args:
    lib.optionals (!(args ? home)) (
      resolveEach {
        parent = user;
        class = "homeManager";
        fires = a: !(a ? home);
      } (homeManagerSpecs user args)
    );

  homePolicy =
    { home, ... }@args:
    resolveEach {
      parent = home;
      class = "homeManager";
      fires = _: true;
    } (homeManagerSpecs home args);

  specialisationKind = {
    inherits = [ den.schema.conf ];
    isEntity = true;
    parent = "host";
    options.class = lib.mkOption {
      description = "The class this specialisation holds: its parent's configuration class.";
      type = lib.types.str;
      default = "nixos";
    };
    options.inheritParentConfig = lib.mkOption {
      description = "Passed to NixOS `specialisation.<name>.inheritParentConfig` (host specialisations only).";
      type = lib.types.bool;
      default = true;
    };
  };

  specialisationsOption = class: {
    options.specialisations = lib.mkOption {
      description = "Specialisations of this entity; read by `den.batteries.specialisations`.";
      type = lib.types.attrsOf (
        den.lib.schema.mkInstanceType {
          strict = false;
          extraModules = [ { class = lib.mkDefault class; } ];
        } den.schema.specialisation
      );
      default = { };
    };
  };
in
{
  den.schema.specialisation = specialisationKind;

  den.schema.host.imports = [ (specialisationsOption "nixos") ];
  den.schema.user.imports = [ (specialisationsOption "homeManager") ];
  den.schema.home.imports = [ (specialisationsOption "homeManager") ];

  den.batteries.specialisations = {
    name = "specialisations";
    inherit description;
    includes = [
      (policy.mkPolicy "specialisations-host" hostPolicy)
      (policy.mkPolicy "specialisations-host-settings" hostSettingsPolicy)
      (policy.mkPolicy "specialisations-user" userPolicy)
      (policy.mkPolicy "specialisations-home" homePolicy)
    ];
  };
}
