{
  inputs,
  config,
  lib,
  den,
  ...
}@top:
let
  inherit (import ./_types.nix { inherit lib den; })
    strOpt
    declKeyModule
    lookupAspect
    lookupAspectBy
    deepMergeAttrs
    mainModuleOption
    rootedModuleOption
    resolveResultOption
    pathSetByScopeOption
    preprocessHosts
    ;

  # Entity instances are gen-schema instances: mkInstanceType injects name,
  # strict/freeform, _module.args.<kind>, and schema-owned id_hash (identity).
  schemaLib = den.lib.schema;
  inherit (import ./host.nix top) userType;
  inherit (import ./user.nix { inherit lib den; }) registryFile stripHosts;

  innerType = lib.types.attrsOf homeSystemType;

  homesOption = lib.mkOption {
    description = "den standalone home-manager configurations";
    default = { };
    type = lib.types.attrsOf (lib.types.submodule { freeformType = deepMergeAttrs; });
    apply =
      raw:
      let
        normalized = preprocessHosts raw;
      in
      innerType.merge
        [ "den" "homes" ]
        [
          {
            file = "<den.homes>";
            value = normalized;
          }
        ];
  };

  homeSystemType = lib.types.submodule (
    { name, ... }:
    {
      freeformType = lib.types.attrsOf (homeType name);
    }
  );

  homeType =
    system:
    schemaLib.mkInstanceType {
      strict = den.schema.home.isStrict;
      extraModules = [
        (declKeyModule system)
        (
          {
            name,
            config,
            options,
            ...
          }:
          let
            parts = builtins.split "@" name;
            nameWithHost = builtins.length parts > 1;
            userName = lib.head parts;
            hostName = if nameWithHost then lib.last parts else null;
            hostByName = if hostName != null then den.hosts.${system}.${hostName} or null else null;
            userByName = if hostByName != null then hostByName.users.${userName} or null else null;

            # A home named `user@host` carries a host identity even when that host
            # isn't declared in `den.hosts`. Synthesize a minimal `{ name = ...; }`
            # so host-keyed provides/policies (which match on `host.name`) resolve
            # for an otherwise-standalone home — without instantiating a real host
            # entity, which would pull in its platform builder (e.g. nix-darwin).
            # A declared host always wins and remains the only thing that wires
            # `osConfig`.
            #
            # The synthetic host stays classless: `host ? class` is what keeps
            # OS-class routing (os-to-host, user-to-host, hostname, unfree, …)
            # inert for a host that was never declared. It does carry `system`,
            # which the home knows for certain and which host-keyed content needs
            # to compute platform-dependent values (e.g. define-user's home dir).
            hostCtx =
              if hostByName != null then
                hostByName
              else if nameWithHost then
                {
                  name = hostName;
                  inherit system;
                }
              else
                null;

            # A standalone home always names its user, whether or not a declared
            # host can resolve one. Binding it from the home is what lets a
            # `{ user, ... }` class module resolve at all: without it
            # wrapFunctionModule takes the missingDenArgNames path and the whole
            # class block is dropped — silently, since the lib.warn it attaches
            # rides on the discarded module and is never forced.
            #
            # A declared host that lists the user still wins, so that user keeps
            # its full host record (classes, aspect, host) unchanged. Otherwise
            # the home's user is a typed user instance of the `den.users`
            # registry's definitions alone: schema fields and defaults as a host
            # user sees them, no host's own values, and the home's class. OS
            # batteries do not act on it because they gate on `host ? class`,
            # which no standalone home satisfies.
            userCtx =
              if userByName != null then
                userByName
              else
                ((lib.types.attrsOf (userType hostCtx)).merge
                  [ "den" "users" ]
                  [
                    {
                      file = registryFile;
                      # mkOptionDefault: present with no registry entry, yet never outranks a whole-entry mkDefault.
                      value.${userName} = lib.mkMerge (
                        [ (lib.mkOptionDefault { }) ] ++ map stripHosts (den.__userRegistry.defs.${userName} or [ ])
                      );
                    }
                  ]
                ).${userName}
                // {
                  classes = [ config.class ];
                  # The home's own lookup: the same candidates, and no host aspect to nest from.
                  inherit (config) aspect;
                };

            homeManagerConfiguration =
              if nameWithHost && hostByName != null then
                { pkgs, modules }:
                inputs.home-manager.lib.homeManagerConfiguration {
                  inherit pkgs modules;
                  extraSpecialArgs.osConfig = lib.attrByPath (
                    [ "flake" ] ++ hostByName.intoAttr ++ [ "config" ]
                  ) null top.config;
                }
              else
                inputs.home-manager.lib.homeManagerConfiguration;
          in
          {
            # `name` is left as mkInstanceType's injected registry key (e.g.
            # "tux@igloo"). gen-schema treats that key as an identity key by
            # construction, so identity needs no shadow field: two `user@host`
            # homes on one system differ in `name`, and the same key on two
            # systems differs in `system`. `__scopeName` therefore needs no
            # override here either — its default IS `config.name`.
            #
            # The bare user name lives on `userName`, and the two are different
            # questions: the registry key identifies the home, `userName` says
            # which user it configures. Aspect lookup below asks the second.
            config._identity.keys = [
              "name"
              "system"
            ];
            config._module.args.host = hostCtx;
            config._module.args.user = userCtx;
            # Declared once, on `den.schema.home` (modules/options.nix); a second
            # declaration stating `description` is refused, as in nixpkgs.
            config.system = lib.mkOptionDefault system;
            options = {

              userName = strOpt "user account name" userName;
              hostName = lib.mkOption {
                type = lib.types.nullOr lib.types.str;
                default = hostName;
                description = "host name (null for unbound standalone homes)";
              };
              user = lib.mkOption {
                default = userCtx;
                defaultText = lib.literalExpression "user";
              };
              # Derived from the home's name, never an input: a definition would
              # replace the bound host wholesale. Refused only when effective, so
              # one under `mkIf false` leaves the binding alone.
              host = lib.mkOption {
                default = hostCtx;
                defaultText = lib.literalExpression "host";
                description = "The host this home binds, derived from its name. Read-only.";
                apply =
                  v:
                  if
                    options.host.highestPrio < (lib.mkOptionDefault null).priority
                    || builtins.length options.host.definitions > 1
                  then
                    throw "den: den.homes.${system}.\"${name}\".host is derived from the home's name and cannot be set. ${
                      if hostByName != null then
                        "Host '${hostName}' is declared: set its options on den.hosts.${system}.${hostName}."
                      else if nameWithHost then
                        "To give host '${hostName}' options, declare it in den.hosts.${system}.${hostName} (with class = \"external\" if it should build no OS configuration, or intoAttr = [ ] to keep an OS class) and set them there."
                      else
                        "A plain home has no host: name the home '${userName}@<host>' and declare that host in den.hosts.${system} (with class = \"external\" if it should build no OS configuration, or intoAttr = [ ] to keep an OS class)."
                    }"
                  else
                    v;
              };
              class = strOpt "home management nix class" "homeManager";
              aspect = lib.mkOption {
                description = "Aspect that configures this home.";
                type = lib.types.raw; # no merging
                defaultText = "den.aspects.<name>";
                # Registry key first, bare user name second. For a home keyed
                # `tux@igloo` the key IS the host-qualified spelling, so these
                # are the same two candidates a host user asks for and a user's
                # aspect resolves identically either way. For a home keyed
                # plainly `tux` the two collapse to one.
                #
                # `userName` must be in the list: reading the key ALONE would
                # miss `den.aspects.tux` and take lookupAspectBy's warn path to
                # an EMPTY aspect — which does not fail, it defers the failure
                # to whatever that aspect was meant to set (measured:
                # home-manager's own `home.username != ""`, five frames away).
                default = lookupAspectBy den [
                  config.name
                  config.userName
                ];
              };
              # `userName`, so this string is unchanged by the `name` promotion:
              # a description is presentation, not identity, and interpolating
              # the registry key here would read "home.tux@igloo@x86_64-linux".
              description = strOpt "home description" "home.${config.userName}@${config.system}";
              pkgs = lib.mkOption {
                description = ''
                  nixpkgs instance used to build the home configuration.
                '';
                example = lib.literalExpression ''inputs.nixpkgs.legacyPackages.''${home.system}'';
                type = lib.types.raw;
                defaultText = lib.literalExpression ''inputs.nixpkgs.legacyPackages.''${home.system}'';
                default = inputs.nixpkgs.legacyPackages.${config.system};
              };
              instantiate = lib.mkOption {
                description = ''
                  Function used to instantiate the home configuration.

                  Depending on class, defaults to:
                  `homeManager`: inputs.home-manager.lib.homeManagerConfiguration

                  Set explicitly if you need:

                  - a custom input name, eg, home-manager-unstable.
                  - adding extraSpecialArgs when absolutely required.
                '';
                example = lib.literalExpression "inputs.home-manager.lib.homeManagerConfiguration";
                type = lib.types.raw;
                defaultText = lib.literalExpression "inputs.home-manager.lib.homeManagerConfiguration";
                default =
                  {
                    homeManager = homeManagerConfiguration;
                  }
                  .${config.class};
              };
              intoAttr = lib.mkOption {
                description = ''
                  Flake attr where to add the named result of this configuration.
                  flake.<intoAttr>.<name>

                  Depending on class, defaults to:
                  `homeManager`: homeConfigurations
                '';
                example = lib.literalExpression ''[  "homeConfigurations" userName ]'';
                type = lib.types.listOf lib.types.str;
                defaultText = lib.literalExpression ''[  "homeConfigurations" userName ]'';
                default =
                  {
                    homeManager = [
                      "homeConfigurations"
                      name
                    ];
                  }
                  .${config.class};
              };
              mainModule = mainModuleOption den config;
              __rootedModule = rootedModuleOption den config;
              __resolveResult = resolveResultOption den config;
              __pathSetByScope = pathSetByScopeOption den "home" config;
            };
          }
        )
      ]
      ++ schemaLib.strictCompatModules den.schema.home.isStrict;
    } den.schema.home;
in
{
  inherit homesOption;
}
