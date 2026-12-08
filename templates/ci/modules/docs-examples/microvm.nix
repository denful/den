{ inputs, lib, ... }:
let
  # CI has no MicroVM input. Model the host's VM options and evaluate
  # the delivered config with NixOS plus the guest share option.
  hostModule =
    { lib, ... }:
    {
      # Give the placeholder root a type in the CI NixOS fixture.
      config.fileSystems."/".fsType = "auto";

      options.microvm.host.startupTimeout = lib.mkOption { type = lib.types.int; };
      options.microvm.vms = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options.autostart = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            options.config = lib.mkOption { type = lib.types.deferredModule; };
          }
        );
        default = { };
      };
    };
  guestModule =
    { lib, ... }:
    {
      options.microvm.shares = lib.mkOption {
        type = lib.types.listOf lib.types.raw;
        default = [ ];
      };
    };
  deps = {
    inherit (inputs) den nixpkgs;
    microvm.nixosModules = {
      host = hostModule;
      microvm = guestModule;
    };
  };
  template = map (name: inputs.den.outPath + "/templates/microvm/modules/${name}.nix") [
    "den"
    "guests-example"
    "microvm-integration"
  ];
  observe = {
    den.default.nixos.system.stateVersion = "25.11";
    den.aspects.guest-microvm.nixos =
      { host, ... }:
      {
        environment.etc."den-guest-name".text = host.name;
      };
  };
  check =
    extra:
    let
      cfg =
        (lib.evalModules {
          specialArgs.inputs = deps;
          modules = [
            inputs.den.flakeModule
            observe
          ]
          ++ template
          ++ extra;
        }).config;
      server = cfg.flake.nixosConfigurations.server.config;
      vm = server.microvm.vms.guest-microvm;
      guest =
        (inputs.nixpkgs.lib.nixosSystem {
          modules = [
            guestModule
            vm.config
            { nixpkgs.hostPlatform = "x86_64-linux"; }
          ];
        }).config;
    in
    {
      inherit (vm) autostart;
      hosts = builtins.attrNames cfg.flake.nixosConfigurations;
      server = server.networking.hostName;
      guest = guest.networking.hostName;
      guestBinding = guest.environment.etc.den-guest-name.text;
      serverHasMarker = server.environment.etc ? den-guest-name;
      guestHasCowsay = builtins.any (p: (p.pname or p.name) == "cowsay") guest.environment.systemPackages;
      sharedStore = builtins.any (
        share: share.source == "/nix/store" && share.mountPoint == "/nix/.ro-store"
      ) guest.microvm.shares;
    };
  expected = {
    autostart = true;
    hosts = [ "server" ];
    server = "server";
    guest = "guest-microvm";
    guestBinding = "guest-microvm";
    serverHasMarker = false;
    guestHasCowsay = true;
    sharedStore = true;
  };
in
{
  flake.tests.docs-microvm = {
    test-guest-config-stays-in-guest = {
      expr = check [ ];
      inherit expected;
    };
    test-store-share-can-be-disabled = {
      expr = check [ { den.hosts.x86_64-linux.server.microvm.sharedNixStore = false; } ];
      expected = expected // {
        sharedStore = false;
      };
    };
  };
}
