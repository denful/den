{ inputs, lib, ... }:
let
  evaluate =
    deps: modules:
    (lib.evalModules {
      specialArgs.inputs = deps;
      modules = [ inputs.den.flakeModule ] ++ modules;
    }).config;
  plain = evaluate { inherit (inputs) den nixpkgs; };
  host = cfg: name: cfg.flake.nixosConfigurations.${name}.config;
  entries =
    modules: file: builtins.fromJSON (host (plain modules) "igloo").environment.etc.${file}.text;
  exposure =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.quirks.editors.description = "Editor names for the host inventory";

      den.aspects.igloo = {
        editors = "vim";
        nixos =
          { editors, ... }:
          {
            environment.etc."editors.json".text = builtins.toJSON (lib.sort builtins.lessThan editors);
          };
      };

      den.aspects.tux.editors = [
        {
          name = "vim";
          share = true;
        }
        {
          name = "nano";
          share = false;
        }
      ];
      den.policies.share-editors =
        { user, ... }:
        [
          (pipe.from "editors" [
            (pipe.filter (editor: editor.share))
            (pipe.transform (editor: editor.name))
            pipe.expose
          ])
        ];
      den.aspects.tux.includes = [ den.policies.share-editors ];
    };
  collection =
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.nixos.system.stateVersion = "25.11";
      den.hosts.x86_64-linux.igloo.users.tux = { };
      den.hosts.x86_64-linux.iceberg = { };
      den.hosts.aarch64-linux.floe = { };
      den.quirks.backendPorts.description = "Ports offered by backend hosts";

      den.aspects.igloo.backendPorts = 8080;
      den.aspects.iceberg.backendPorts = [
        80
        9090
      ];
      den.aspects.floe.backendPorts = 443;
      den.aspects.tux.backendPorts = 22;

      den.policies.collect-backends =
        { host, ... }:
        [
          (pipe.from "backendPorts" [
            (pipe.collect ({ host, ... }: true))
            (pipe.filter (port: port != 9090))
            pipe.withProvenance
          ])
        ];
      den.aspects.igloo.includes = [ den.policies.collect-backends ];
      den.aspects.igloo.nixos =
        { backendPorts, ... }:
        {
          environment.etc."backends.json".text = builtins.toJSON (
            lib.sort builtins.lessThan (
              map (entry: "${entry.source.host.name}:${toString entry.value}") backendPorts
            )
          );
        };
    };
  broadcast =
    isSyncHub:
    { den, lib, ... }:
    let
      inherit (den.lib.policy) pipe;
    in
    {
      den.default.includes = [ den.batteries.define-user ];
      den.default.nixos.system.stateVersion = "25.11";
      den.default.homeManager.home.stateVersion = "25.11";
      den.schema.user.classes = [ "homeManager" ];
      den.schema.host.options.isSyncHub = lib.mkEnableOption "advertise this host as a sync hub";

      den.hosts.x86_64-linux.igloo = {
        inherit isSyncHub;
        users = {
          tux = { };
          alice = { };
        };
      };
      den.hosts.aarch64-linux.floe.users.tux = { };
      den.quirks.devices.description = "Device names by user";
      den.quirks.hubs.description = "Addresses advertised by sync hubs";

      den.aspects."tux@igloo".devices = "laptop";
      den.aspects."tux@floe".devices = "tablet";
      den.aspects.alice.devices = "workstation";
      den.aspects.igloo.hubs = "10.0.0.1";

      den.policies.broadcast-devices =
        { user, ... }:
        let
          sender = user.name;
        in
        [
          (pipe.from "devices" [
            (pipe.broadcast ({ user, ... }: user.name == sender))
          ])
        ];
      den.policies.broadcast-hub =
        { host, ... }:
        lib.optionals (host.isSyncHub or false) [
          (pipe.from "hubs" [ (pipe.broadcast ({ user, ... }: true)) ])
        ];

      den.schema.host.includes = [ den.policies.broadcast-hub ];
      den.schema.user.includes = [
        den.policies.broadcast-devices
        den.aspects.peer-inventory
      ];
      den.aspects.peer-inventory.homeManager =
        { devices, hubs, ... }:
        {
          home.file."peer-inventory.json".text = builtins.toJSON {
            devices = lib.sort builtins.lessThan devices;
            inherit hubs;
          };
        };
    };
  collector =
    predicate:
    { den, ... }:
    {
      den.policies.collect-backends = lib.mkForce (
        { host, ... }:
        let
          inherit (den.lib.policy) pipe;
        in
        [
          (pipe.from "backendPorts" [
            (pipe.collectAll predicate)
            (pipe.filter (port: port != 9090))
            pipe.withProvenance
          ])
        ]
      );
    };
  inventories =
    isSyncHub:
    let
      cfg = evaluate { inherit (inputs) den nixpkgs home-manager; } [ (broadcast isSyncHub) ];
    in
    lib.genAttrs [ "igloo" "floe" ] (
      name:
      lib.mapAttrs (_: hm: builtins.fromJSON hm.home.file."peer-inventory.json".text)
        (host cfg name).home-manager.users
    );
  roster = hubs: {
    igloo = {
      tux = {
        devices = [
          "laptop"
          "tablet"
        ];
        inherit hubs;
      };
      alice = {
        devices = [ "workstation" ];
        inherit hubs;
      };
    };
    floe.tux = {
      devices = [
        "laptop"
        "tablet"
      ];
      inherit hubs;
    };
  };
in
{
  flake.tests.docs-quirks-cross-scope = {
    test-expose-retains-both-contributions = {
      expr = entries [ exposure ] "editors.json";
      expected = [
        "vim"
        "vim"
      ];
    };
    test-child-data-stays-local = {
      expr = entries [
        exposure
        { den.aspects.tux.includes = lib.mkForce [ ]; }
      ] "editors.json";
      expected = [ "vim" ];
    };
    test-collect-from-siblings = {
      expr = entries [ collection ] "backends.json";
      expected = [
        "iceberg:80"
        "igloo:8080"
      ];
    };
    test-collect-all-and-restrict-sources = {
      expr = map (predicate: entries [ collection (collector predicate) ] "backends.json") [
        ({ host, ... }: true)
        ({ host, ... }: host.system == "aarch64-linux")
        (_: true)
      ];
      expected = [
        [
          "floe:443"
          "iceberg:80"
          "igloo:8080"
        ]
        [
          "floe:443"
          "igloo:8080"
        ]
        [ "igloo:8080" ]
      ];
    };
    test-per-user-broadcast = {
      expr = inventories true;
      expected = roster [ "10.0.0.1" ];
    };
    test-hub-opt-out = {
      expr = inventories false;
      expected = roster [ ];
    };
  };
}
