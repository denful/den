# hasAspect answers for every entity kind: an entity the flake instantiates (a
# landing root, of any kind) answers from its own landing, and any other from
# the root above it. A record may declare its own options named `system` or
# `class`, of any type: a user, a host nested under another host, or a root of
# a custom kind. Reading `hasAspect` with it in scope answers exactly as it
# does without them.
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

  # A custom kind `box`, instantiated per system from `den.boxes.<system>`, with
  # a child kind `part` below each box. `opt` picks the box options; `systems`
  # lists the systems that declare a box `bx`. Each system's box lands its own
  # marker (mx or ma).
  boxOpts =
    let
      str =
        default:
        lib.mkOption {
          type = lib.types.str;
          inherit default;
        };
      arch = lib.mkOption {
        type = lib.types.submodule { options.arch = str "x"; };
        default = { };
      };
    in
    {
      none.class = str "boxc";
      systemAttrs = {
        class = str "boxc";
        system = arch;
      };
      systemStr = {
        class = str "boxc";
        system = str "plat-x";
      };
      # den reads `classes` first, so `class` is the kind's own.
      classAttrs = {
        class = lib.mkOption {
          type = lib.types.submodule { options.tier = str "a"; };
          default = { };
        };
        classes = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "boxc" ];
        };
      };
    };
  boxFixture = opt: systems: boxFixtureBuilt systems opt systems;
  # `built` lists the systems whose box is instantiated; the others are only walked.
  boxFixtureBuilt =
    built: opt: systems:
    { den, config, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
      out =
        { lib, ... }:
        {
          options.marks = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
          };
          options.r = lib.mkOption {
            type = lib.types.str;
            default = "";
          };
          # den appends the spec's `system` as `nixpkgs.hostPlatform`.
          options.nixpkgs = lib.mkOption {
            type = lib.types.anything;
            default = { };
          };
        };
      perSystem = {
        x86_64-linux = {
          systemAttrs.system.arch = "x";
          systemStr.system = "plat-x";
        };
        aarch64-linux = {
          systemAttrs.system.arch = "a";
          systemStr.system = "plat-a";
        };
      };
    in
    {
      options.den.boxes = lib.mkOption {
        type = lib.types.attrsOf (lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.box));
        default = { };
      };
      options.den.parts = lib.mkOption {
        type = lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.part);
        default = { };
      };
      config.den = {
        classes.boxc.description = "box";
        schema.box = {
          isEntity = true;
          inherits = [ den.schema.conf ];
          options = boxOpts.${opt};
          includes = [
            den.aspects.mb
            den.aspects.rb
            den.policies.box-to-parts
          ];
        };
        schema.part = {
          isEntity = true;
          parent = "box";
          inherits = [ den.schema.conf ];
          options.class = lib.mkOption {
            type = lib.types.str;
            default = "boxc";
          };
          includes = [ den.aspects.mp ];
        };
        boxes = lib.genAttrs systems (sys: {
          bx = perSystem.${sys}.${opt} or { };
        });
        parts.pt = { };
        policies.system-to-boxes =
          { system, ... }:
          lib.concatMap (
            bx:
            [
              (resolve.to.withIncludes "box" [
                (if system == "x86_64-linux" then den.aspects.mx else den.aspects.ma)
              ] { box = bx; })
            ]
            ++ lib.optional (builtins.elem system built) (
              instantiate (
                bx
                // {
                  class = "boxc";
                  intoAttr = [
                    "boxes"
                    system
                    bx.name
                  ];
                  instantiate = { modules, ... }: (lib.evalModules { modules = modules ++ [ out ]; }).config;
                }
              )
            )
          ) (builtins.attrValues (config.den.boxes.${system} or { }));
        policies.box-to-parts =
          { box, ... }:
          map (part: resolve.to "part" { inherit part; }) (builtins.attrValues config.den.parts);
        schema.flake-system.includes = [ den.policies.system-to-boxes ];
        aspects = {
          mb.boxc.marks.b = "b";
          mp.boxc.marks.p = "p";
          mx.boxc.marks.x = "x";
          ma.boxc.marks.a = "a";
          rb.boxc =
            { box, ... }:
            {
              r = boxAnswer den box;
            };
        };
      };
    };
  # "<has mb><has mp><has mx><has ma>"
  boxAnswer =
    den: e:
    lib.concatMapStrings (a: b (e.hasAspect den.aspects.${a})) [
      "mb"
      "mp"
      "mx"
      "ma"
    ];
  # Per system: what lands in the box, the box's in-context and late answers,
  # and the part's late answer through `within.box`.
  boxRow =
    den: config: sys:
    let
      c = config.flake.boxes.${sys}.bx;
      bx = den.boxes.${sys}.bx;
      late =
        entity: within:
        boxAnswer den {
          hasAspect = den.lib.__hasLandedAspect { inherit entity within; };
        };
    in
    {
      lands = lib.concatMapStrings (m: b (c.marks ? ${m})) [
        "b"
        "p"
        "x"
        "a"
      ];
      inContext = c.r;
      late = late bx { };
      partLate = late den.parts.pt { box = bx; };
    };
  boxCell =
    opt: systems:
    denTest (
      { den, config, ... }:
      {
        imports = [ (boxFixture opt systems) ];
        expr = lib.genAttrs systems (boxRow den config);
        expected = lib.genAttrs systems (sys: boxControl.${sys});
      }
    );
  # Submodule-`system` boxes: `built` are instantiated (and land), `unbuilt` are
  # only declared; every late read is refused, and all share one id_hash.
  boxRefusedCell =
    built: unbuilt:
    denTest (
      { den, config, ... }:
      let
        all = built ++ unbuilt;
        late =
          sys:
          (builtins.tryEval (den.lib.__hasLandedAspect { entity = den.boxes.${sys}.bx; } den.aspects.mb))
          .success;
      in
      {
        imports = [ (boxFixtureBuilt built "systemAttrs" all) ];
        expr = {
          lands = map (sys: (boxRow den config sys).lands) built;
          late = map late all;
          sameId = builtins.length (lib.unique (map (sys: den.boxes.${sys}.bx.id_hash) all));
        };
        expected = {
          lands = map (sys: boxControl.${sys}.lands) built;
          late = map (_: false) all;
          sameId = 1;
        };
      }
    );
  # Every box reader equals what lands; the part answers about its own mp.
  boxControl =
    let
      row = lands: {
        inherit lands;
        inContext = lands;
        late = lands;
        partLate = "fTff";
      };
    in
    {
      x86_64-linux = row "TfTf";
      aarch64-linux = row "TffT";
    };

  # One host record instantiated twice on one system: its own nixos build and a
  # `probe` spec built from it, declared in either order.
  twoClassFixture =
    probeFirst:
    { den, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
      h = den.hosts.x86_64-linux.igloo;
      own = instantiate h;
      probe = instantiate (
        h
        // {
          class = "probe";
          instantiate = { modules, ... }: modules;
          intoAttr = [
            "probeOut"
            "igloo"
          ];
        }
      );
    in
    {
      den.classes.probe.description = "probe";
      den.hosts.x86_64-linux.igloo = { };
      den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
      den.policies.test-dual =
        { system, ... }:
        lib.optionals (system == "x86_64-linux") (
          [ (resolve.to "host" { host = h; }) ]
          ++ (
            if probeFirst then
              [
                probe
                own
              ]
            else
              [
                own
                probe
              ]
          )
        );
      den.schema.flake-system.includes = [ den.policies.test-dual ];
      den.aspects.mk.nixos.environment.etc."mark-k".text = "k";
      den.aspects.mp.probe.x = 1;
      den.aspects.igloo.includes = [
        den.aspects.mk
        den.aspects.mp
      ];
      den.aspects.igloo.nixos =
        { host, ... }:
        {
          environment.etc."r".text =
            "${b (host.hasAspect den.aspects.mk)}${b (host.hasAspect den.aspects.mp)}";
        };
    };
  # Each reader picks the nixos delivery by class.
  twoClassCell =
    probeFirst:
    denTest (
      { den, igloo, ... }:
      let
        late = r: b (den.lib.__hasLandedAspect { entity = den.hosts.x86_64-linux.igloo; } r);
      in
      {
        imports = [ (twoClassFixture probeFirst) ];
        expr = {
          inContext = igloo.environment.etc."r".text;
          late = "${late den.aspects.mk}${late den.aspects.mp}";
        };
        expected = {
          inContext = "Tf";
          late = "Tf";
        };
      }
    );

  # igloo on both systems, only `built`'s instantiated; `first` is declared first.
  # The other igloo shares the id_hash but is not a root, and must not read it.
  unbuiltPairCell =
    built: first:
    denTest (
      { den, config, ... }:
      let
        other = if built == "x86_64-linux" then "aarch64-linux" else "x86_64-linux";
        late =
          sys:
          builtins.tryEval (den.lib.__hasLandedAspect { entity = den.hosts.${sys}.igloo; } den.aspects.mk);
        decl = sys: { den.hosts.${sys}.igloo.intoAttr = lib.mkIf (sys != built) [ ]; };
      in
      {
        imports = [
          (decl first)
          (decl (if first == "x86_64-linux" then "aarch64-linux" else "x86_64-linux"))
        ];
        den.aspects.mk.nixos.environment.etc."mark-k".text = "k";
        den.aspects.igloo.includes = [ den.aspects.mk ];
        den.aspects.igloo.nixos =
          { host, ... }:
          {
            environment.etc."r".text = b (host.hasAspect den.aspects.mk);
          };
        expr = {
          sameId = den.hosts.${built}.igloo.id_hash == den.hosts.${other}.igloo.id_hash;
          inContext =
            (lib.head (builtins.attrValues config.flake.nixosConfigurations)).config.environment.etc."r".text;
          built = late built;
          unbuilt = late other;
        };
        expected = {
          sameId = true;
          inContext = "T";
          built = {
            success = true;
            value = true;
          };
          unbuilt = {
            success = false;
            value = false;
          };
        };
      }
    );

  # One box record walked under two zones of one system and instantiated in a
  # different class under each: `zs` maps zone to its class and marker. With
  # `twoClasses` the record itself declares both classes.
  zoneBoxFixture =
    zs: twoClasses:
    { den, config, ... }:
    let
      inherit (den.lib.policy) resolve instantiate;
      out =
        { lib, ... }:
        {
          options.marks = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
          };
        };
    in
    {
      options.den.zboxes = lib.mkOption {
        type = lib.types.attrsOf (den.lib.schema.mkInstanceType { } den.schema.zbox);
        default = { };
      };
      config.den = {
        classes.boxc.description = "c";
        classes.boxd.description = "d";
        schema.zone.isEntity = true;
        schema.zbox = {
          isEntity = true;
          parent = "zone";
          inherits = [ den.schema.conf ];
          options = {
            class = lib.mkOption {
              type = lib.types.str;
              default = "boxc";
            };
          }
          // lib.optionalAttrs twoClasses {
            classes = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [
                "boxc"
                "boxd"
              ];
            };
          };
        };
        zboxes.bx = { };
        policies.sys-to-zones =
          { system, ... }:
          lib.optionals (system == "x86_64-linux") (
            map (z: resolve.to "zone" { zone.name = z; }) (builtins.attrNames zs)
          );
        policies.zone-to-box =
          { zone, ... }:
          let
            z = zs.${zone.name};
            bx = config.den.zboxes.bx;
          in
          [
            (resolve.to.withIncludes "zbox" [ den.aspects.${z.m} ] { zbox = bx; })
            (instantiate (
              bx
              // {
                inherit (z) class;
                intoAttr = [
                  "zboxes"
                  zone.name
                ];
                instantiate = { modules, ... }: (lib.evalModules { modules = modules ++ [ out ]; }).config;
              }
            ))
          ];
        schema.flake-system.includes = [ den.policies.sys-to-zones ];
        schema.zone.includes = [ den.policies.zone-to-box ];
        aspects = {
          mx.boxc.marks.x = "x";
          mx.boxd.marks.x = "x";
          ma.boxc.marks.a = "a";
          ma.boxd.marks.a = "a";
        };
      };
    };
  # "<has mx><has ma>"
  xa =
    den: h:
    lib.concatMapStrings (a: b (h den.aspects.${a})) [
      "mx"
      "ma"
    ];
  zoneLands =
    config: z:
    lib.concatMapStrings (m: b (config.flake.zboxes.${z}.marks ? ${m})) [
      "x"
      "a"
    ];
  # The boxc delivery is read for the record's class, in either zone order.
  zoneBoxCell =
    boxcZone: boxdZone:
    denTest (
      { den, config, ... }:
      {
        imports = [
          (zoneBoxFixture {
            ${boxcZone} = {
              class = "boxc";
              m = "mx";
            };
            ${boxdZone} = {
              class = "boxd";
              m = "ma";
            };
          } false)
        ];
        expr = {
          boxc = zoneLands config boxcZone;
          boxd = zoneLands config boxdZone;
          late = xa den (den.lib.__hasLandedAspect { entity = den.zboxes.bx; });
        };
        expected = {
          boxc = "Tf";
          boxd = "fT";
          late = "Tf";
        };
      }
    );

  # igloo on both systems under `host.parent = "zone"`; the zone walks and
  # instantiates only `built`'s. Each igloo's mainModule, evaluated, holds only
  # its own system's marker.
  mainModulePairCell =
    built:
    denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve instantiate;
        marks =
          sys:
          let
            h = den.hosts.${sys}.igloo;
            etc =
              (h.instantiate {
                modules = [
                  h.mainModule
                  { nixpkgs.hostPlatform = h.system; }
                ];
              }).config.environment.etc;
          in
          "${b (etc ? "mark-x")}${b (etc ? "mark-a")}";
      in
      {
        den.schema.zone.isEntity = true;
        den.schema.host.parent = "zone";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-zone =
          { system, ... }: lib.optional (system == built) (resolve.to "zone" { zone.name = "z"; });
        den.policies.test-zone-hosts =
          { zone, ... }:
          [
            (resolve.to "host" { host = den.hosts.${built}.igloo; })
            (instantiate den.hosts.${built}.igloo)
          ];
        den.schema.flake-system.includes = [ den.policies.test-zone ];
        den.schema.zone.includes = [ den.policies.test-zone-hosts ];
        den.hosts.x86_64-linux.igloo.intoAttr = lib.mkIf (built != "x86_64-linux") [ ];
        den.hosts.aarch64-linux.igloo.intoAttr = lib.mkIf (built != "aarch64-linux") [ ];
        den.aspects.mx.nixos.environment.etc."mark-x".text = "x";
        den.aspects.ma.nixos.environment.etc."mark-a".text = "a";
        den.schema.host.includes = [
          (
            { host, ... }:
            {
              includes = [ (if host.system == "x86_64-linux" then den.aspects.mx else den.aspects.ma) ];
            }
          )
        ];
        expr = {
          x86 = marks "x86_64-linux";
          arm = marks "aarch64-linux";
        };
        expected = {
          x86 = "Tf";
          arm = "fT";
        };
      }
    );

  # The zone walks `built`'s igloo with marker mz and instantiates it; the other
  # igloo has intoAttr = [ ]. `armFirst` flips declaration order. Each igloo's
  # mainModule, evaluated, reads "<mark-i><mark-z>".
  zoneMainModuleCell =
    built: armFirst:
    denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve instantiate;
        other = if built == "x86_64-linux" then "aarch64-linux" else "x86_64-linux";
        decl = sys: { den.hosts.${sys}.igloo = lib.optionalAttrs (sys != built) { intoAttr = [ ]; }; };
        marks =
          sys:
          let
            h = den.hosts.${sys}.igloo;
            etc =
              (h.instantiate {
                modules = [
                  h.mainModule
                  { nixpkgs.hostPlatform = h.system; }
                ];
              }).config.environment.etc;
          in
          "${b (etc ? "mark-i")}${b (etc ? "mark-z")}";
      in
      {
        imports = map decl (
          if armFirst then
            [
              "aarch64-linux"
              "x86_64-linux"
            ]
          else
            [
              "x86_64-linux"
              "aarch64-linux"
            ]
        );
        den.schema.zone.isEntity = true;
        den.schema.host.parent = "zone";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-zone =
          { system, ... }: lib.optional (system == built) (resolve.to "zone" { zone.name = "z"; });
        den.policies.test-zone-hosts =
          { zone, ... }:
          [
            (resolve.to.withIncludes "host" [ den.aspects.mz ] { host = den.hosts.${built}.igloo; })
            (instantiate den.hosts.${built}.igloo)
          ];
        den.schema.flake-system.includes = [ den.policies.test-zone ];
        den.schema.zone.includes = [ den.policies.test-zone-hosts ];
        den.aspects.mz.nixos.environment.etc."mark-z".text = "z";
        den.aspects.igloo.nixos.environment.etc."mark-i".text = "i";
        expr = {
          built = marks built;
          unbuilt = marks other;
        };
        expected = {
          built = "TT";
          unbuilt = "Tf";
        };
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

    # A root of a custom kind declaring its own `system` or `class`.
    test-custom-root-control = boxCell "none" [ "x86_64-linux" ];
    # A submodule `system` is not a typed field, so it proves no membership: the
    # late read is refused, as main refused it (by a coercion error).
    test-custom-root-system-attrs = boxRefusedCell [ "x86_64-linux" ] [ ];
    test-custom-root-system-str = boxCell "systemStr" [ "x86_64-linux" ];
    test-custom-root-class-attrs = boxCell "classAttrs" [ "x86_64-linux" ];

    # Same-named boxes on two systems. A string `system` is hashed into the id,
    # so each answers about its own landing. A submodule one is not: the two share
    # an id_hash that no typed field tells apart, so both are refused.
    test-custom-root-two-systems-str = boxCell "systemStr" [
      "x86_64-linux"
      "aarch64-linux"
    ];
    test-custom-root-two-systems-attrs =
      boxRefusedCell
        [
          "x86_64-linux"
          "aarch64-linux"
        ]
        [ ];
    # With nothing to tell them apart, the read is refused by name.
    test-custom-root-two-systems-same-refused = denTest (
      { den, ... }:
      {
        imports = [
          (boxFixture "none" [
            "x86_64-linux"
            "aarch64-linux"
          ])
        ];
        expr = den.lib.__hasLandedAspect { entity = den.boxes.x86_64-linux.bx; } den.aspects.mb;
        expectedError = {
          type = "ThrownError";
          msg = "den: two scopes deliver bx";
        };
      }
    );
    # Equal submodule `system`s: one root, which the record can't prove it is.
    test-custom-root-two-systems-same-attrs-refused = denTest (
      { den, ... }:
      {
        imports = [
          (boxFixture "systemAttrs" [
            "x86_64-linux"
            "aarch64-linux"
          ])
          { den.boxes.aarch64-linux.bx.system.arch = lib.mkForce "x"; }
        ];
        expr = den.lib.__hasLandedAspect { entity = den.boxes.x86_64-linux.bx; } den.aspects.mb;
        expectedError = {
          type = "ThrownError";
          msg = "is not an entity the flake instantiates";
        };
      }
    );

    # A record no delivery builds has no key, and none of its fields is read.
    test-non-root-fields-unread = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        expr = den.__fleet.fleet.keyOf {
          id_hash = "user:none";
          system = throw "system read";
          class = throw "class read";
          classes = throw "classes read";
        };
        expected = null;
      }
    );

    # A root whose id_hash is unique is found by id alone: none of its fields is read.
    test-unique-root-fields-unread = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = { };
        expr =
          den.__fleet.fleet.keyOf (
            den.hosts.x86_64-linux.igloo
            // {
              system = throw "system read";
              class = throw "class read";
              classes = throw "classes read";
            }
          ) != null;
        expected = true;
      }
    );

    # Roots sharing an id are told apart by system and class; a record matching
    # none of them, or more than one, is refused without naming its values.
    test-shared-id-unmatched-refused = denTest (
      { den, ... }:
      {
        imports = [
          (boxFixture "systemAttrs" [
            "x86_64-linux"
            "aarch64-linux"
          ])
        ];
        expr = den.lib.__hasLandedAspect {
          entity = den.boxes.x86_64-linux.bx // {
            system.arch = "z";
          };
        } den.aspects.mb;
        expectedError = {
          type = "ThrownError";
          msg = "den: a record matches 0 of the 2 instantiated roots sharing its id_hash by system and class";
        };
      }
    );
    test-shared-id-ambiguous-refused = denTest (
      { den, ... }:
      {
        imports = [ (twoClassFixture false) ];
        expr = den.lib.__hasLandedAspect {
          entity = den.hosts.x86_64-linux.igloo // {
            classes = [
              "nixos"
              "probe"
            ];
          };
        } den.aspects.mk;
        expectedError = {
          type = "ThrownError";
          msg = "den: a record matches 2 of the 2 instantiated roots sharing its id_hash by system and class";
        };
      }
    );

    # A same-named host on another system that is not instantiated is not the root.
    test-unbuilt-pair-x86-built-x86-first = unbuiltPairCell "x86_64-linux" "x86_64-linux";
    test-unbuilt-pair-x86-built-arm-first = unbuiltPairCell "x86_64-linux" "aarch64-linux";
    test-unbuilt-pair-arm-built-arm-first = unbuiltPairCell "aarch64-linux" "aarch64-linux";
    test-unbuilt-pair-arm-built-x86-first = unbuiltPairCell "aarch64-linux" "x86_64-linux";

    # The x86 igloo overrides its `system` to aarch64 and is instantiated; the
    # aarch64 igloo is not. Same id_hash and the same `system` string: only the
    # declaration key tells the un-instantiated one apart.
    test-unbuilt-pair-system-override = denTest (
      { den, ... }:
      let
        late =
          sys:
          (builtins.tryEval (den.lib.__hasLandedAspect { entity = den.hosts.${sys}.igloo; } den.aspects.mk))
          .success;
      in
      {
        den.hosts.x86_64-linux.igloo.system = "aarch64-linux";
        den.hosts.aarch64-linux.igloo.intoAttr = [ ];
        den.aspects.mk.nixos.environment.etc."mark-k".text = "k";
        den.aspects.igloo.includes = [ den.aspects.mk ];
        expr = {
          sameId = den.hosts.x86_64-linux.igloo.id_hash == den.hosts.aarch64-linux.igloo.id_hash;
          sameSystem = den.hosts.x86_64-linux.igloo.system == den.hosts.aarch64-linux.igloo.system;
          built = late "x86_64-linux";
          unbuilt = late "aarch64-linux";
        };
        expected = {
          sameId = true;
          sameSystem = true;
          built = true;
          unbuilt = false;
        };
      }
    );

    # The custom analog: same-named boxes whose submodule `system`s differ, only
    # the x86 one instantiated. Neither proves membership, so the un-instantiated
    # one is refused, never answered from the x86 root.
    test-unbuilt-box-not-the-root = boxRefusedCell [ "x86_64-linux" ] [ "aarch64-linux" ];

    # One record walked under two zones and instantiated in a different class
    # under each, in both zone orders: the reader takes its own class's delivery.
    test-zone-box-boxc-first = zoneBoxCell "za" "zb";
    test-zone-box-boxd-first = zoneBoxCell "zb" "za";
    # A record declaring both classes matches both deliveries, which came from
    # different walks: refused, not answered from one of them.
    test-zone-box-two-class-record-refused = denTest (
      { den, ... }:
      {
        imports = [
          (zoneBoxFixture {
            za = {
              class = "boxc";
              m = "mx";
            };
            zb = {
              class = "boxd";
              m = "ma";
            };
          } true)
        ];
        expr = den.lib.__hasLandedAspect { entity = den.zboxes.bx; } den.aspects.mx;
        expectedError = {
          type = "ThrownError";
          msg = "den: a record matches 2 of the 2 instantiated roots sharing its id_hash by system and class";
        };
      }
    );

    # A host's mainModule under an ancestor kind takes only its own delivery: the
    # same-named igloo the zone doesn't walk keeps its own modules.
    test-mainmodule-pair-x86-built = mainModulePairCell "x86_64-linux";
    test-mainmodule-pair-arm-built = mainModulePairCell "aarch64-linux";

    # The same with the zone's own marker, crossing which igloo is built with
    # declaration order: only the built one's mainModule takes the zone's delivery.
    test-zone-mainmodule-x86-built-x86-first = zoneMainModuleCell "x86_64-linux" false;
    test-zone-mainmodule-x86-built-arm-first = zoneMainModuleCell "x86_64-linux" true;
    test-zone-mainmodule-arm-built-x86-first = zoneMainModuleCell "aarch64-linux" false;
    test-zone-mainmodule-arm-built-arm-first = zoneMainModuleCell "aarch64-linux" true;

    # A function-valued `system` is not a typed field, so it proves no membership
    # on any evaluator: the unique custom root's late read is refused.
    test-custom-root-function-system-refused = denTest (
      { den, config, ... }:
      {
        imports = [
          (boxFixture "none" [ "x86_64-linux" ])
          {
            den.schema.box.options.system = lib.mkOption {
              type = lib.types.raw;
              default = x: x;
            };
          }
        ];
        expr = {
          lands = (boxRow den config "x86_64-linux").lands;
          late =
            (builtins.tryEval (
              den.lib.__hasLandedAspect { entity = den.boxes.x86_64-linux.bx; } den.aspects.mb
            )).success;
        };
        expected = {
          lands = "TfTf";
          late = false;
        };
      }
    );

    # A standalone home `tux@igloo` on aarch64 stands in a `{ name; system; }`
    # host for the igloo it doesn't declare; it is not the x86 igloo root.
    test-home-host-stand-in-not-root = denTest (
      { den, ... }:
      let
        stand = den.homes.aarch64-linux."tux@igloo".host;
      in
      {
        den.hosts.x86_64-linux.igloo = { };
        den.homes.aarch64-linux."tux@igloo" = { };
        den.aspects.igloo.nixos.environment.etc."m".text = "m";
        expr = {
          key = den.__fleet.fleet.keyOf stand;
          # Even carrying the root's id_hash, it has no declaration key.
          forgedId = den.__fleet.fleet.keyOf (stand // { inherit (den.hosts.x86_64-linux.igloo) id_hash; });
          late = (builtins.tryEval (den.lib.__hasLandedAspect { entity = stand; } den.aspects.igloo)).success;
          rootKeyed = den.__fleet.fleet.keyOf den.hosts.x86_64-linux.igloo != null;
        };
        expected = {
          key = null;
          forgedId = null;
          late = false;
          rootKeyed = true;
        };
      }
    );

    # One record in two classes on one system, in both declaration orders.
    test-two-classes-own-first = twoClassCell false;
    test-two-classes-probe-first = twoClassCell true;

    # A host's mainModule under an ancestor kind reads the delivery index, which
    # holds the custom root too.
    test-custom-root-host-delivery = denTest (
      { den, ... }:
      let
        inherit (den.lib.policy) resolve instantiate;
      in
      {
        imports = [ (boxFixture "systemAttrs" [ "x86_64-linux" ]) ];
        den.schema.zone.isEntity = true;
        den.schema.host.parent = "zone";
        den.schema.flake-system.excludes = [ den.policies.system-to-os-outputs ];
        den.policies.test-zone =
          { system, ... }: lib.optional (system == "x86_64-linux") (resolve.to "zone" { zone.name = "z"; });
        den.policies.test-zone-hosts =
          { zone, ... }:
          [
            (resolve.to "host" { host = den.hosts.x86_64-linux.igloo; })
            (instantiate den.hosts.x86_64-linux.igloo)
          ];
        den.schema.flake-system.includes = [ den.policies.test-zone ];
        den.schema.zone.includes = [ den.policies.test-zone-hosts ];
        den.hosts.x86_64-linux.igloo = { };
        den.aspects.igloo.nixos.environment.etc."mark-i".text = "i";
        expr =
          let
            h = den.hosts.x86_64-linux.igloo;
          in
          (h.instantiate {
            modules = [
              h.mainModule
              { nixpkgs.hostPlatform = h.system; }
            ];
          }).config.environment.etc."mark-i".text;
        expected = "i";
      }
    );
  };
}
