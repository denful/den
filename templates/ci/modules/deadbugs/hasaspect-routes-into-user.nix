# In-context hasAspect for an aspect that reaches a user only through a route:
# one whose only class is a custom `hm`, which a policy merges into the user's
# homeManager. Since #794 hasAspect answers from what landed in the entity, and
# for a user that left routed content out, so it read false there.
{ denTest, lib, ... }:
let
  setup =
    {
      path ? [ ],
    }:
    { den, ... }:
    let
      has = entity: {
        has.text = builtins.toJSON {
          tool = entity.hasAspect den.aspects.tool;
          role = entity.hasAspect den.aspects.role;
        };
      };
    in
    {
      den.classes.hm.description = "shorthand for homeManager";
      # Only tux routes `hm`; both users include the role.
      den.policies.hm-shorthand =
        { user, ... }:
        lib.optional (user.name == "tux") (
          den.lib.policy.route {
            fromClass = "hm";
            intoClass = "homeManager";
            inherit path;
          }
        );
      den.schema.user.includes = [ den.policies.hm-shorthand ];

      den.hosts.x86_64-linux.igloo.users = lib.genAttrs [ "tux" "pingu" ] (_: {
        classes = [ "homeManager" ];
      });
      den.default.homeManager.home.stateVersion = "25.11";

      den.aspects.tool.hm =
        lib.setAttrByPath
          (lib.drop (lib.length path) [
            "home"
            "file"
          ])
          {
            tool.text = "x";
          };
      den.aspects.role.includes = [ den.aspects.tool ];

      den.aspects.igloo.nixos =
        { host, ... }:
        {
          environment.etc = has host;
        };
      den.aspects.tux.includes = [ den.aspects.role ];
      den.aspects.tux.homeManager =
        { user, ... }:
        {
          home.file = has user;
        };
      den.aspects.pingu.includes = [ den.aspects.role ];
      den.aspects.pingu.homeManager =
        { user, ... }:
        {
          home.file = has user;
        };
    };

  read = files: { lands = files ? tool; } // builtins.fromJSON files.has.text;
  yes = {
    lands = true;
    tool = true;
    role = true;
  };
  no = lib.mapAttrs (_: _: false) yes;
in
{
  flake.tests.hasaspect-routes-into-user = {
    test-merged = denTest (
      { tuxHm, ... }:
      {
        imports = [ (setup { }) ];
        expr = read tuxHm.home.file;
        expected = yes;
      }
    );

    test-nested = denTest (
      { tuxHm, ... }:
      {
        imports = [
          (setup {
            path = [
              "home"
              "file"
            ];
          })
        ];
        expr = read tuxHm.home.file;
        expected = yes;
      }
    );

    # pingu includes the same role but routes nothing.
    test-not-in-a-sibling-user = denTest (
      { pinguHm, ... }:
      {
        imports = [ (setup { }) ];
        expr = read pinguHm.home.file;
        expected = no;
      }
    );

    test-not-in-the-host = denTest (
      { igloo, ... }:
      {
        imports = [ (setup { }) ];
        expr = read igloo.environment.etc;
        expected = no;
      }
    );
  };
}
