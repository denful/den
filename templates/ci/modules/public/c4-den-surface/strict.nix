{ denTest, lib, ... }:
{
  flake.tests.c4.strict-mode = {
    test-relaxed-mode = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo = {
          users.tux = { };

          arbitrary = "value";
        };

        expr = den.hosts.x86_64-linux.igloo.arbitrary;
        expected = "value";
      }
    );

    test-strict-mode-host = denTest (
      { den, ... }:
      {
        den.schema.host = den.lib.strict;

        den.hosts.x86_64-linux.igloo = {
          users.tux = { };
          arbitrary = "value";
        };

        expr = den.hosts.x86_64-linux.igloo.arbitrary;
        expectedError = {
          type = "ThrownError";
          msg = "STRICT MODE: \"arbitrary\" is not declared on host .instance at den.hosts.x86_64-linux.igloo,";
        };
      }
    );

    test-strict-mode-user = denTest (
      { den, ... }:
      {
        den.schema.user = den.lib.strict;

        den.hosts.x86_64-linux.igloo.users.tux.arbitrary = "value";

        expr = den.hosts.x86_64-linux.igloo.users.tux.arbitrary;
        expectedError = {
          type = "ThrownError";
          msg = "STRICT MODE: \"arbitrary\" is not declared on user .instance at den.hosts.x86_64-linux.igloo.users.tux,";
        };
      }
    );

    test-strict-mode-aspect = denTest (
      { den, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.schema.aspect = den.lib.strict;
        den.aspects.igloo.arbitrary = { };

        expr = den.aspects.igloo.arbitrary;
        expectedError = {
          type = "ThrownError";
          msg = "STRICT MODE: \"arbitrary\".* not declared on aspect .instance at den.aspects.igloo,";
        };
      }
    );

    test-strict-mode-aspect-class-key = denTest (
      { den, igloo, ... }:
      {
        den.hosts.x86_64-linux.igloo.users.tux = { };

        den.schema.aspect = den.lib.strict;
        den.aspects.igloo.nixos.networking.hostName = "strict-igloo";

        expr = igloo.networking.hostName;
        expected = "strict-igloo";
      }
    );

    test-strict-mode-flake = denTest (
      { den, config, ... }:
      {
        den.schema.flake = den.lib.strict;
        flake.arbitray = "value";

        expr = config.flake.arbitray;
        expectedError = {
          type = "ThrownError";
          msg = "The option `flake.arbitray' does not exist";
        };
      }
    );

    test-strict-mode-flake-customisable = denTest (
      { den, config, ... }:
      {
        den.schema.flake.isStrict = true;
        den.schema.flake.imports = [
          {
            options.arbitrary = lib.mkOption {
              type = lib.types.str;
            };
          }
        ];
        flake.arbitrary = "value";

        expr = config.flake.arbitrary;
        expected = "value";
      }
    );

    flakeModule.strict = {
      test-host = denTest (
        { inputs, den, ... }:
        {
          imports = [ inputs.den.flakeModules.strict ];

          den.hosts.x86_64-linux.igloo.arbitrary = "value";

          expr = den.hosts.x86_64-linux.igloo.arbitrary;
          expectedError = {
            type = "ThrownError";
            msg = "STRICT MODE: \"arbitrary\" is not declared on host .instance at den.hosts.x86_64-linux.igloo,";
          };
        }
      );

      test-user = denTest (
        { inputs, den, ... }:
        {
          imports = [ inputs.den.flakeModules.strict ];

          den.hosts.x86_64-linux.igloo.users.tux.arbitrary = "value";

          expr = den.hosts.x86_64-linux.igloo.users.tux.arbitrary;
          expectedError = {
            type = "ThrownError";
            msg = "STRICT MODE: \"arbitrary\" is not declared on user .instance at den.hosts.x86_64-linux.igloo.users.tux,";
          };
        }
      );

      test-aspect = denTest (
        { inputs, den, ... }:
        {
          imports = [ inputs.den.flakeModules.strict ];

          den.aspects.test.arbitrary = "value";

          expr = den.aspects.test.arbitrary;
          expectedError = {
            type = "ThrownError";
            msg = "STRICT MODE: \"arbitrary\" is not declared on aspect .instance at den.aspects.test,";
          };
        }
      );

      # #632: a registered class key is not an undeclared key.
      test-aspect-class-key = denTest (
        {
          inputs,
          den,
          igloo,
          ...
        }:
        {
          # A strict flake schema is closed, so its outputs are declared explicitly.
          imports = [
            inputs.den.flakeModules.strict
            inputs.den.flakeOutputs.nixosConfigurations
          ];

          den.hosts.x86_64-linux.igloo.users.tux = { };
          den.aspects.igloo.nixos.networking.hostName = "strict-igloo";

          expr = igloo.networking.hostName;
          expected = "strict-igloo";
        }
      );

      test-aspect-quirk-key = denTest (
        { inputs, den, ... }:
        {
          imports = [ inputs.den.flakeModules.strict ];

          den.attributes.prefs.description = "User preferences";
          den.aspects.test.prefs = [ { editor = "vim"; } ];

          expr = builtins.seq den.aspects.test.prefs true;
          expected = true;
        }
      );

      test-flake = denTest (
        { inputs, config, ... }:
        {
          imports = [ inputs.den.flakeModules.strict ];

          flake.arbitrary = "value";

          expr = config.flake.arbitrary;
          expectedError = {
            type = "ThrownError";
            msg = "The option `flake.arbitrary' does not exist";
          };
        }
      );
    };
  };
}
