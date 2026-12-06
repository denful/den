# Only a landing root (a host or home the flake instantiates) has a den-owned
# `system` and `class`. Any other record, a user or a host nested under another
# host, may declare its own options with those names, of any type, and reading
# `hasAspect` with it in scope answers exactly as it does without them.
{ denTest, lib, ... }:
let
  b = v: if v then "T" else "f";

  # User schema options named like the landing key's fields.
  userOpts = {
    none = [ ];
    systemAttrs = [
      {
        options.system = lib.mkOption {
          type = lib.types.submodule { options.uid = lib.mkOption { default = 1000; }; };
          default = { };
        };
      }
    ];
    systemStr = [
      {
        options.system = lib.mkOption {
          type = lib.types.str;
          default = "not-a-platform";
        };
      }
    ];
    classAttrs = [
      {
        options.class = lib.mkOption {
          type = lib.types.submodule { options.tier = lib.mkOption { default = "a"; }; };
          default = { };
        };
      }
    ];
  };

  # "<host has mh><host has mu><user has mh><user has mu>"
  answer =
    den: host: user:
    lib.concatMapStrings b [
      (host.hasAspect den.aspects.mh)
      (host.hasAspect den.aspects.mu)
      (user.hasAspect den.aspects.mh)
      (user.hasAspect den.aspects.mu)
    ];

  base =
    opt:
    { den, ... }:
    {
      den.schema.user.imports = userOpts.${opt};
      den.schema.user.classes = [ "homeManager" ];
      den.default.homeManager.home.stateVersion = "25.11";
      den.default.includes = [ den._.define-user ];
      den.aspects.mh.nixos.environment.etc."mark-h".text = "h";
      den.aspects.mu.homeManager.home.file."mark-u".text = "u";
    };

  # A root host igloo and its user `userName`, read from the user's homeManager.
  rootFixture =
    opt: userName:
    { den, ... }:
    {
      imports = [ (base opt) ];
      den.hosts.x86_64-linux.igloo.users.${userName} = { };
      den.aspects = lib.mkMerge [
        { igloo.includes = [ den.aspects.mh ]; }
        {
          ${userName} = {
            includes = [ den.aspects.mu ];
            homeManager =
              { host, user, ... }:
              {
                home.file."r".text = answer den host user;
              };
          };
        }
      ];
    };
  rootRead = userName: igloo: igloo.home-manager.users.${userName}.home.file."r".text;

  # A guest host nested under igloo the way a microvm is: bound as `host` in a
  # child scope and delivered into igloo's config. `guestName` names the host
  # record the guest is; `alsoRoot` instantiates that record standalone too,
  # otherwise the guest is in no landing index entry.
  guestFixture =
    opt: guestName: alsoRoot:
    { den, ... }:
    let
      guest = den.hosts.x86_64-linux.${guestName} // {
        class = "nixos";
        intoAttr = [ ];
      };
      deliver = den.lib.policy.mkPolicy "deliver-guest" (
        { ... }@args:
        lib.optionals (!(args ? user) && !(args ? home)) [
          (den.lib.policy.route {
            fromClass = "nixos";
            intoClass = "nixos";
            collectSubtree = true;
            appendToParent = true;
            reinstantiate = true;
            path = [
              "microvm"
              "vms"
              "guest"
              "config"
            ];
          })
        ]
      );
      # The delivered modules, evaluated below as the guest's own NixOS.
      microvmSlot =
        { lib, ... }:
        {
          options.microvm.vms = lib.mkOption {
            type = lib.types.attrsOf (
              lib.types.submodule {
                options.config = lib.mkOption {
                  type = lib.types.deferredModule;
                  default = { };
                };
              }
            );
            default = { };
          };
        };
    in
    {
      imports = [ (base opt) ];
      den.hosts.x86_64-linux.igloo = { };
      den.hosts.x86_64-linux.${guestName} = {
        users.pingu = { };
        intoAttr = lib.mkIf (!alsoRoot) [ ];
      };
      den.schema.guest = {
        isEntity = true;
        parent = "host";
        includes = [ den.policies.host-to-users ];
      };
      den.policies.resolve-guest =
        { host, ... }:
        lib.optionals (host.name == "igloo") [
          (den.lib.policy.resolve.to.withIncludes "guest" [ deliver ] {
            inherit guest;
            host = guest;
          })
        ];
      den.schema.host.includes = [ den.policies.resolve-guest ];
      den.aspects.igloo.nixos.imports = [ microvmSlot ];
      den.aspects.${guestName}.includes = [ den.aspects.mh ];
      den.aspects.pingu = {
        includes = [ den.aspects.mu ];
        homeManager =
          { host, user, ... }:
          {
            home.file."r".text = answer den host user;
          };
      };
    };
  guestRead =
    inputs: igloo:
    (inputs.nixpkgs.lib.nixosSystem {
      modules = [
        igloo.microvm.vms.guest.config
        { nixpkgs.hostPlatform = "x86_64-linux"; }
      ];
    }).config.home-manager.users.pingu.home.file."r".text;

  # #804's same-named igloo on two systems, each landing its own marker, with tux
  # carrying a `system` submodule.
  perSystem =
    xHas:
    { den, ... }:
    {
      imports = [ (base "systemAttrs") ];
      den.default.includes = [
        {
          nixos =
            { host, ... }:
            {
              environment.etc."r".text =
                "${b (host.hasAspect den.aspects.mx)}${b (host.hasAspect den.aspects.ma)}";
            };
          homeManager =
            { user, ... }:
            {
              home.file."r".text = "${b (user.hasAspect den.aspects.mx)}${b (user.hasAspect den.aspects.ma)}";
            };
        }
      ];
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.aarch64-linux.igloo = {
        intoAttr = [
          "nixosConfigurations"
          "igloo-arm"
        ];
        users.tux = { };
      };
      den.aspects.mx = {
        nixos.environment.etc."mark-x".text = "x";
        homeManager.home.file."mark-x".text = "x";
      };
      den.aspects.ma = {
        nixos.environment.etc."mark-a".text = "a";
        homeManager.home.file."mark-a".text = "a";
      };
      den.schema.host.includes = [
        (
          { host, ... }:
          {
            includes = [ (if (host.system == "x86_64-linux") == xHas then den.aspects.mx else den.aspects.ma) ];
          }
        )
      ];
      den.schema.user.includes = [
        (
          { host, user, ... }:
          {
            includes = [ (if (host.system == "x86_64-linux") == xHas then den.aspects.mx else den.aspects.ma) ];
          }
        )
      ];
    };
  perSystemCell =
    xHas:
    denTest (
      { den, config, ... }:
      let
        row =
          sys: n:
          let
            c = config.flake.nixosConfigurations.${n}.config;
            etc = c.environment.etc;
            hm = c.home-manager.users.tux.home.file;
            h = den.hosts.${sys}.igloo;
            lateTux =
              r:
              b (
                den.lib.__hasLandedAspect {
                  entity = h.users.tux;
                  within.host = h;
                } r
              );
          in
          {
            hostLands = "${b (etc ? "mark-x")}${b (etc ? "mark-a")}";
            hostCtx = lib.concatStringsSep "," (lib.unique (lib.splitString "\n" etc."r".text));
            tuxLands = "${b (hm ? "mark-x")}${b (hm ? "mark-a")}";
            tuxCtx = hm."r".text;
            tuxLate = "${lateTux den.aspects.mx}${lateTux den.aspects.ma}";
          };
        all = v: {
          hostLands = v;
          hostCtx = v;
          tuxLands = v;
          tuxCtx = v;
          tuxLate = v;
        };
      in
      {
        imports = [ (perSystem xHas) ];
        expr = {
          x86 = row "x86_64-linux" "igloo";
          arm = row "aarch64-linux" "igloo-arm";
        };
        expected = {
          x86 = all (if xHas then "Tf" else "fT");
          arm = all (if xHas then "fT" else "Tf");
        };
      }
    );

  rootCell =
    opt: userName:
    denTest (
      { igloo, ... }:
      {
        imports = [ (rootFixture opt userName) ];
        expr = rootRead userName igloo;
        expected = rootControl;
      }
    );
  namedAsHostCell =
    opt:
    denTest (
      { den, igloo, ... }:
      let
        h = den.hosts.x86_64-linux.igloo;
      in
      {
        imports = [ (rootFixture opt "igloo") ];
        expr = {
          distinct = h.id_hash != h.users.igloo.id_hash;
          read = rootRead "igloo" igloo;
        };
        expected = {
          distinct = true;
          read = rootControl;
        };
      }
    );
  guestCell =
    opt: guestName: alsoRoot: expected:
    denTest (
      { inputs, igloo, ... }:
      {
        imports = [ (guestFixture opt guestName alsoRoot) ];
        expr = guestRead inputs igloo;
        inherit expected;
      }
    );

  # The answers with no user option at all.
  rootControl = "TffT";
  # A host only nested: neither it nor its user is in the landing index. This pins
  # the current fallback answer, which misses mh though it lands, not the right one.
  guestControl = "fTfT";
  # A nested host that is also a root (same id_hash): it reads that root's entry.
  guestRootIdControl = "TffT";
in
{
  flake.tests.landing-key-non-root = {
    test-root-control = rootCell "none" "tux";
    test-root-user-system-attrs = rootCell "systemAttrs" "tux";
    test-root-user-system-str = rootCell "systemStr" "tux";
    test-root-user-class-attrs = rootCell "classAttrs" "tux";

    # A user named like its host is still not the host: id_hash carries the kind.
    test-user-named-as-host-control = namedAsHostCell "none";
    test-user-named-as-host-system-attrs = namedAsHostCell "systemAttrs";

    test-per-system-user-system-attrs-x = perSystemCell true;
    test-per-system-user-system-attrs-a = perSystemCell false;

    test-guest-control = guestCell "none" "guesty" false guestControl;
    test-guest-user-system-attrs = guestCell "systemAttrs" "guesty" false guestControl;
    test-guest-user-class-attrs = guestCell "classAttrs" "guesty" false guestControl;

    test-guest-root-id-control = guestCell "none" "solo" true guestRootIdControl;
    test-guest-root-id-user-system-attrs = guestCell "systemAttrs" "solo" true guestRootIdControl;
  };
}
