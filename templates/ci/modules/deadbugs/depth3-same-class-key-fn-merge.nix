# Two modules each define the same class key on the same aspect. All
# definitions should be collected, at any nesting depth, whether each
# definition is a plain attrset or a function module.
#
# Each nested aspect's definitions go through the same merge as the level
# above it, so the depth-n cells hold for any n (#806).
{ denTest, lib, ... }:
let
  fnA =
    { config, ... }:
    {
      environment.variables.FROM_A = "yes";
    };
  fnB =
    { config, ... }:
    {
      environment.variables.FROM_B = "yes";
    };
  attrsA.environment.variables.FROM_A = "yes";
  attrsB.environment.variables.FROM_B = "yes";

  # Exact list of the test's own variables, so a missing or extra one fails.
  check =
    igloo: builtins.filter (lib.hasPrefix "FROM_") (builtins.attrNames igloo.environment.variables);
  both = [
    "FROM_A"
    "FROM_B"
  ];

  chain = n: map (i: "a${toString i}") (lib.range 1 n);
  set =
    p: v:
    lib.setAttrByPath (
      [
        "den"
        "aspects"
      ]
      ++ p
    ) v;
  fnC =
    { config, ... }:
    {
      environment.variables.FROM_C = "yes";
    };

  # A host that includes the aspect at incPath, with mods imported.
  cellAt =
    mods: incPath: result:
    denTest (
      { den, igloo, ... }:
      {
        imports = mods;
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = [ (lib.getAttrFromPath incPath den.aspects) ];
      }
      // result igloo
    );

  # Two modules each define `nixos` on the depth-n aspect a1.a2. … .an.
  deepCell =
    n: first: second:
    cellAt [
      (set (chain n ++ [ "nixos" ]) first)
      (set (chain n ++ [ "nixos" ]) second)
    ] (chain n);

  # The depth-n aspect is assigned an aspect with two definitions, then given its own.
  aspectValueCell =
    n:
    cellAt
      [
        (set [ "x" "y" "nixos" ] fnA)
        (set [ "x" "y" "nixos" ] attrsB)
        ({ den, ... }: set (chain n) den.aspects.x.y)
        (set (chain n ++ [ "nixos" ]) fnC)
      ]
      (chain n)
      (igloo: {
        expr = check igloo;
        expected = [
          "FROM_A"
          "FROM_B"
          "FROM_C"
        ];
      });

  # Writes to provides.d on the depth-n aspect, through `_` or `provides`.
  providesCell =
    n: spellings: expected:
    cellAt
      (lib.imap0 (
        i: sp:
        set (
          chain n
          ++ [
            sp
            "d"
            "nixos"
          ]
        ) (builtins.elemAt [ fnA fnB ] i)
      ) spellings)
      (
        chain n
        ++ [
          "provides"
          "d"
        ]
      )
      (igloo: {
        expr = check igloo;
        inherit expected;
      });

  collects = igloo: {
    expr = check igloo;
    expected = both;
  };
  conflicts = igloo: {
    expr = igloo.networking.domain;
    expectedError = {
      type = "ThrownError";
      msg = "conflicting definition values";
    };
  };
  # Depths 4-6 exercise the recursion at more than one level below depth 3.
  deepCells = lib.listToAttrs (
    lib.concatMap
      (
        n:
        let
          d = "test-depth${toString n}";
        in
        [
          (lib.nameValuePair "${d}-fn-fn" (deepCell n fnA fnB collects))
          (lib.nameValuePair "${d}-fn-attrs" (deepCell n fnA attrsB collects))
          (lib.nameValuePair "${d}-attrs-fn" (deepCell n attrsA fnB collects))
          (lib.nameValuePair "${d}-aspect-value" (aspectValueCell n))
        ]
      )
      [
        4
        5
        6
      ]
  );
  underscoreCells = lib.listToAttrs (
    lib.concatMap
      (
        n:
        let
          d = "test-depth${toString n}";
        in
        [
          (lib.nameValuePair "${d}-underscore-provides-mixed" (providesCell n [ "_" "provides" ] both))
          (lib.nameValuePair "${d}-underscore-twice" (providesCell n [ "_" "_" ] both))
          (lib.nameValuePair "${d}-underscore-single" (providesCell n [ "_" ] [ "FROM_A" ]))
        ]
      )
      [
        3
        6
      ]
  );

  # A provides child written through both spellings, read back as a key of its aspect.
  forwardedCell =
    n:
    cellAt [
      (set (
        chain n
        ++ [
          "_"
          "d"
          "nixos"
        ]
      ) fnA)
      (set (
        chain n
        ++ [
          "provides"
          "d"
          "nixos"
        ]
      ) fnB)
    ] (chain n ++ [ "d" ]) collects;

  # One definition writes the same provides child through `_` and `provides`.
  oneDefCell =
    n: viaUnderscore: viaProvides: result:
    cellAt
      [
        (set (chain n) {
          _.p.nixos = viaUnderscore;
          provides.p.nixos = viaProvides;
        })
      ]
      (
        chain n
        ++ [
          "provides"
          "p"
        ]
      )
      result;

  forwardCells = lib.listToAttrs (
    lib.concatMap
      (
        n:
        let
          d = "test-depth${toString n}";
        in
        lib.optional (n >= 2) (lib.nameValuePair "${d}-provides-child-forwarded" (forwardedCell n))
        ++ [
          (lib.nameValuePair "${d}-one-def-underscore-and-provides" (oneDefCell n fnA fnB collects))
          (lib.nameValuePair "${d}-one-def-provides-and-underscore" (oneDefCell n fnB fnA collects))
          (lib.nameValuePair "${d}-one-def-conflicting-scalar" (
            oneDefCell n { networking.domain = "a.example"; } { networking.domain = "b.example"; } conflicts
          ))
        ]
      )
      [
        1
        2
        3
        6
      ]
  );

  # `provides` children of the depth-n aspect X, each key written in one file.
  provChild =
    n: rest:
    chain n
    ++ [
      "provides"
      "d"
    ]
    ++ rest;
  providesChildCells = lib.listToAttrs (
    lib.concatMap
      (
        n:
        let
          d = "test-depth${toString n}";
          x = chain n;
          hasAll =
            den:
            map (p: den.hosts.x86_64-linux.igloo.hasAspect (lib.getAttrFromPath p den.aspects)) [
              x
              (x ++ [ "d" ])
              (
                x
                ++ [
                  "provides"
                  "d"
                ]
              )
            ];
          hasCell =
            inc: expected:
            denTest (
              { den, igloo, ... }:
              {
                imports = [
                  (set (x ++ [ "nixos" ]) fnA)
                  (set (provChild n [ "nixos" ]) fnB)
                ];
                den.hosts.x86_64-linux.igloo.users.tux = { };
                den.aspects.igloo.includes = [ (lib.getAttrFromPath inc den.aspects) ];
                expr = {
                  vars = check igloo;
                  has = hasAll den;
                };
                inherit expected;
              }
            );
          descCell =
            a: b: result:
            denTest (
              { den, ... }:
              {
                imports = [
                  (set x {
                    _.p.description = a;
                    provides.p.description = b;
                  })
                ];
                expr =
                  (lib.getAttrFromPath (
                    x
                    ++ [
                      "provides"
                      "p"
                    ]
                  ) den.aspects).description;
              }
              // result
            );
        in
        [
          (lib.nameValuePair "${d}-provides-child-underscore" (
            cellAt
              [
                (set (provChild n [
                  "_"
                  "e"
                  "nixos"
                ]) fnA)
              ]
              (provChild n [
                "provides"
                "e"
              ])
              (igloo: {
                expr = check igloo;
                expected = [ "FROM_A" ];
              })
          ))
          (lib.nameValuePair "${d}-provides-child-forwarded-single" (
            cellAt
              [
                (set (provChild n [
                  "provides"
                  "e"
                  "nixos"
                ]) fnB)
              ]
              (
                x
                ++ [
                  "d"
                  "e"
                ]
              )
              (igloo: {
                expr = check igloo;
                expected = [ "FROM_B" ];
              })
          ))
          (lib.nameValuePair "${d}-provides-child-one-def" (
            cellAt
              [
                (set (provChild n [ ]) {
                  _.p.nixos = fnA;
                  provides.p.nixos = fnB;
                })
              ]
              (provChild n [
                "provides"
                "p"
              ])
              collects
          ))
          (lib.nameValuePair "${d}-provides-child-hasaspect" (
            hasCell x {
              vars = [ "FROM_A" ];
              has = [
                true
                false
                false
              ];
            }
          ))
          (lib.nameValuePair "${d}-provides-child-hasaspect-included" (
            hasCell (x ++ [ "d" ]) {
              vars = [ "FROM_B" ];
              has = [
                false
                true
                true
              ];
            }
          ))
          # The conflict names the child under its aspect, with no `provides` segment, as depth 1 does.
          (lib.nameValuePair "${d}-provides-child-conflict-provenance" (
            oneDefCell n { networking.domain = "a.example"; } { networking.domain = "b.example"; } (igloo: {
              expr = igloo.networking.domain;
              expectedError = {
                type = "ThrownError";
                msg = "nixos@${lib.concatStringsSep "/" x}/p'";
              };
            })
          ))
          (lib.nameValuePair "${d}-structural-scalar-conflict" (
            descCell "a" "b" {
              expectedError = {
                type = "ThrownError";
                msg = "conflicting definition values";
              };
            }
          ))
          (lib.nameValuePair "${d}-structural-scalar-agree" (descCell "a" "a" { expected = "a"; }))
        ]
      )
      [
        1
        2
        3
        6
        8
      ]
  );

  # A functor battery at the end of a depth-n `provides` chain, alternating the two spellings.
  battery = {
    __functor = _self: { host, ... }: { };
    _.p.nixos = fnA;
    provides.p.nixos = fnB;
  };
  batteryPath =
    n:
    lib.concatLists (
      lib.imap0 (i: a: lib.optional (i > 0) (if lib.mod i 2 == 1 then "provides" else "_") ++ [ a ]) (
        chain n
      )
    );
  batteryCells = lib.listToAttrs (
    map
      (
        n:
        lib.nameValuePair "test-depth${toString n}-battery-underscore-and-provides" (
          cellAt [ (set (batteryPath n) battery) ] (
            batteryPath n
            ++ [
              "provides"
              "p"
            ]
          ) collects
        )
      )
      [
        1
        2
        3
        4
        6
        8
      ]
  );

  # A depth-n `provides` child aliased into a root aspect, which den.classes reads.
  aliasCell =
    n: mods:
    cellAt (
      mods
      ++ [
        (
          { den, ... }:
          {
            den.aspects.zz = lib.getAttrFromPath (provChild n [ ]) den.aspects;
          }
        )
      ]
    ) [ "zz" ] collects;
  # Two files each give class content a key named like an aspect option; navigation concatenates, as depth 1 does.
  classOptionNameCell =
    n:
    denTest (
      { den, ... }:
      {
        imports = [
          (set (
            chain n
            ++ [
              "nixos"
              "environment"
              "variables"
              "description"
            ]
          ) [ "a" ])
          (set (
            chain n
            ++ [
              "nixos"
              "environment"
              "variables"
              "description"
            ]
          ) [ "b" ])
        ];
        expr = (lib.getAttrFromPath (chain n) den.aspects).nixos.environment.variables.description;
        expected = [
          "a"
          "b"
        ];
      }
    );
  # Two files give one class-content scalar different values; navigation keeps the last, as main's view did.
  classScalarCell =
    n: first: second: expected:
    denTest (
      { den, ... }:
      {
        imports = [
          (set (
            chain n
            ++ [
              "nixos"
              "networking"
              "domain"
            ]
          ) first)
          (set (
            chain n
            ++ [
              "nixos"
              "networking"
              "domain"
            ]
          ) second)
        ];
        expr = (lib.getAttrFromPath (chain n) den.aspects).nixos.networking.domain;
        inherit expected;
      }
    );
  # A nested aspect whose `name` two files write, aliased as `zz` under root (den.aspects or a namespace), which den.classes reads.
  nameAliasCell =
    root: src: names: included: result:
    denTest (
      { den, igloo, ... }:
      let
        at = p: lib.getAttrFromPath (lib.tail root ++ p) den;
      in
      {
        imports = [
          (lib.setAttrByPath (root ++ src) {
            name = lib.head names;
            nixos = fnA;
          })
          (lib.setAttrByPath (root ++ src) { name = lib.last names; })
          (
            { den, ... }: lib.setAttrByPath (root ++ [ "zz" ]) (lib.getAttrFromPath (lib.tail root ++ src) den)
          )
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = lib.optional included (at [ "zz" ]);
        den.aspects.igloo.nixos = fnB;
      }
      // result igloo (at [ "zz" ])
    );
  aspectsRoot = [
    "den"
    "aspects"
  ];
  nsRoot = [
    "den"
    "ful"
    "gns"
  ];
  sameName = [
    "nm"
    "nm"
  ];
  readsName = igloo: zz: {
    expr = {
      vars = check igloo;
      inherit (zz) name;
    };
    expected = {
      vars = both;
      name = "nm";
    };
  };
  nameAliasCells = lib.listToAttrs (
    map (n: {
      name = "test-depth${toString n}-alias-two-file-name";
      value = nameAliasCell aspectsRoot (chain n ++ [ "c" ]) sameName true readsName;
    }) depths
    ++
      lib.concatMap
        (n: [
          {
            name = "test-depth${toString n}-ns-alias-two-file-name";
            value = nameAliasCell nsRoot (chain n ++ [ "c" ]) sameName true readsName;
          }
          {
            name = "test-depth${toString n}-provides-alias-two-file-name";
            value = nameAliasCell aspectsRoot (provChild n [ ]) sameName true readsName;
          }
        ])
        [
          2
          6
        ]
    ++
      map
        (n: {
          name = "test-depth${toString n}-alias-two-file-name-not-included";
          value = nameAliasCell aspectsRoot (chain n ++ [ "c" ]) sameName false (
            igloo: _: {
              expr = check igloo;
              expected = [ "FROM_B" ];
            }
          );
        })
        [
          1
          3
          8
        ]
    ++ map (n: {
      name = "test-depth${toString n}-alias-conflicting-name";
      value =
        nameAliasCell aspectsRoot (chain n ++ [ "c" ])
          [
            "n1"
            "n2"
          ]
          true
          (
            _: zz: {
              expr = zz.name;
              expectedError = {
                type = "ThrownError";
                msg = "conflicting definition values";
              };
            }
          );
    }) depths
  );
  # A priority-wrapped, sentinel or throwing `name` on the aliased nested aspect: priorities resolve as at depth 1, a sentinel still yields to the aspect's position, and a name nobody reads is never forced.
  readsNameAs = name: igloo: zz: {
    expr = {
      vars = check igloo;
      inherit (zz) name;
    };
    expected = {
      vars = both;
      inherit name;
    };
  };
  chainAliasCell =
    n: included:
    denTest (
      { den, igloo, ... }:
      {
        imports = [
          (set (chain n ++ [ "c" ]) {
            name = "nm";
            nixos = fnA;
          })
          (set (chain n ++ [ "c" ]) { name = "nm"; })
          ({ den, ... }: set (chain n ++ [ "e" ]) (lib.getAttrFromPath (chain n ++ [ "c" ]) den.aspects))
          (set (
            chain n
            ++ [
              "e"
              "nixos"
            ]
          ) fnC)
          (
            { den, ... }:
            {
              den.aspects.zz = lib.getAttrFromPath (chain n ++ [ "e" ]) den.aspects;
            }
          )
        ];
        den.hosts.x86_64-linux.igloo.users.tux = { };
        den.aspects.igloo.includes = lib.optional included den.aspects.zz;
        den.aspects.igloo.nixos = fnB;
        expr = {
          vars = check igloo;
        }
        // lib.optionalAttrs included { inherit (den.aspects.zz) name; };
        expected =
          if included then
            {
              vars = [
                "FROM_A"
                "FROM_B"
                "FROM_C"
              ];
              name = "nm";
            }
          else
            { vars = [ "FROM_B" ]; };
      }
    );
  nameResolveCells = lib.listToAttrs (
    lib.concatMap (
      n:
      let
        d = "test-depth${toString n}";
        cell = nameAliasCell aspectsRoot (chain n ++ [ "c" ]);
      in
      [
        (lib.nameValuePair "${d}-alias-name-default-first" (
          cell [ (lib.mkDefault "dflt") "nm" ] true (readsNameAs "nm")
        ))
        (lib.nameValuePair "${d}-alias-name-default-last" (
          cell [ "nm" (lib.mkDefault "dflt") ] true (readsNameAs "nm")
        ))
        (lib.nameValuePair "${d}-alias-name-force-last" (
          cell [ "nm" (lib.mkForce "frc") ] true (readsNameAs "frc")
        ))
        (lib.nameValuePair "${d}-alias-name-equal-priority-conflict" (
          cell [ (lib.mkDefault "a") (lib.mkDefault "b") ] true (
            _: zz: {
              expr = zz.name;
              expectedError = {
                type = "ThrownError";
                msg = "conflicting definition values";
              };
            }
          )
        ))
        (lib.nameValuePair "${d}-alias-name-sentinel-last" (cell [ "nm" "<anon>" ] true (readsNameAs "c")))
        (lib.nameValuePair "${d}-alias-name-throws-not-included" (
          cell [ "nm" (throw "unread name") ] false (
            igloo: _: {
              expr = check igloo;
              expected = [ "FROM_B" ];
            }
          )
        ))
        # An alias of an alias: e is c (whose `name` two files write) plus its own definition, and zz is e.
        (lib.nameValuePair "${d}-alias-of-alias-two-file-name" (chainAliasCell n true))
        (lib.nameValuePair "${d}-alias-of-alias-two-file-name-not-included" (chainAliasCell n false))
        (lib.nameValuePair "${d}-name-default-first-no-alias" (
          denTest (
            { den, ... }:
            {
              imports = [
                (set (chain n ++ [ "c" ]) { name = lib.mkDefault "dflt"; })
                (set (chain n ++ [ "c" ]) { name = "nm"; })
              ];
              expr = (lib.getAttrFromPath (chain n ++ [ "c" ]) den.aspects).name;
              expected = "nm";
            }
          )
        ))
      ]
    ) depths
    ++
      lib.concatMap
        (n: [
          {
            name = "test-depth${toString n}-ns-alias-name-default-first";
            value = nameAliasCell nsRoot (chain n ++ [ "c" ]) [ (lib.mkDefault "dflt") "nm" ] true (
              readsNameAs "nm"
            );
          }
          {
            name = "test-depth${toString n}-provides-alias-name-default-first";
            value = nameAliasCell aspectsRoot (provChild n [ ]) [ (lib.mkDefault "dflt") "nm" ] true (
              readsNameAs "nm"
            );
          }
        ])
        [
          2
          6
        ]
  );
  depths = [
    1
    2
    3
    6
    8
  ];
  aliasCells = lib.listToAttrs (
    lib.concatMap
      (
        n:
        let
          d = "test-depth${toString n}";
        in
        [
          (lib.nameValuePair "${d}-alias-provides-child-two-files" (
            aliasCell n [
              (set (provChild n [ "nixos" ]) fnA)
              (set (provChild n [ "nixos" ]) fnB)
            ]
          ))
          (lib.nameValuePair "${d}-alias-provides-child-one-def" (
            aliasCell n [
              (set (chain n) {
                _.d.nixos = fnA;
                provides.d.nixos = fnB;
              })
            ]
          ))
          (lib.nameValuePair "${d}-class-content-option-name" (classOptionNameCell n))
          (lib.nameValuePair "${d}-class-content-scalar" (
            classScalarCell n "a.example" "b.example" "b.example"
          ))
          (lib.nameValuePair "${d}-class-content-priority-scalar" (
            classScalarCell n (lib.mkDefault "a.example") "b.example" "b.example"
          ))
          (lib.nameValuePair "${d}-class-content-list-then-scalar" (
            classScalarCell n [ "a.example" ] "b.example" "b.example"
          ))
          (lib.nameValuePair "${d}-class-content-scalar-then-list" (
            classScalarCell n "a.example" [ "b.example" ] [ "b.example" ]
          ))
        ]
      )
      [
        1
        2
        3
        6
        8
      ]
  );
in
{
  flake.tests.deadbugs.depth3-same-class-key-fn-merge =
    deepCells
    // aliasCells
    // nameAliasCells
    // nameResolveCells
    // underscoreCells
    // forwardCells
    // providesChildCells
    // batteryCells
    // {
      test-depth3-aspect-value = aspectValueCell 3;

      # Control: depth 1, function + function.
      test-depth1-fn-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.baz.nixos = fnA; }
            { den.aspects.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Control: depth 2, function + function.
      test-depth2-fn-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.bar.baz.nixos = fnA; }
            { den.aspects.bar.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Control: depth 3, attrset + attrset.
      test-depth3-attrs-attrs = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos = attrsA; }
            { den.aspects.foo.bar.baz.nixos = attrsB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Depth 3, function + attrset.
      test-depth3-fn-attrs = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos = fnA; }
            { den.aspects.foo.bar.baz.nixos = attrsB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Depth 3, attrset + function.
      test-depth3-attrs-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos = attrsA; }
            { den.aspects.foo.bar.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Depth 3, function + function.
      test-depth3-fn-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos = fnA; }
            { den.aspects.foo.bar.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Depth 3, function + function, through a depth-2 aspect's provides.
      test-depth3-provides-fn-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.provides.baz.nixos = fnA; }
            { den.aspects.foo.bar.provides.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar._.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Depth 3, `_` and `provides` spellings mixed, read through the forwarded child.
      test-depth3-underscore-provides-fn-fn = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar._.baz.nixos = fnA; }
            { den.aspects.foo.bar.provides.baz.nixos = fnB; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = check igloo;
          expected = both;
        }
      );

      # Control: depth 2, conflicting scalars are a module-system conflict.
      test-depth2-conflicting-scalar = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.bar.baz.nixos.networking.domain = "a.example"; }
            { den.aspects.bar.baz.nixos.networking.domain = "b.example"; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.bar.baz ];
          expr = igloo.networking.domain;
          expectedError = {
            type = "ThrownError";
            msg = "conflicting definition values";
          };
        }
      );

      # Depth 3, conflicting scalars are a module-system conflict.
      test-depth3-conflicting-scalar = denTest (
        { den, igloo, ... }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos.networking.domain = "a.example"; }
            { den.aspects.foo.bar.baz.nixos.networking.domain = "b.example"; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          expr = igloo.networking.domain;
          expectedError = {
            type = "ThrownError";
            msg = "conflicting definition values";
          };
        }
      );

      # Depth 5, conflicting scalars are a module-system conflict.
      test-depth5-conflicting-scalar = deepCell 5 { networking.domain = "a.example"; } {
        networking.domain = "b.example";
      } conflicts;

      # Control: two different class keys at depth 3, one definition each.
      test-depth3-distinct-class-keys = denTest (
        {
          den,
          igloo,
          tuxHm,
          ...
        }:
        {
          imports = [
            { den.aspects.foo.bar.baz.nixos = fnA; }
            { den.aspects.foo.bar.baz.homeManager.home.sessionVariables.FROM_HM = "yes"; }
          ];
          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.includes = [ den.aspects.foo.bar.baz ];
          den.aspects.tux.includes = [ den.aspects.foo.bar.baz ];
          expr = {
            nixos = check igloo;
            hm = builtins.filter (lib.hasPrefix "FROM_") (builtins.attrNames tuxHm.home.sessionVariables);
          };
          expected = {
            nixos = [ "FROM_A" ];
            hm = [ "FROM_HM" ];
          };
        }
      );

    };
}
