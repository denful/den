# Reported in GitHub #759: the #694 transition defaults are gone. A user's
# host-class content and what it provides to its hosts stay with the user
# unless the host accepts them through a battery; the migration flag is a stub
# that says to remove it.
{ denTest, ... }:
let
  base = {
    den.hosts.x86_64-linux.igloo.users.tux = { };
    den.aspects.tux = {
      nixos.environment.etc.own.text = "x";
      provides.to-hosts.nixos.environment.etc.provided.text = "x";
    };
  };
  reached = igloo: {
    own = igloo.environment.etc ? own;
    provided = igloo.environment.etc ? provided;
  };
in
{
  flake.tests.issue-759-transition-removed = {
    test-nothing-crosses-without-acceptance = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        expr = reached igloo;
        expected = {
          own = false;
          provided = false;
        };
      }
    );
    test-user-aspects-accepts-own-content = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.schema.host.includes = [ den.batteries.user-aspects ];
        expr = (reached igloo).own;
        expected = true;
      }
    );
    test-mutual-provider-delivers-provided-content = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.schema.host.includes = [ den.batteries.mutual-provider ];
        expr = reached igloo;
        expected = {
          own = false;
          provided = true;
        };
      }
    );
    test-one-host-one-user = denTest (
      { den, igloo, ... }:
      {
        imports = [ base ];
        den.hosts.x86_64-linux.igloo.users.pingu = { };
        den.aspects.pingu.nixos.environment.etc.pingu.text = "x";
        den.aspects.igloo.includes = [ (den.batteries.user-aspects { users = [ "tux" ]; }) ];
        expr = {
          tux = igloo.environment.etc ? own;
          pingu = igloo.environment.etc ? pingu;
        };
        expected = {
          tux = true;
          pingu = false;
        };
      }
    );
    test-acknowledged-says-remove-it = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        den.migrations.user-host-content.acknowledged = true;
        expr = igloo.environment.etc ? own;
        expectedError = {
          type = "ThrownError";
          msg = "the #694 migration ended on 2027-01-01; remove this setting";
        };
      }
    );
    test-acknowledged-false-says-remove-it = denTest (
      { igloo, ... }:
      {
        imports = [ base ];
        den.migrations.user-host-content.acknowledged = false;
        expr = igloo.environment.etc ? own;
        expectedError = {
          type = "ThrownError";
          msg = "the #694 migration ended on 2027-01-01; remove this setting";
        };
      }
    );
  };
}
