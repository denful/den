# Backs docs/src/content/docs/reference/batteries/user-attributes.mdx. Cells
# evaluate on den's real defaults (plain evalModules, no denTest).
{ inputs, lib, ... }:
let
  # igloo has users tux and pingu. Both emit `preserveHome`; tux also emits
  # `ports`. igloo's NixOS module reports both pools, sorted.
  seen =
    extra:
    let
      cfg =
        (lib.evalModules {
          specialArgs = { inherit inputs; };
          modules = [
            inputs.den.flakeModule
            {
              den.default.nixos.system.stateVersion = "25.11";
              den.hosts.x86_64-linux.igloo.users = {
                tux = { };
                pingu = { };
              };
              den.attributes.preserveHome.description = "Home paths to keep";
              den.attributes.ports.description = "Ports to open";
              den.aspects.tux = {
                preserveHome = [ ".ssh" ];
                ports = [ 22 ];
              };
              den.aspects.pingu.preserveHome = [ ".gnupg" ];
              den.aspects.igloo.nixos =
                { preserveHome, ports, ... }:
                {
                  environment.etc."seen.json".text = builtins.toJSON {
                    preserveHome = lib.sort builtins.lessThan preserveHome;
                    ports = lib.sort builtins.lessThan ports;
                  };
                };
            }
          ]
          ++ extra;
        }).config;
    in
    builtins.fromJSON cfg.flake.nixosConfigurations.igloo.config.environment.etc."seen.json".text;
  onHost =
    battery:
    { den, ... }:
    {
      den.aspects.igloo.includes = [ (battery den) ];
    };
in
{
  flake.tests.docs-user-attributes = {
    # Without the battery, the users' values stay with the users.
    test-without-battery = {
      expr = seen [ ];
      expected = {
        preserveHome = [ ];
        ports = [ ];
      };
    };
    test-quirk-allowlist = {
      expr = seen [ (onHost (den: den.batteries.user-attributes { attributes = [ "preserveHome" ]; })) ];
      expected = {
        preserveHome = [
          ".gnupg"
          ".ssh"
        ];
        ports = [ ];
      };
    };
    test-quirk-and-user-allowlist = {
      expr = seen [
        (onHost (
          den:
          den.batteries.user-attributes {
            attributes = [ "preserveHome" ];
            users = [ "tux" ];
          }
        ))
      ];
      expected = {
        preserveHome = [ ".ssh" ];
        ports = [ ];
      };
    };
    # Left out: every quirk and every user.
    test-bare = {
      expr = seen [ (onHost (den: den.batteries.user-attributes)) ];
      expected = {
        preserveHome = [
          ".gnupg"
          ".ssh"
        ];
        ports = [ 22 ];
      };
    };
    # `[ ]`: none.
    test-empty-lists = {
      expr = map (args: seen [ (onHost (den: den.batteries.user-attributes args)) ]) [
        { attributes = [ ]; }
        { users = [ ]; }
      ];
      expected = lib.replicate 2 {
        preserveHome = [ ];
        ports = [ ];
      };
    };
    # `users` names Den users, not OS logins: tux logs in as alice.
    test-users-names-den-users = {
      expr =
        map
          (
            name:
            seen [
              { den.hosts.x86_64-linux.igloo.users.tux.userName = "alice"; }
              (onHost (den: den.batteries.user-attributes { users = [ name ]; }))
            ]
          )
          [
            "tux"
            "alice"
          ];
      expected = [
        {
          preserveHome = [ ".ssh" ];
          ports = [ 22 ];
        }
        {
          preserveHome = [ ];
          ports = [ ];
        }
      ];
    };
    # Included on a user, it does nothing.
    test-on-a-user-does-nothing = {
      expr = seen [
        (
          { den, ... }:
          {
            den.aspects.tux.includes = [ den.batteries.user-attributes ];
          }
        )
      ];
      expected = {
        preserveHome = [ ];
        ports = [ ];
      };
    };
    # It honours the host's admits: denied, the host takes nothing.
    test-admits-deny = {
      expr = seen [
        (onHost (den: den.batteries.user-attributes))
        (
          { den, ... }:
          {
            den.aspects.igloo.admits.deny = [ den.batteries.user-attributes ];
          }
        )
      ];
      expected = {
        preserveHome = [ ];
        ports = [ ];
      };
    };
  };
}
