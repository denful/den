# Backs docs/src/content/docs/extending-den/custom-class-examples.mdx. The files
# under _cce/ are the page's printed modules, verbatim. Cells evaluate them on
# den's real defaults (plain evalModules, no denTest) with the page's shared
# setup, and force the values they check.
{ inputs, lib, ... }:
let
  shared = {
    den.default.nixos.system.stateVersion = "25.11";
    den.default.homeManager.home.stateVersion = "25.11";
    den.hosts.x86_64-linux.igloo.users.tux.classes = [
      "user"
      "homeManager"
    ];
    den.aspects.igloo.nixos.networking.hostName = "igloo";
  };
  evaluate =
    ack: modules:
    (lib.evalModules {
      specialArgs = { inherit inputs; };
      modules = [
        inputs.den.flakeModule
        shared
        { den.migrations.user-host-content.acknowledged = ack; }
      ]
      ++ modules;
    }).config;
  os = cfg: cfg.flake.nixosConfigurations.igloo.config;
  hm = cfg: user: (os cfg).home-manager.users.${user};
  try =
    v:
    let
      r = builtins.tryEval (builtins.deepSeq v v);
    in
    if r.success then r.value else "THREW";
  bothModes = f: [
    (f false)
    (f true)
  ];
in
{
  flake.tests.docs-custom-class-examples = {
    test-hm-alias = {
      expr =
        let
          cfg = evaluate false [ ./_cce/hm-alias.nix ];
        in
        try {
          fish = (hm cfg "tux").programs.fish.enable;
          model = (hm cfg "tux").home.keyboard.model;
        };
      expected = {
        fish = true;
        model = "igloo";
      };
    };

    test-hm-platforms = {
      expr =
        let
          names = map lib.getName (hm (evaluate false [ ./_cce/hm-platforms.nix ]) "tux").home.packages;
        in
        try {
          linux = builtins.elem "wl-clipboard-rs" names;
          darwin = builtins.elem "iterm2" names;
        };
      expected = {
        linux = true;
        darwin = false;
      };
    };

    test-os-class = {
      expr = try (os (evaluate false [ ./_cce/os.nix ])).environment.etc.os-marker.text;
      expected = "both";
    };

    test-role-class = {
      expr = bothModes (
        ack:
        let
          c = os (evaluate ack [ ./_cce/role.nix ]);
        in
        try {
          steam = c.programs.steam.enable;
          podman = c.virtualisation.podman.enable;
        }
      );
      expected = [
        {
          steam = true;
          podman = false;
        }
        {
          steam = true;
          podman = false;
        }
      ];
    };

    # Two users sharing a role (alice and a third user, carol) each forward their own content.
    test-role-class-shared-role = {
      expr = bothModes (
        ack:
        try (
          lib.sort lib.lessThan
            (os (
              evaluate ack [
                ./_cce/role.nix
                (
                  { lib, ... }:
                  {

                    den.hosts.x86_64-linux.igloo.users.carol.roles = [ "gaming" ];
                    den.aspects.igloo.nixos.options.marks = lib.mkOption {
                      type = lib.types.listOf lib.types.str;
                      default = [ ];
                    };
                    den.aspects.alice.gaming = _: { marks = [ "alice" ]; };
                    den.aspects.carol.gaming = _: { marks = [ "carol" ]; };
                  }
                )
              ]
            )).marks
        )
      );
      expected = [
        [
          "alice"
          "carol"
        ]
        [
          "alice"
          "carol"
        ]
      ];
    };

    test-git-class = {
      expr =
        map
          (
            enable:
            try (
              (hm (evaluate false [
                ./_cce/git.nix
                { den.aspects.tux.homeManager.programs.git.enable = lib.mkForce enable; }
              ]) "tux").programs.git.settings.user.email or null
            )
          )
          [
            true
            false
          ];
      expected = [
        "root@linux.com"
        null
      ];
    };

    test-nix-class = {
      expr = bothModes (
        ack:
        let
          cfg = evaluate ack [ ./_cce/nix.nix ];
        in
        try {
          os = (os cfg).nix.settings.allowed-users;
          hm = (hm cfg "tux").nix.settings.allowed-users;
        }
      );
      expected = [
        {
          os = [ "tux" ];
          hm = [ "tux" ];
        }
        {
          os = [ "tux" ];
          hm = [ "tux" ];
        }
      ];
    };

    # A second user with its own nix content: each user forwards only its own.
    test-nix-class-two-users = {
      expr = bothModes (
        ack:
        let
          cfg = evaluate ack [
            ./_cce/nix.nix
            {
              den.hosts.x86_64-linux.igloo.users.pingu.classes = [
                "user"
                "homeManager"
              ];
              den.aspects.pingu.nix.allowed-users = [ "pingu" ];
            }
          ];
        in
        try {
          os = lib.sort lib.lessThan (os cfg).nix.settings.allowed-users;
          tux = (hm cfg "tux").nix.settings.allowed-users;
          pingu = (hm cfg "pingu").nix.settings.allowed-users;
        }
      );
      expected = [
        {
          os = [
            "pingu"
            "tux"
          ];
          tux = [ "tux" ];
          pingu = [ "pingu" ];
        }
        {
          os = [
            "pingu"
            "tux"
          ];
          tux = [ "tux" ];
          pingu = [ "pingu" ];
        }
      ];
    };

    test-persys = {
      expr =
        map
          (
            withModule:
            try (
              (os (
                evaluate false (
                  [ ./_cce/persys.nix ]
                  # Stand-in for the impermanence module and the user-defined option.
                  ++ lib.optional withModule (
                    { lib, ... }:
                    {
                      den.aspects.igloo.nixos.options = {
                        environment.persistence = lib.mkOption {
                          type = lib.types.attrsOf (lib.types.submodule { freeformType = lib.types.attrs; });
                          default = { };
                        };
                        impermanence.persistence-dir = lib.mkOption { default = "/persist"; };
                      };
                    }
                  )
                )
              )).environment.persistence or "no option"
            )
          )
          [
            true
            false
          ];
      expected = [
        { "/persist".hideMounts = true; }
        "no option"
      ];
    };
  };
}
