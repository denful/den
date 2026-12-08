{ inputs, ... }:
let
  inherit
    (inputs.den.lib {
      inherit (inputs.nixpkgs) lib;
      config.den = { };
      inputs = { };
    })
    fx
    ;
  example =
    { den, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      inherit
        (den.lib {
          inherit lib;
          config.den = { };
          inputs = { };
        })
        fx
        ;

      greeting = { hostName, prefix }: "${prefix} ${hostName}";
      explicit = fx.bind (fx.send "hostName" null) (
        hostName:
        fx.bind (fx.send "prefix" null) (
          prefix:
          fx.pure (greeting {
            inherit hostName prefix;
          })
        )
      );

      fromArguments = fx.bind.fn { } greeting;
      run =
        machine: computation:
        fx.handle {
          state = 0;
          handlers.hostName =
            { state, ... }:
            {
              resume = machine;
              state = state + 1;
            };
          handlers.prefix =
            { state, ... }:
            {
              resume = "Welcome to";
              state = state + 1;
            };
        } computation;
    in
    {
      constant = fx.handle { handlers = { }; } (fx.pure 22);
      manual = run "igloo" explicit;
      automatic = run "igloo" fromArguments;
      testRunner = run "test-runner" fromArguments;
    };
in
{
  flake.tests.docs-effects.test-unhandled-request = {
    expr = (fx.handle { handlers = { }; } (fx.send "hostName" null)).value;
    expectedError = {
      type = "ThrownError";
      msg = "nix-effects: unhandled effect 'hostName'";
    };
  };

  flake.tests.docs-effects.test-request-and-handler-results = {
    expr = example { inherit (inputs) den nixpkgs; };
    expected = {
      constant = {
        state = null;
        value = 22;
      };
      manual = {
        state = 2;
        value = "Welcome to igloo";
      };
      automatic = {
        state = 2;
        value = "Welcome to igloo";
      };
      testRunner = {
        state = 2;
        value = "Welcome to test-runner";
      };
    };
  };
}
